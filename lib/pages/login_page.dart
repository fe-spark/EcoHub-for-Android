import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../common/app_theme.dart';
import '../utils/format_util.dart';
import '../utils/favorite_manager.dart';
import '../utils/history_manager.dart';
import '../utils/server_config_manager.dart';
import '../utils/source_guard.dart';
import '../utils/site_heartbeat.dart';
import '../api/http_client.dart';
import '../api/film_api.dart';
import 'main_scaffold_page.dart';

/// 独立账号登录页：采用顶栏内页 + 左对齐圆角表单卡片，与居中品牌引导的 ServerConfigPage 明确区分
class LoginPage extends StatefulWidget {
  final String origin;
  final String siteName;
  final String siteLogo;
  final String hint;
  final bool requiredLogin;
  final bool fromSourceConfig;

  const LoginPage({
    super.key,
    this.origin = '',
    this.siteName = '',
    this.siteLogo = '',
    this.hint = '',
    this.requiredLogin = false,
    this.fromSourceConfig = false,
  });

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String _origin = '';
  String _siteName = '';
  String _siteLogo = '';
  String _hint = '';
  int _lastBackPressMs = 0;

  @override
  void initState() {
    super.initState();
    _origin = widget.origin.trim();
    _siteName = widget.siteName.trim();
    _siteLogo = widget.siteLogo.trim();
    _hint = widget.hint.trim();
    _initData();
  }

  @override
  void dispose() {
    _userController.dispose();
    _passwordController.dispose();
    SourceGuard.markClosed();
    super.dispose();
  }

  Future<void> _initData() async {
    if (_origin.isEmpty) {
      final url = await ServerConfigManager.instance.getServerUrl();
      _origin = ServerConfigManager.stripApiSuffix(
        ServerConfigManager.instance.normalizeRaw(url),
      );
    }
    final savedUser = ServerConfigManager.instance.readSessionForOrigin(_origin).user;
    if (savedUser != null && savedUser.userName.isNotEmpty) {
      _userController.text = savedUser.userName;
    }
    if (mounted) setState(() {});
    if (_origin.isNotEmpty && (_siteName.isEmpty || _siteLogo.isEmpty)) {
      try {
        final probe = await HttpClient.instance.testConnection(_origin);
        if (!mounted) return;
        setState(() {
          if (_siteName.isEmpty && probe.siteName.isNotEmpty) {
            _siteName = probe.siteName;
          }
          if (_siteLogo.isEmpty && probe.siteLogo.isNotEmpty) {
            _siteLogo = probe.siteLogo;
          }
        });
      } catch (_) {}
    }
  }

  String _hostLabel() {
    var host = _origin.trim();
    if (host.startsWith('https://')) host = host.substring(8);
    if (host.startsWith('http://')) host = host.substring(7);
    return host.isNotEmpty ? host : '当前站点';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _onLockedBack() {
    if (widget.fromSourceConfig && Navigator.canPop(context)) {
      Navigator.pop(context);
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastBackPressMs < 2000) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressMs = now;
    _toast('再按一次退出应用');
  }

  void _switchSource() {
    FocusScope.of(context).unfocus();
    if (widget.fromSourceConfig && Navigator.canPop(context)) {
      Navigator.pop(context);
      return;
    }
    Navigator.of(context).pushNamed('/server_config');
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final userName = _userController.text.trim();
    final password = _passwordController.text;
    if (_origin.isEmpty) {
      _toast('未找到软件源地址，请先配置软件源');
      return;
    }
    if (userName.isEmpty || password.isEmpty) {
      _toast('请输入账号和密码');
      return;
    }

    final isTablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    setState(() => _isLoading = true);
    final loginRes = await HttpClient.instance.login(
      _origin,
      userName: userName,
      password: password,
      isTablet: isTablet,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (!loginRes.ok) {
      _toast(loginRes.message ?? '登录失败，请检查账号或密码');
      return;
    }

    await ServerConfigManager.instance.setAuthSessionForOrigin(
      _origin,
      authToken: loginRes.authToken,
      deviceCookie: loginRes.deviceCookie,
      user: loginRes.user,
    );
    await ServerConfigManager.instance.setServerUrl(_origin);
    FavoriteManager.resetCache();
    HistoryManager.resetCache();
    FilmApi.clearSiteConfig();
    SiteHeartbeat.instance.resetFailures();
    MainScaffoldPage.resetNoticeSession();
    SourceGuard.markReconnectedCooldown();

    if (!mounted) return;
    if (!widget.requiredLogin && Navigator.canPop(context)) {
      _toast('登录成功');
      Navigator.pop(context, true);
      SourceGuard.notifyReconnected();
      return;
    }
    _toast('登录成功，已接入');
    Navigator.of(context).pushNamedAndRemoveUntil('/main', (route) => false);
    SourceGuard.notifyReconnected();
  }

  Widget _siteLogoFallback() {
    if (_siteName.isNotEmpty) {
      return Text(
        _siteName.characters.first.toUpperCase(),
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.accent),
      );
    }
    return const Icon(Icons.lock_outline_rounded, size: 16, color: AppTheme.accent);
  }

  Widget _siteBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: const Color(0x14FFFFFF), width: 0.5),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppTheme.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: _siteLogo.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: _siteLogo,
                    httpHeaders: FormatUtil.imageHeaders(_siteLogo),
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => _siteLogoFallback(),
                  )
                : _siteLogoFallback(),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _siteName.isNotEmpty ? _siteName : '目标站点',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  _hostLabel(),
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (widget.requiredLogin && !widget.fromSourceConfig)
            Material(
              color: AppTheme.accentSoft,
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                onTap: _isLoading ? null : _switchSource,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Text(
                    '切换源',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.accent),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _formCard(bool landscape) {
    final inputH = landscape ? 42.0 : 46.0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(landscape ? 16 : 20),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: const Color(0x14FFFFFF), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('账号或邮箱', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          Container(
            height: inputH,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: AppTheme.bgCard, borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
            child: TextField(
              controller: _userController,
              textAlignVertical: TextAlignVertical.center,
              style: const TextStyle(fontSize: 14, color: AppTheme.textPrimary),
              cursorColor: AppTheme.accent,
              decoration: const InputDecoration(
                hintText: '请输入账号或邮箱',
                hintStyle: TextStyle(fontSize: 14, color: AppTheme.textMuted),
                border: InputBorder.none,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
              ),
              textInputAction: TextInputAction.next,
            ),
          ),
          const SizedBox(height: 14),
          const Text('密码', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          Container(
            height: inputH,
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(color: AppTheme.bgCard, borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    textAlignVertical: TextAlignVertical.center,
                    style: const TextStyle(fontSize: 14, color: AppTheme.textPrimary),
                    cursorColor: AppTheme.accent,
                    decoration: const InputDecoration(
                      hintText: '请输入密码',
                      hintStyle: TextStyle(fontSize: 14, color: AppTheme.textMuted),
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 18,
                    color: AppTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: inputH,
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
                _isLoading ? '正在登录...' : '登录',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final canBack = (!widget.requiredLogin || widget.fromSourceConfig) && Navigator.canPop(context);
    final subtitle = _hint.isNotEmpty
        ? _hint
        : (widget.requiredLogin ? '该站点已开启前台需登录访问，请验证账号后继续' : '登录账号后可访问受限内容');

    return PopScope(
      canPop: canBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onLockedBack();
      },
      child: Scaffold(
        backgroundColor: AppTheme.bg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: landscape ? 42 : 52,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      if (canBack)
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: AppTheme.textPrimary),
                          onPressed: () => Navigator.pop(context),
                        ),
                      Padding(
                        padding: EdgeInsets.only(left: canBack ? 2 : 8),
                        child: const Text(
                          '账号登录',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(height: landscape ? 8 : 20),
                          Text(
                            _siteName.isNotEmpty ? '登录 $_siteName' : '欢迎登录',
                            style: TextStyle(
                              fontSize: landscape ? 22 : 26,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.45),
                          ),
                          SizedBox(height: landscape ? 12 : 18),
                          _siteBar(),
                          const SizedBox(height: 14),
                          _formCard(landscape),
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
