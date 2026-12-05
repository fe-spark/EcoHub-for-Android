import 'package:flutter/material.dart';
import '../../models/film_models.dart';

/// 状态点颜色：加载中 / 正常 / 没有全网弹幕 / 失败；none 不显示状态点
enum DanmakuStatusTone { loading, ok, warn, error, none }

/// 弹幕加载目标作品引用（用于在候选面板高亮正在加载或失败的条目）
@immutable
class DanmakuAnimeRef {
  final int animeId;
  final String animeTitle;

  const DanmakuAnimeRef({this.animeId = 0, this.animeTitle = ''});

  @override
  bool operator ==(Object other) =>
      other is DanmakuAnimeRef && other.animeId == animeId && other.animeTitle == animeTitle;

  @override
  int get hashCode => Object.hash(animeId, animeTitle);
}

/// 弹幕业务状态快照（串联加载态、状态文案、服务端 meta 与手动选片标志）
@immutable
class DanmakuLoadState {
  final bool loading;
  final DanmakuAnimeRef? loadingTarget;
  final bool hasManualSelection;
  final DanmakuMeta? meta;
  final DanmakuStatus? status;

  const DanmakuLoadState({
    this.loading = false,
    this.loadingTarget,
    this.hasManualSelection = false,
    this.meta,
    this.status,
  });
}

/// 弹幕加载状态，文案与网页端 `danmakuStatus.ts` 保持一致：
/// placeholder 是控制条上的灰字，title 是完整说明（含失败原因），shortLabel 用于紧凑按钮反馈。
@immutable
class DanmakuStatus {
  final String placeholder;
  final String title;
  final String shortLabel;
  final int total;
  final DanmakuStatusTone tone;

  const DanmakuStatus({
    required this.placeholder,
    required this.title,
    this.shortLabel = '',
    this.total = 0,
    required this.tone,
  });

  /// 没有任何弹幕时沿用的占位文字
  static const String defaultPlaceholder = '发个友善的弹幕见证当下';

  /// 将弹幕条数压缩为紧凑上标文案（向下保留 1 位小数，千用 k/k+、万用 w/w+）
  static String formatCompactCount(int total) {
    if (total <= 0) return '';
    if (total < 1000) return '$total';
    if (total < 10000) {
      final tenths = total ~/ 100;
      final hasRem = total % 100 != 0;
      final numStr = (tenths % 10 == 0) ? '${tenths ~/ 10}' : '${tenths ~/ 10}.${tenths % 10}';
      return '$numStr${hasRem ? 'k+' : 'k'}';
    }
    final tenths = total ~/ 1000;
    final hasRem = total % 1000 != 0;
    final numStr = (tenths % 10 == 0) ? '${tenths ~/ 10}' : '${tenths ~/ 10}.${tenths % 10}';
    return '$numStr${hasRem ? 'w+' : 'w'}';
  }

  static const DanmakuStatus loading = DanmakuStatus(
    placeholder: '弹幕加载中…',
    title: '弹幕加载中…',
    shortLabel: '加载中',
    tone: DanmakuStatusTone.loading,
  );

  /// 将后端完整原因压缩为适合窄控制条与弹窗提示的短句
  static String compactReason(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return '未知原因';
    if (s.contains('超时') || RegExp(r'timeout', caseSensitive: false).hasMatch(s)) return '请求超时';
    if (s.contains('无法连接') || RegExp(r'network\s*error', caseSensitive: false).hasMatch(s)) return '连接失败';
    if (s.contains('鉴权失败')) return '鉴权失败';
    if (s.contains('拒绝访问')) return '接口拒绝访问';
    if (s.contains('无法解析')) return '返回格式异常';
    if (s.contains('并发繁忙')) return '请求繁忙，稍后再试';
    if (s.contains('过于频繁')) return '请求频繁，稍后再试';
    if (s.contains('未配置')) return '未配置弹幕源';
    if (s.contains('代理配置')) return '代理配置异常';
    if (s.contains('地址无效')) return '接口地址无效';
    final httpMatch = RegExp(r'HTTP\s*(\d+)', caseSensitive: false).firstMatch(s);
    if (httpMatch != null) return '接口 HTTP ${httpMatch.group(1)}';
    if (s.contains('多个同名候选')) return '多个同名候选';
    if (s.contains('未找到第')) return s.replaceFirst(RegExp(r'^.*?，'), '');
    final stripped = s.replaceFirst(RegExp(r'^(弹幕接口|全网弹幕)'), '').trim();
    return stripped.isNotEmpty ? stripped : s;
  }

  /// 接口本身失败（非成功返回码或网络错误）
  factory DanmakuStatus.requestFailed([String? msg]) {
    final reason = (msg == null || msg.isEmpty) ? '未知原因' : msg;
    return DanmakuStatus(
      placeholder: '弹幕加载失败：$reason',
      title: '弹幕加载失败：$reason',
      shortLabel: '失败',
      tone: DanmakuStatusTone.error,
    );
  }

  /// 构造请求失败时的弹幕元信息，保留既有候选列表以便用户在候选面板中切换或重试
  static DanmakuMeta buildErrorMeta(
    String? reason,
    DanmakuMeta? prevMeta,
    DanmakuAnimeRef? loadingTarget,
  ) {
    final msg = (reason == null || reason.isEmpty) ? '未知原因' : reason;
    final useTarget = loadingTarget != null &&
        (loadingTarget.animeId > 0 || loadingTarget.animeTitle.isNotEmpty);
    return DanmakuMeta(
      local: 0,
      network: 0,
      networkStatus: 'error',
      networkReason: msg,
      matchedAnimeId: useTarget ? loadingTarget.animeId : (prevMeta?.matchedAnimeId ?? 0),
      matchedAnime: useTarget ? loadingTarget.animeTitle : (prevMeta?.matchedAnime ?? ''),
      candidates: prevMeta?.candidates ?? const [],
    );
  }

  /// 弹幕列表装载完成后的状态。total 是本站和全网合计条数
  factory DanmakuStatus.loaded(int total, DanmakuMeta? meta) {
    final say = total > 0 ? '共 $total 条弹幕，说点什么吧' : defaultPlaceholder;
    switch (meta?.networkStatus) {
      case 'ok':
        final matched = meta!.matchedAnime.isNotEmpty ? ' · ${meta.matchedAnime}' : '';
        return DanmakuStatus(
          placeholder: say,
          title: '已加载 $total 条弹幕（全网 ${meta.network} 条$matched）',
          shortLabel: total > 0 ? formatCompactCount(total) : '已加载',
          total: total,
          tone: DanmakuStatusTone.ok,
        );
      case 'empty':
        final reason = meta!.networkReason.isNotEmpty ? '：${meta.networkReason}' : '';
        final hasCandidates = meta.candidates.isNotEmpty;
        final ambiguous = hasCandidates && meta.networkReason.contains('多个同名候选');
        if (ambiguous) {
          return DanmakuStatus(
            placeholder: total > 0 ? '共 $total 条弹幕（多同名候选）' : '存在多个同名候选',
            title: '${total > 0 ? '已加载 $total 条弹幕，' : ''}${meta.networkReason}',
            shortLabel: '多候选',
            total: total,
            tone: DanmakuStatusTone.warn,
          );
        }
        return DanmakuStatus(
          placeholder: total > 0
              ? '共 $total 条弹幕，未找到全网弹幕'
              : (hasCandidates ? '未匹配到全网弹幕' : '未找到全网弹幕，说点什么吧'),
          title: '${total > 0 ? '已加载 $total 条弹幕，' : ''}未找到全网弹幕$reason',
          shortLabel: total > 0 ? formatCompactCount(total) : '未匹配',
          total: total,
          tone: DanmakuStatusTone.warn,
        );
      case 'error':
        final reason = meta!.networkReason.isNotEmpty ? meta.networkReason : '未知原因';
        return DanmakuStatus(
          placeholder: '全网弹幕加载失败：$reason',
          title: '全网弹幕加载失败：$reason${total > 0 ? '（已加载本站 $total 条）' : ''}',
          shortLabel: total > 0 ? formatCompactCount(total) : '失败',
          total: total,
          tone: DanmakuStatusTone.error,
        );
      default:
        // 没开全网弹幕（或老接口没有 meta）：只报本站条数，不显示状态点
        return DanmakuStatus(
          placeholder: say,
          title: total > 0 ? '已加载 $total 条弹幕' : '',
          shortLabel: total > 0 ? formatCompactCount(total) : '',
          total: total,
          tone: DanmakuStatusTone.none,
        );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is DanmakuStatus &&
      other.placeholder == placeholder &&
      other.title == title &&
      other.shortLabel == shortLabel &&
      other.total == total &&
      other.tone == tone;

  @override
  int get hashCode => Object.hash(placeholder, title, shortLabel, total, tone);
}

/// 6px 状态点，颜色与网页端一致；加载中为半透明白色并闪烁，none 不显示
class DanmakuStatusDot extends StatefulWidget {
  final DanmakuStatusTone tone;

  const DanmakuStatusDot({super.key, required this.tone});

  static Color colorOf(DanmakuStatusTone tone) {
    switch (tone) {
      case DanmakuStatusTone.ok:
        return const Color(0xFF52C41A);
      case DanmakuStatusTone.warn:
        return const Color(0xFFFAAD14);
      case DanmakuStatusTone.error:
        return const Color(0xFFFF4D4F);
      case DanmakuStatusTone.loading:
      case DanmakuStatusTone.none:
        return const Color(0x80FFFFFF);
    }
  }

  @override
  State<DanmakuStatusDot> createState() => _DanmakuStatusDotState();
}

class _DanmakuStatusDotState extends State<DanmakuStatusDot> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant DanmakuStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tone != widget.tone) _syncPulse();
  }

  void _syncPulse() {
    if (widget.tone == DanmakuStatusTone.loading) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 1;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tone == DanmakuStatusTone.none) return const SizedBox.shrink();
    final dot = Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: DanmakuStatusDot.colorOf(widget.tone), shape: BoxShape.circle),
    );
    if (widget.tone != DanmakuStatusTone.loading) return dot;
    return FadeTransition(opacity: Tween<double>(begin: 0.3, end: 1).animate(_pulse), child: dot);
  }
}
