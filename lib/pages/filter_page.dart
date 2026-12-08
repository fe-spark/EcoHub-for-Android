import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../components/category_filter_pane.dart';

/// 片库分类筛选二级路由页，复用 [CategoryFilterPane]。
class FilterPage extends StatelessWidget {
  final String pid;
  final String category;
  final String sort;

  const FilterPage({
    super.key,
    required this.pid,
    this.category = '',
    this.sort = '',
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: SafeArea(
        child: CategoryFilterPane(
          pid: pid,
          category: category,
          sort: sort,
          embedded: false,
        ),
      ),
    );
  }
}
