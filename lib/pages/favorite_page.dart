import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../utils/breakpoint.dart';
import '../utils/format_util.dart';
import '../utils/favorite_manager.dart';
import '../utils/server_config_manager.dart';
import '../utils/source_guard.dart';
import '../utils/nav_util.dart';
import '../components/page_header.dart';
import '../components/empty_state.dart';

/// 我的收藏，对齐 OHOS `FavoritePage.ets`
class FavoritePage extends StatefulWidget {
  const FavoritePage({super.key});

  @override
  State<FavoritePage> createState() => _FavoritePageState();
}

class _FavoritePageState extends State<FavoritePage> {
  List<FavoriteItem> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    SourceGuard.onReconnect(_reload);
    FavoriteManager.onFavoriteChange(_reload);
    _reload();
  }

  @override
  void dispose() {
    SourceGuard.offReconnect(_reload);
    FavoriteManager.offFavoriteChange(_reload);
    super.dispose();
  }

  bool _loggedIn = false;

  Future<void> _reload() async {
    final loggedIn = FavoriteManager.isCloud;
    if (!loggedIn) {
      if (mounted) {
        setState(() {
          _loggedIn = false;
          _list = [];
          _loading = false;
        });
      }
      return;
    }
    try {
      final list = await FavoriteManager.list(force: true);
      if (mounted) {
        setState(() {
          _loggedIn = true;
          _list = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loggedIn = true;
          _loading = false;
        });
        _toast('读取收藏失败，请稍后重试');
      }
    }
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).pushNamed('/login', arguments: {'required': false});
    if (mounted) {
      setState(() => _loading = true);
      await _reload();
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _confirmClear() {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppTheme.bgElevated,
        title: const Text('清空收藏', style: TextStyle(color: AppTheme.textPrimary, fontSize: 16)),
        content: const Text('确定清空当前软件源的所有收藏记录吗？', style: TextStyle(color: AppTheme.textSecondary, fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消', style: TextStyle(color: AppTheme.textMuted)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogCtx);
              try {
                await FavoriteManager.clear();
                await _reload();
                _toast('已清空收藏');
              } catch (_) {
                _toast('清空收藏失败，请稍后重试');
              }
            },
            child: const Text('清空', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  String _subInfo(FavoriteItem item) {
    if (item.unavailable) return '该影片已不可用，可左滑删除';
    final parts = <String>[];
    if (item.cName.isNotEmpty) parts.add(item.cName);
    if (item.year.isNotEmpty) parts.add(item.year);
    if (item.area.isNotEmpty) parts.add(item.area);
    if (parts.isNotEmpty) return parts.join(' · ');
    return item.subTitle.isNotEmpty ? item.subTitle : '未知';
  }

  Widget _poster(FavoriteItem item) {
    final url = ServerConfigManager.instance.resolveMediaUrl(item.picture);
    final letter = item.name.trim().isNotEmpty ? item.name.trim().substring(0, 1) : '影';
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: SizedBox(
        width: 80,
        height: 116,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: const Color(0x0AFFFFFF),
              child: Center(
                child: Icon(
                  Icons.movie_outlined,
                  size: 28,
                  color: Colors.white.withValues(alpha: 0.12),
                ),
              ),
            ),
            if (url.isNotEmpty)
              CachedNetworkImage(
                imageUrl: url,
                httpHeaders: FormatUtil.imageHeaders(url),
                fit: BoxFit.cover,
                placeholder: (context, url) => const SizedBox.shrink(),
                errorWidget: (context, url, error) => _buildPlaceholder(letter),
              )
            else
              _buildPlaceholder(letter),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholder(String letter) {
    return Container(
      color: const Color(0x0FFFFFFF),
      child: Center(
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0x14FFFFFF),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x24FFFFFF), width: 0.5),
          ),
          child: Text(
            letter,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xD9FFFFFF),
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemCard(FavoriteItem item) {
    return Dismissible(
      key: ValueKey('fav_${item.id}_${item.createdAt}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppTheme.danger,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
            SizedBox(height: 4),
            Text('删除', style: TextStyle(fontSize: 12, color: Colors.white)),
          ],
        ),
      ),
      onDismissed: (_) async {
        try {
          await FavoriteManager.remove(item.id);
          _toast('已取消收藏');
        } catch (_) {
          _toast('取消收藏失败，请稍后重试');
          _reload();
        }
      },
      child: Material(
        color: AppTheme.bgCard,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: InkWell(
          onTap: () {
            if (item.unavailable) {
              _toast('影片已下架');
              return;
            }
            NavUtil.openPlay(context, item.id, title: item.name).then((_) => _reload());
          },
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                _poster(item),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 116,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: item.unavailable ? AppTheme.textSecondary : AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _subInfo(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                            ),
                            if (item.remarks.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                item.remarks,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: AppTheme.accent),
                              ),
                            ],
                          ],
                        ),
                        Row(
                          children: [
                            const Icon(Icons.access_time_filled_rounded, size: 11, color: AppTheme.textMuted),
                            const SizedBox(width: 4),
                            Text(
                              '收藏于 ${FormatUtil.dateTime(item.createdAt)}',
                              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lanes = Breakpoint.listLanesOf(MediaQuery.sizeOf(context).width);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: '我的收藏',
              rightText: _loggedIn && _list.isNotEmpty ? '清空' : '',
              rightTextColor: AppTheme.danger,
              onRight: _confirmClear,
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.accent))
                  : !_loggedIn
                      ? EmptyState(
                          title: '登录后查看收藏',
                          subtitle: '登录账号后可跨设备同步你的收藏',
                          icon: Icons.star_outline_rounded,
                          action: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.accent,
                              foregroundColor: AppTheme.textPrimary,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
                            ),
                            onPressed: _openLogin,
                            child: const Text('登录', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                          ),
                        )
                      : RefreshIndicator(
                      onRefresh: _reload,
                      color: AppTheme.accent,
                      backgroundColor: AppTheme.bgCard,
                      child: _list.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 48),
                                EmptyState(
                                  title: '暂无收藏',
                                  subtitle: '在播放页点击收藏后会显示在这里',
                                  icon: Icons.star_rounded,
                                ),
                              ],
                            )
                          : GridView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: lanes,
                                mainAxisExtent: 140,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                              itemCount: _list.length,
                              itemBuilder: (context, index) => _itemCard(_list[index]),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
