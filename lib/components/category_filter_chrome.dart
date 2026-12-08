import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import 'empty_state.dart';

/// 筛选页顶部已选条件胶囊条（支持独立二级页与嵌入片库 Tab 两种形态）
class FilterNavBar extends StatelessWidget {
  final List<String> labels;
  final int total;
  final bool showBack;

  const FilterNavBar({
    super.key,
    required this.labels,
    this.total = 0,
    this.showBack = true,
  });

  @override
  Widget build(BuildContext context) {
    final safePadding = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: AppTheme.bg,
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: EdgeInsets.only(
            left: (showBack ? AppTheme.spaceSm : AppTheme.spaceLg) + safePadding.left,
            right: AppTheme.spaceLg + safePadding.right,
          ),
          child: Row(
            children: [
              if (showBack)
                SizedBox(
                  width: 32,
                  height: 32,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 24, color: AppTheme.textPrimary),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ),
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(left: showBack ? AppTheme.spaceXs : 0),
                  itemCount: labels.length,
                  separatorBuilder: (_, _) => const SizedBox(width: AppTheme.spaceSm),
                  itemBuilder: (_, index) => Center(child: FilterSelectedPill(label: labels[index])),
                ),
              ),
              if (total > 0)
                Padding(
                  padding: const EdgeInsets.only(left: AppTheme.spaceSm),
                  child: Text('共 $total 部', style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 片库嵌入式已选条件横条
class EmbeddedFilterPillsBar extends StatelessWidget {
  final List<String> labels;
  final VoidCallback? onReset;

  const EmbeddedFilterPillsBar({
    super.key,
    required this.labels,
    this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: AppTheme.bg,
      child: SizedBox(
        height: 46,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.spaceLg + padding.left,
            9,
            AppTheme.spaceLg + padding.right,
            9,
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: labels.length,
                  separatorBuilder: (_, _) => const SizedBox(width: AppTheme.spaceSm),
                  itemBuilder: (_, index) => Center(child: FilterSelectedPill(label: labels[index])),
                ),
              ),
              if (onReset != null) ...[
                const SizedBox(width: AppTheme.spaceSm),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onReset,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 10, right: 2, top: 6, bottom: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_rounded, size: 13, color: AppTheme.textMuted),
                        SizedBox(width: 4),
                        Text(
                          '重置',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 筛选列表加载失败视图
class FilterErrorStateView extends StatelessWidget {
  final String errorText;
  final VoidCallback onSwitchSource;
  final VoidCallback onRetry;

  const FilterErrorStateView({
    super.key,
    required this.errorText,
    required this.onSwitchSource,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      title: '加载失败',
      subtitle: errorText,
      icon: Icons.info_outline_rounded,
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilterActionPill(icon: Icons.link_rounded, label: '更换软件源', accent: true, onTap: onSwitchSource),
          const SizedBox(height: 12),
          FilterActionPill(icon: Icons.refresh_rounded, label: '刷新', accent: false, onTap: onRetry),
        ],
      ),
    );
  }
}

class FilterSelectedPill extends StatelessWidget {
  final String label;
  const FilterSelectedPill({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMd),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(color: AppTheme.accent),
      ),
      child: Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.accent, height: 1)),
    );
  }
}

class FilterActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool accent;
  final VoidCallback onTap;

  const FilterActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      child: Container(
        width: 148,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: accent ? AppTheme.accent : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: AppTheme.textPrimary),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.textPrimary)),
          ],
        ),
      ),
    );
  }
}
