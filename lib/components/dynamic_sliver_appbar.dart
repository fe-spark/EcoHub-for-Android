import 'package:flutter/material.dart';

/// 筛选栏 Sliver 容器：随列表自然滚出视口并动态上报子组件实测高度（[onHeightListener]），
/// 避免 `SliverAppBar` 在嵌套头部下因 `primary` 状态栏内边距残留与 `FlexibleSpaceBar` 渐隐导致的重影/遮挡问题。
class DynamicSliverAppBar extends StatefulWidget {
  final Widget? child;
  final double maxHeight;
  final ValueChanged<double>? onHeightListener;

  const DynamicSliverAppBar({
    super.key,
    required this.maxHeight,
    this.child,
    this.onHeightListener,
  });

  @override
  State<DynamicSliverAppBar> createState() => _DynamicSliverAppBarState();
}

class _DynamicSliverAppBarState extends State<DynamicSliverAppBar> {
  final GlobalKey _childKey = GlobalKey();
  double? _height;

  void _syncHeight() {
    final box = _childKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final h = box.size.height;
    if (h <= 0) return;
    if (_height != null && (h - _height!).abs() < 0.5) return;
    _height = h;
    widget.onHeightListener?.call(h);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeight());
    return SliverToBoxAdapter(
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeight());
          return false;
        },
        child: SizeChangedLayoutNotifier(
          child: KeyedSubtree(
            key: _childKey,
            child: widget.child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
