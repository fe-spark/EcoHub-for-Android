import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../common/app_theme.dart';
import '../utils/server_config_manager.dart';
import '../utils/source_guard.dart';
import '../utils/site_heartbeat.dart';
import '../utils/favorite_manager.dart';
import '../utils/history_manager.dart';
import '../api/http_client.dart';
import '../api/film_api.dart';
import '../components/app_icon.dart';
import '../components/server_history_dialog.dart';
import '../components/server_migration_tip.dart';
import 'main_scaffold_page.dart';

const int _maxInlineHistory = 3;

/// 纯软件源配置页（探测到需登录站点后跳转至独立的 `LoginPage`）
class ServerConfigPage extends StatefulWidget {
  final String mode;

  const ServerConfigPage({super.key, this.mode = ''});

  @override
  State<ServerConfigPage> createState() => _ServerConfigPageState();
}

class _ServerConfigPageState extends State<ServerConfigPage> {
  final TextEditingController _controller = TextEditingController();
  bool _isLoading = false;
  List<String> _serverHistory = [];
  bool _reconnect = false;
  int _lastBackPressMs = 0;

  @override
  void initState() {
    super.initState();
    _reconnect = widget.mode == 'reconnect';
    _loadInitial();
  }

  @override
  void dispose() {
    _controller.dispose();
    SourceGuard.markClosed();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    _controller.text = await ServerConfigManager.instance.getServerUrl();
    _serverHistory = await ServerConfigManager.instance.getServerHistory();
    if (mounted) setState(() {});
  }

  Future<void> _loadHistory() async {
    final list = await ServerConfigManager.instance.getServerHistory();
    if (mounted) setState(() => _serverHistory = list);
  }

  String _currentOrigin(String raw) => raw.trim().isEmpty
      ? ''
      : ServerConfigManager.stripApiSuffix(ServerConfigManager.instance.normalizeRaw(raw.trim()));

  String _displayHost(String url) {
    final text = url.trim();
    final lower = text.toLowerCase();
    final stripped = lower.startsWith('https://')
        ? text.substring(8)
        : (lower.startsWith('http://') ? text.substring(7) : text);
    final cleaned = stripped.replaceAll(RegExp(r'/+$'), '');
    return cleaned.isEmpty ? url : cleaned;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final url = _controller.text.trim();
    if (url.isEmpty) {
      _toast('请输入软件源地址');
      return;
    }
    final origin = _currentOrigin(url);

    setState(() => _isLoading = true);
    final res = await HttpClient.instance.testConnection(url);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (res.needLogin) {
      Navigator.of(context).pushNamed(
        '/login',
        arguments: {
          'origin': origin,
          'siteName': res.siteName,
          'siteLogo': res.siteLogo,
          'hint': res.message ?? '该站点已开启前台需登录访问，请登录账号',
          'required': true,
          'fromSourceConfig': true,
        },
      );
      return;
    }

    if (!res.ok) {
      _toast(res.message ?? '无法连接该源，请检查地址');
      return;
    }

    await ServerConfigManager.instance.setServerUrl(origin);
    FavoriteManager.resetCache();
    HistoryManager.resetCache();
    await _loadHistory();
    FilmApi.clearSiteConfig();
    SiteHeartbeat.instance.resetFailures();
    MainScaffoldPage.resetNoticeSession();
    SourceGuard.markReconnectedCooldown();

    if (!mounted) return;
    _toast(_reconnect ? '已重新接入' : '源已接入');
    Navigator.of(context).pushNamedAndRemoveUntil('/main', (route) => false);
    SourceGuard.notifyReconnected();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _onReconnectBack() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastBackPressMs < 2000) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressMs = now;
    _toast('再按一次退出应用');
  }

  void _showHistoryDialog() {
    FocusScope.of(context).unfocus();
    showServerHistoryDialog(
      context: context,
      historyOf: () => _serverHistory,
      currentUrl: _controller.text.trim(),
      onSelect: (item) => setState(() => _controller.text = item),
      onReload: _loadHistory,
      onToastCleared: () => _toast('已清空历史软件源'),
    );
  }

  Widget _brand({required bool landscape}) {
    final frameSize = landscape ? 68.0 : 76.0;
    final logoSize = landscape ? 56.0 : 64.0;
    final subtitle = _reconnect
        ? (landscape ? '软件源连接失败\n请重新接入' : '软件源连接失败，请检查后重新接入')
        : '连接你的私有影音服务';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 外层微边框容器收束橙色图标视觉体量
        Container(
          width: frameSize,
          height: frameSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.bgElevated,
            borderRadius: BorderRadius.circular(landscape ? 18 : 20),
            border: Border.all(color: AppTheme.border, width: 0.5),
            boxShadow: const [
              BoxShadow(color: Color(0x73000000), blurRadius: 18, offset: Offset(0, 6)),
            ],
          ),
          child: StartIconImage(size: logoSize, radius: landscape ? 14.0 : 16.0),
        ),
        SizedBox(height: landscape ? 10 : 14),
        Text(
          'EcoHub',
          style: TextStyle(fontSize: landscape ? 22 : 24, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: landscape ? 11.5 : 12.5, color: AppTheme.textSecondary),
        ),
      ],
    );
  }

  Widget _formCard({required bool landscape}) {
    final inputH = landscape ? 42.0 : 48.0;
    final buttonH = landscape ? 42.0 : 46.0;
    final inputFont = landscape ? 13.0 : 14.0;
    return Container(
      padding: EdgeInsets.all(landscape ? 14 : 16),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: AppTheme.border, width: 0.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '软件源地址',
            style: TextStyle(fontSize: landscape ? 12 : 12.5, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 8),
          Container(
            height: inputH,
            decoration: BoxDecoration(
              color: AppTheme.bgCard,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: AppTheme.border, width: 0.5),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: landscape ? 34 : 38,
                  height: inputH,
                  child: const Icon(Icons.link_rounded, size: 16, color: AppTheme.textMuted),
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    style: TextStyle(fontSize: inputFont, color: AppTheme.textPrimary),
                    cursorColor: AppTheme.accent,
                    decoration: InputDecoration(
                      hintText: '输入地址，如 https://example.com',
                      hintStyle: TextStyle(fontSize: inputFont, color: AppTheme.textMuted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.only(right: 10),
                    ),
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                if (_controller.text.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _controller.clear()),
                    child: SizedBox(
                      width: 34,
                      height: inputH,
                      child: const Icon(Icons.cancel_rounded, size: 15, color: AppTheme.textMuted),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: landscape ? 12 : 14),
          SizedBox(
            width: double.infinity,
            height: buttonH,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accent,
                foregroundColor: AppTheme.textPrimary,
                disabledBackgroundColor: AppTheme.accent.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
                elevation: 0,
              ),
              onPressed: _isLoading ? null : _submit,
              child: Text(
                _isLoading ? '正在连接...' : (_reconnect ? '重新接入' : '开始观影'),
                style: TextStyle(fontSize: landscape ? 15 : 15.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickHistorySection() {
    if (_serverHistory.isEmpty) return const SizedBox.shrink();
    final current = _controller.text.trim();
    final recent = _serverHistory.take(_maxInlineHistory).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('最近使用', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                GestureDetector(
                  onTap: _showHistoryDialog,
                  child: Text('管理全部 (${_serverHistory.length})', style: const TextStyle(fontSize: 12, color: AppTheme.accent)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: AppTheme.bgElevated,
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              border: Border.all(color: AppTheme.border, width: 0.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < recent.length; i++) ...[
                  if (i > 0) Container(height: 0.5, color: AppTheme.border),
                  _historyRow(recent[i], isCurrent: recent[i] == current),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyRow(String item, {required bool isCurrent}) {
    return InkWell(
      onTap: () => setState(() => _controller.text = item),
      child: Container(
        height: 44,
        padding: const EdgeInsets.only(left: 14, right: 12),
        child: Row(
          children: [
            Icon(Icons.history_rounded, size: 14, color: isCurrent ? AppTheme.accent : AppTheme.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _displayHost(item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isCurrent ? FontWeight.w500 : FontWeight.normal,
                  color: isCurrent ? AppTheme.accent : AppTheme.textPrimary,
                ),
              ),
            ),
            if (isCurrent) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.accentSoft,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: const Text(
                  '当前',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: AppTheme.accent),
                ),
              ),
            ],
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, size: 16, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final canBack = !_reconnect && Navigator.canPop(context);
    final topBarHeight = landscape ? 36.0 : 48.0;

    return PopScope(
      canPop: !_reconnect,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onReconnectBack();
      },
      child: Scaffold(
        backgroundColor: AppTheme.bg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: topBarHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      if (canBack)
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: AppTheme.textPrimary),
                          onPressed: () => Navigator.pop(context),
                        ),
                      const Spacer(),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => FocusScope.of(context).unfocus(),
                  behavior: HitTestBehavior.translucent,
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: EdgeInsets.only(
                        left: 20,
                        right: 20,
                        top: landscape ? 8 : 20,
                        bottom: landscape ? 20 : 28,
                      ),
                      child: landscape
                          ? ConstrainedBox(
                              constraints: BoxConstraints(minHeight: (constraints.maxHeight - 28).clamp(0.0, double.infinity)),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(width: 172, child: _brand(landscape: true)),
                                  const SizedBox(width: 28),
                                  Expanded(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 440),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _formCard(landscape: true),
                                          _quickHistorySection(),
                                          const ServerMigrationTip(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _brand(landscape: false),
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 460),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _formCard(landscape: false),
                                      _quickHistorySection(),
                                      const ServerMigrationTip(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
