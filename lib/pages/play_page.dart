import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../api/film_api.dart';
import '../api/http_client.dart';
import '../utils/history_manager.dart';
import '../utils/app_orientation.dart';
import '../utils/play_resume.dart';
import '../utils/server_config_manager.dart';
import '../utils/source_guard.dart';
import '../utils/format_util.dart';
import '../utils/app_settings_manager.dart';
import '../utils/play_source_prefer_controller.dart';
import '../components/player/danmaku_candidate_sheet.dart';
import '../components/player/danmaku_status.dart';
import '../components/player/video_player_widget.dart';
import '../components/player/live_play_body.dart';
import '../components/loading_view.dart';
import '../components/empty_state.dart';
import '../services/pip_manager.dart';
import '../main.dart';
import '../components/player/player_bars.dart';

/// 影片播放主页面
class PlayPage extends StatefulWidget {
  final String id;
  final String sourceId;
  final int? episodeIndex;
  final double? currentTime;

  const PlayPage({
    super.key,
    required this.id,
    this.sourceId = '',
    this.episodeIndex,
    this.currentTime,
  });

  @override
  State<PlayPage> createState() => _PlayPageState();
}

class _PlayPageState extends State<PlayPage> with WidgetsBindingObserver {
  late String _filmId;
  bool _loading = true;
  String _errorText = '';
  String _name = '';
  String _picture = '';
  String _subTitle = '';
  String _actor = '';
  String _plot = '';
  MovieDescriptor? _descriptor;
  List<PlaySource> _sources = [];
  String _playingSourceId = '';
  String _viewingSourceId = '';
  int _episodeIndex = 0;
  String _playUrl = '';
  int _playToken = 0;
  String _playTitle = '';
  double _initialTime = 0;
  List<MovieBasicInfo> _related = [];
  bool _relateLoading = false;
  int _activeTab = 0;
  bool _playerFull = false;
  final GlobalKey _videoKey = GlobalKey();
  String _sourceName = '默认源';
  double _lastCurrentTime = 0;
  double _lastDuration = 0;
  bool _persistEnabled = true;
  bool _isPipActive = false;
  int _castTrigger = 0;
  bool _isCasting = false;
  bool _danmakuEnabled = true;
  final ValueNotifier<DanmakuLoadState> _danmakuLoadState = ValueNotifier(const DanmakuLoadState());
  DanmakuStatus? _danmakuStatus;
  int _danmakuReloadToken = 0;
  final Set<String> _reportedPlaySources = {};
  final PlaySourcePreferController _preferController = PlaySourcePreferController();
  bool _hasProbedForFilm = false;

  @override
  void initState() {
    super.initState();
    _danmakuEnabled = AppSettingsManager.instance.danmakuEnabled;
    AppSettingsManager.instance.danmakuEnabledNotifier.addListener(_onDanmakuChanged);
    _preferController.addListener(_onPreferStateChanged);
    WidgetsBinding.instance.addObserver(this);
    PipManager.instance.addListener(_onPipChanged);
    _isPipActive = PipManager.instance.isPipActive;
    _filmId = widget.id;
    _episodeIndex = widget.episodeIndex ?? 0;
    _initialTime = widget.currentTime ?? 0;
    _lastCurrentTime = _initialTime;
    SourceGuard.onReconnect(_onReconnect);

    _initPlay();
  }

  @override
  void dispose() {
    AppSettingsManager.instance.danmakuEnabledNotifier.removeListener(_onDanmakuChanged);
    _preferController.removeListener(_onPreferStateChanged);
    _preferController.dispose();
    _danmakuLoadState.dispose();
    WidgetsBinding.instance.removeObserver(this);
    PipManager.instance.removeListener(_onPipChanged);
    _persistHistory(_lastCurrentTime, _lastDuration);
    AppOrientation.restoreDefaultOrientation(context);
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {}
    SourceGuard.offReconnect(_onReconnect);
    super.dispose();
  }

  void _onPipChanged(bool active) {
    if (mounted && _isPipActive != active) {
      setState(() => _isPipActive = active);
    }
  }

  void _onDanmakuChanged() {
    final next = AppSettingsManager.instance.danmakuEnabled;
    if (mounted && _danmakuEnabled != next) {
      setState(() => _danmakuEnabled = next);
    }
  }

  void _onPreferStateChanged() {
    if (mounted) setState(() {});
  }

  void _startPreferProbe() {
    if (_sources.length <= 1) return;
    _preferController.startProbe(
      sources: _sources,
      episodeIndex: _episodeIndex,
    );
  }

  bool get _canDanmaku => _filmId.trim().isNotEmpty;

  void _toggleDanmaku() {
    if (!mounted || !_canDanmaku) return;
    final next = !AppSettingsManager.instance.danmakuEnabled;
    AppSettingsManager.instance.setDanmakuEnabled(next);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(next ? '已开启弹幕' : '已关闭弹幕'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  void _openDanmakuSheet() {
    if (!_canDanmaku) return;
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height && size.height > 0;
    DanmakuCandidateSheet.show(
      context,
      filmId: _filmId,
      episode: _episodeIndex + 1,
      stateListenable: _danmakuLoadState,
      enabledListenable: AppSettingsManager.instance.danmakuEnabledNotifier,
      isSplit: isLandscape && !_playerFull,
      onToggleEnabled: _toggleDanmaku,
      onReload: () {
        if (mounted) setState(() => _danmakuReloadToken++);
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _lastCurrentTime > 0) {
      _persistHistory(_lastCurrentTime, _lastDuration);
    }
  }

  void _onReconnect() {
    _persistEnabled = false;
    _loadPlay(_playingSourceId);
    _loadRelate();
  }

  Future<void> _initPlay() async {
    var targetSourceId = widget.sourceId;
    int targetEpIndex = widget.episodeIndex ?? -1;
    double targetTime = widget.currentTime ?? -1;

    if (_filmId.isNotEmpty) {
      try {
        final prev = await HistoryManager.find(_filmId);
        if (prev != null) {
          if (targetSourceId.isEmpty && prev.sourceId.isNotEmpty) {
            targetSourceId = prev.sourceId;
          }
          if (targetEpIndex < 0 && prev.episodeIndex >= 0) {
            targetEpIndex = prev.episodeIndex;
          }
          if (targetTime < 0) {
            final ended = prev.duration > 0 && prev.currentTime >= prev.duration - 3;
            targetTime = ended ? 0 : prev.currentTime;
          }
          _lastDuration = prev.duration;
        }
      } catch (_) {}
    }

    _episodeIndex = targetEpIndex >= 0 ? targetEpIndex : 0;
    _initialTime = targetTime >= 0 ? targetTime : 0;
    _lastCurrentTime = _initialTime;
    _loadPlay(targetSourceId);
    _loadRelate();
  }

  Future<void> _loadPlay(String sourceId) async {
    if (_filmId.isEmpty) {
      setState(() {
        _errorText = '未找到影片参数';
        _loading = false;
      });
      return;
    }

    if (_name.isEmpty) {
      setState(() {
        _loading = true;
      });
    }

    try {
      final info = await FilmApi.getPlayInfo(_filmId, playFrom: sourceId, episode: _episodeIndex);
      if (!mounted) return;

      final detail = info.detail;
      final resolvedPlayingId = info.currentPlayFrom.isNotEmpty
          ? info.currentPlayFrom
          : (detail.list.isNotEmpty ? detail.list.first.id : sourceId);
      PlaySource? resolvedSource;
      for (final s in detail.list) {
        if (s.id == resolvedPlayingId) {
          resolvedSource = s;
          break;
        }
      }
      _trackPlaySource(
        resolvedPlayingId,
        source: resolvedSource,
        cName: detail.descriptor.cName,
        filmName: detail.name,
      );
      setState(() {
        _name = detail.name;
        _picture = detail.picture;
        _descriptor = detail.descriptor;
        _subTitle = detail.descriptor.subTitle;
        _actor = detail.descriptor.actor;
        _plot = detail.descriptor.content.isNotEmpty ? detail.descriptor.content : detail.descriptor.blurb;
        _sources = detail.list;
        _playingSourceId = info.currentPlayFrom.isNotEmpty
            ? info.currentPlayFrom
            : (detail.list.isNotEmpty ? detail.list.first.id : '');
        _viewingSourceId = _playingSourceId;
        _episodeIndex = info.currentEpisode;
        _playUrl = info.current.link;
        _playTitle = '${detail.name} · ${info.current.episode}';
        _sourceName = _findSource(_playingSourceId)?.name ?? '默认源';
        _errorText = '';
        _loading = false;
        _persistEnabled = true;
      });
      _persistHistory();
      if (!_hasProbedForFilm && _sources.length > 1) {
        _hasProbedForFilm = true;
        _startPreferProbe();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_name.isEmpty) {
          _errorText = '$e';
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        }
      });
    }
  }

  Future<void> _loadRelate() async {
    if (_filmId.isEmpty) return;
    setState(() {
      _relateLoading = true;
    });
    try {
      final list = await FilmApi.getRelate(_filmId);
      if (!mounted) return;
      setState(() {
        _related = list;
        _relateLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _related = [];
        _relateLoading = false;
      });
    }
  }

  PlaySource? _findSource(String id) {
    for (final s in _sources) {
      if (s.id == id) return s;
    }
    return _sources.isNotEmpty ? _sources.first : null;
  }

  void _trackPlaySource(
    String targetSourceId, {
    PlaySource? source,
    String cName = '',
    String filmName = '',
  }) {
    final resolvedId = targetSourceId.trim();
    if (_filmId.isEmpty || resolvedId.isEmpty) return;
    final resolvedSource = source ?? _findSource(resolvedId);
    final collectSource =
        (resolvedSource != null && resolvedSource.sourceId.trim().isNotEmpty)
            ? resolvedSource.sourceId.trim()
            : resolvedId;
    final dedupKey = '$_filmId:$collectSource';
    if (_reportedPlaySources.contains(dedupKey)) return;
    _reportedPlaySources.add(dedupKey);
    HttpClient.instance.trackView(
      'play',
      _filmId,
      'PlayPage',
      '',
      cName.isNotEmpty ? cName : (_descriptor?.cName ?? ''),
      filmName.isNotEmpty ? filmName : _name,
      collectSource,
    );
  }

  void _selectEpisode(String sourceId, int index) {
    if (_playingSourceId == sourceId && _episodeIndex == index && _playUrl.isNotEmpty) {
      return;
    }
    final source = _findSource(sourceId);
    if (source == null || index < 0 || index >= source.linkList.length) return;
    final ep = source.linkList[index];
    final sourceChanged = _playingSourceId != sourceId;

    setState(() {
      _playingSourceId = sourceId;
      _viewingSourceId = sourceId;
      _episodeIndex = index;
      _initialTime = 0;
      _lastCurrentTime = 0;
      _lastDuration = 0;
      _playUrl = ep.link;
      _playToken++;
      _playTitle = '$_name · ${ep.episode}';
      _sourceName = source.name;
    });
    if (sourceChanged) {
      _trackPlaySource(sourceId, source: source);
    }
    _preferController.probeSingle(
      sources: _sources,
      sourceId: sourceId,
      episodeIndex: index,
    );
    _persistHistory(0, 0);
  }

  bool _hasNext() {
    final s = _findSource(_playingSourceId);
    return s != null && _episodeIndex < s.linkList.length - 1;
  }

  bool _hasPrev() => _episodeIndex > 0 && _findSource(_playingSourceId) != null;

  void _playPrev() {
    if (!_hasPrev()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已经是第一集了')));
      return;
    }
    _selectEpisode(_playingSourceId, _episodeIndex - 1);
  }

  void _playNext() {
    if (!_hasNext()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已经是最后一集了')));
      return;
    }
    _selectEpisode(_playingSourceId, _episodeIndex + 1);
  }

  void _persistHistory([double? currentTime, double? duration]) {
    if (!_persistEnabled || _filmId.isEmpty || _name.isEmpty) return;
    if (ServerConfigManager.instance.storageScope().isEmpty) return;

    final source = _findSource(_playingSourceId);
    final sourceName = source != null ? source.name : _sourceName;
    final fallback = MovieUrlInfo(episode: _playTitle, link: _playUrl);
    final ep = (source != null && source.linkList.length > _episodeIndex)
        ? source.linkList[_episodeIndex]
        : fallback;

    HistoryManager.find(_filmId).then((prev) {
      final cur = currentTime ?? (prev?.currentTime ?? 0);
      final dur = duration ?? (prev?.duration ?? 0);
      HistoryManager.save(HistoryItem(
        id: _filmId,
        name: _name,
        picture: _picture,
        sourceId: _playingSourceId,
        sourceName: sourceName,
        episodeIndex: _episodeIndex,
        episode: ep.episode,
        currentTime: cur,
        duration: dur,
        timeStamp: DateTime.now().millisecondsSinceEpoch,
      ));
    });
  }

  Future<void> _openRelated(MovieBasicInfo film) async {
    final id = FormatUtil.filmId(film);
    if (id.isEmpty || id == _filmId) return;

    _filmId = id;
    _reportedPlaySources.clear();
    _hasProbedForFilm = false;
    _preferController.resetForFilm();
    final resume = await PlayResume.fromHistory(_filmId);
    if (!mounted) return;
    setState(() {
      _name = '';
      _sources = [];
      _playUrl = '';
      _loading = true;
      _danmakuStatus = null;
      _danmakuLoadState.value = const DanmakuLoadState();
      _episodeIndex = resume.episodeIndex;
      _initialTime = resume.currentTime;
      _lastCurrentTime = resume.currentTime;
      _lastDuration = resume.duration;
      _activeTab = 0;
    });
    _loadPlay(resume.sourceId);
    _loadRelate();
  }

  void _setFullscreen(bool full, {bool isPortrait = false}) {
    if (_playerFull == full) return;
    setState(() => _playerFull = full);
    AppOrientation.setFullscreen(full, isPortraitVideo: isPortrait, context: context);
  }

  Widget _buildVideoPlayer({
    required bool isFull,
    bool edgeHud = false,
  }) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final useInset = isFull || edgeHud;
    return VideoPlayerWidget(
      key: _videoKey,
      videoUrl: _playUrl,
      filmId: _filmId,
      episode: _episodeIndex + 1,
      filmTitle: _name,
      danmakuReloadToken: _danmakuReloadToken,
      onDanmakuStateChange: (state) {
        _danmakuLoadState.value = state;
        if (mounted && _danmakuStatus != state.status) {
          setState(() => _danmakuStatus = state.status);
        }
      },
      onOpenDanmakuSheet: _openDanmakuSheet,
      reloadToken: _playToken,
      title: _playTitle,
      poster: ServerConfigManager.instance.resolveMediaUrl(_picture),
      initialTime: _initialTime,
      showBack: true,
      isFull: isFull,
      edgeHud: edgeHud,
      topInset: useInset ? math.max(viewPadding.top, AppTheme.safeEdge) : 0.0,
      bottomInset: isFull ? math.max(viewPadding.bottom, AppTheme.safeEdge) : (edgeHud ? viewPadding.bottom : 0.0),
      leftInset: useInset ? math.max(viewPadding.left, AppTheme.safeEdge) : 0.0,
      rightInset: isFull ? math.max(viewPadding.right, AppTheme.safeEdge) : 0.0,
      hasPrev: _hasPrev(),
      hasNext: _hasNext(),
      castTrigger: _castTrigger,
      onCastStateChange: (casting) {
        if (mounted && _isCasting != casting) setState(() => _isCasting = casting);
      },
      onBack: () => _playerFull ? _setFullscreen(false) : Navigator.pop(context),
      onEnded: () {
        if (AppSettingsManager.instance.autoPlayNext && _hasNext()) _playNext();
      },
      onPrev: _playPrev,
      onNext: _playNext,
      onFullscreenChange: _setFullscreen,
      onProgress: (cur, dur) {
        _lastCurrentTime = cur;
        _lastDuration = dur;
        _persistHistory(cur, dur);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isFullMode = _playerFull;

    return PopScope(
      canPop: !_isPipActive && !isFullMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (isFullMode) {
          _setFullscreen(false);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: kDefaultSystemUiOverlayStyle,
        child: Scaffold(
          backgroundColor: (_isPipActive || isFullMode) ? Colors.black : AppTheme.bg,
          resizeToAvoidBottomInset: false,
          body: _buildPlayBody(isFullMode: isFullMode),
        ),
      ),
    );
  }

  Widget _buildPlayBody({required bool isFullMode}) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final topInset = viewPadding.top;
    final bottomInset = viewPadding.bottom;
    final leftInset = viewPadding.left;
    final rightInset = viewPadding.right;

    if (_loading && _sources.isEmpty) {
      return Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(leftInset, topInset, rightInset, bottomInset),
            child: const LoadingView(label: '正在打开播放页'),
          ),
          if (!isFullMode)
            Positioned(
              left: math.max(8.0, leftInset + 4.0),
              top: topInset + 4.0,
              child: PlayerBackBtn(onTap: () => Navigator.pop(context)),
            ),
        ],
      );
    }
    if (_errorText.isNotEmpty && _sources.isEmpty) {
      return Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(leftInset, topInset, rightInset, bottomInset),
            child: EmptyState(
              title: '当前内容无法播放',
              subtitle: _errorText,
              icon: Icons.play_disabled_rounded,
            ),
          ),
          if (!isFullMode)
            Positioned(
              left: math.max(8.0, leftInset + 4.0),
              top: topInset + 4.0,
              child: PlayerBackBtn(onTap: () => Navigator.pop(context)),
            ),
        ],
      );
    }

    if (_isPipActive) {
      return SizedBox.expand(
        child: _buildVideoPlayer(isFull: false),
      );
    }

    if (isFullMode) {
      return SizedBox.expand(
        child: _buildVideoPlayer(isFull: true),
      );
    }

    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height && size.height > 0;

    return LivePlayBody(
      isFull: false,
      isSplit: isLandscape,
      playerWidget: _buildVideoPlayer(
        isFull: false,
        edgeHud: isLandscape,
      ),
      activeTab: _activeTab,
      onTabChange: (tab) => setState(() => _activeTab = tab),
      filmId: _filmId,
      picture: _picture,
      name: _name,
      subTitle: _subTitle,
      actor: _actor,
      plot: _plot,
      descriptor: _descriptor,
      sources: _sources,
      playingSourceId: _playingSourceId,
      viewingSourceId: _viewingSourceId,
      episodeIndex: _episodeIndex,
      onViewSource: (id) => setState(() => _viewingSourceId = id),
      onSelectEpisode: (sourceId, index) => _selectEpisode(sourceId, index),
      relateLoading: _relateLoading,
      related: _related,
      onOpenRelated: _openRelated,
      sourceName: _sourceName,
      canDanmaku: _canDanmaku,
      danmakuEnabled: _danmakuEnabled,
      danmakuStatus: _danmakuStatus,
      canCast: _playUrl.trim().isNotEmpty,
      isCasting: _isCasting,
      onToggleDanmaku: _openDanmakuSheet,
      onCast: () => setState(() => _castTrigger++),
      isProbing: _preferController.isProbing,
      probeStatusText: _preferController.statusText,
      probeBySourceId: _preferController.probeBySourceId,
      probingSourceIds: _preferController.probingSourceIds,
      preferredSourceId: _preferController.preferredSourceId,
      onRetestPrefer: _startPreferProbe,
    );
  }
}
