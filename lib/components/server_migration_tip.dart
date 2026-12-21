import 'package:flutter/material.dart';
import '../common/app_theme.dart';

/// 软件源配置页升级迁移说明卡片
class ServerMigrationTip extends StatelessWidget {
  const ServerMigrationTip({super.key});

  static const List<String> _items = [
    '填写服务主域名，不再使用/api/provide/app订阅地址',
    '各源账号独立，私有站点需单独登录',
    '切源会清缓存，登录后同步收藏与历史',
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.bgElevated,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          border: Border.all(color: AppTheme.border, width: 0.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.textMuted),
                SizedBox(width: 6),
                Text(
                  '升级说明',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _items.length; i++) ...[
              if (i > 0) const SizedBox(height: 5),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('• ', style: TextStyle(fontSize: 11.5, height: 1.45, color: AppTheme.textMuted)),
                  Expanded(
                    child: Text(
                      _items[i],
                      style: const TextStyle(fontSize: 11.5, height: 1.45, color: AppTheme.textMuted),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
