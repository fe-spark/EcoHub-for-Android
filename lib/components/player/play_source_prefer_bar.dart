import 'package:flutter/material.dart';
import '../../common/app_theme.dart';

/// 播放源区块标题栏（与下方「选集」标题对齐）：展示线路数 / 测速进度与「重测」入口
class PlaySourcePreferBar extends StatelessWidget {
  final int sourceCount;
  final bool isProbing;
  final String statusText;
  final VoidCallback? onRetest;
  final double rightInset;

  const PlaySourcePreferBar({
    super.key,
    required this.sourceCount,
    required this.isProbing,
    required this.statusText,
    this.onRetest,
    this.rightInset = 0,
  });

  @override
  Widget build(BuildContext context) {
    final hint = statusText.isNotEmpty ? statusText : '共$sourceCount条';

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 10, 12 + rightInset, 8),
      child: Row(
        children: [
          const Text(
            '线路',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          if (isProbing) ...[
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: AppTheme.accent),
            ),
            const SizedBox(width: 5),
          ],
          Expanded(
            child: Text(
              hint,
              style: TextStyle(
                fontSize: 12,
                color: statusText.startsWith('最快') ? const Color(0xFF4ADE80) : AppTheme.textMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!isProbing && onRetest != null)
            InkWell(
              onTap: onRetest,
              borderRadius: BorderRadius.circular(12),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh_rounded, size: 13.5, color: AppTheme.textSecondary),
                    SizedBox(width: 2),
                    Text(
                      '重测',
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
