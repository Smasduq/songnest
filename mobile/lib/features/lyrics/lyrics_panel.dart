import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/api/music_api_client.dart';
import '../../core/api/music_backend.dart';
import '../../core/artwork/artwork_color_extractor.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/sparkles_text.dart';
import '../player/player_controller.dart';

enum LyricsViewStatus {
  loading,
  synced,
  plain,
  instrumental,
  missing,
  error,
}

/// Time-synced lyrics panel driven by a 60fps `Ticker` + `playbackTimeProvider`
/// with smooth interpolation, off-screen lazy ListView centering, persistent
/// `±100ms` offset calibration, and one-tap fresh re-matching.
class LyricsPanel extends ConsumerStatefulWidget {
  const LyricsPanel({
    super.key,
    required this.track,
    this.large = true,
    this.edgeFade = false,
    this.maxHeight,
  });

  final Song track;
  final bool large;
  final bool edgeFade;
  final double? maxHeight;

  @override
  ConsumerState<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends ConsumerState<LyricsPanel>
    with SingleTickerProviderStateMixin {
  LyricsViewStatus _status = LyricsViewStatus.loading;
  List<LyricLine> _lines = const [];
  String? _plain;
  int _offsetMs = 0;
  int _activeIndex = -1;
  bool _savingOffset = false;
  String? _errorMsg;
  ArtworkPalette _palette = ArtworkPalette.fallback;

  late final Ticker _ticker;
  final ScrollController _scrollCtrl = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};

  int _fetchGen = 0;
  DateTime _lastPosSyncAt = DateTime.now();
  int _lastEnginePosMs = 0;

  bool _userDragging = false;
  Timer? _resumeAutoScrollTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _loadForTrack(widget.track);
    _syncTickerState();
  }

  @override
  void didUpdateWidget(covariant LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id ||
        oldWidget.track.title != widget.track.title) {
      _loadForTrack(widget.track);
    }
  }

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
    _ticker.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadForTrack(Song track, {bool fresh = false}) async {
    final gen = ++_fetchGen;
    _resumeAutoScrollTimer?.cancel();
    setState(() {
      _status = LyricsViewStatus.loading;
      _lines = const [];
      _plain = null;
      _activeIndex = -1;
      _errorMsg = null;
      _userDragging = false;
      _lineKeys.clear();
    });

    // Extract artwork palette concurrently for SparklesText.
    unawaited(
      ref
          .read(artworkColorExtractorProvider)
          .extractFromUrl(track.coverUrl)
          .then((palette) {
        if (mounted && gen == _fetchGen) {
          setState(() => _palette = palette);
        }
      }),
    );

    // Fill duration from active audio player if track metadata had 0s.
    final liveDurSecs = ref.read(playbackTimeProvider).duration.inSeconds;
    final queryTrack = (track.duration <= 0 && liveDurSecs > 0)
        ? track.copyWith(duration: liveDurSecs)
        : track;

    try {
      final res = await ref
          .read(musicApiProvider)
          .fetchLyrics(queryTrack, fresh: fresh);
      if (!mounted || gen != _fetchGen) return;
      final synced = res.synced;
      final plain = res.plain;
      setState(() {
        _offsetMs = res.offsetMs;
        if (res.instrumental) {
          _status = LyricsViewStatus.instrumental;
        } else if (synced != null && synced.isNotEmpty) {
          _lines = synced;
          for (var i = 0; i < synced.length; i++) {
            _lineKeys[i] = GlobalKey();
          }
          _status = LyricsViewStatus.synced;
        } else if (plain != null && plain.trim().isNotEmpty) {
          _plain = plain;
          _status = LyricsViewStatus.plain;
        } else {
          _status = LyricsViewStatus.missing;
        }
      });
      _lastEnginePosMs = ref.read(playbackTimeProvider).position.inMilliseconds;
      _lastPosSyncAt = DateTime.now();
      _pinCurrentHighlight(forceScroll: true);
      _syncTickerState();
    } catch (e) {
      if (!mounted || gen != _fetchGen) return;
      final msg = e.toString();
      if (msg == 'No lyrics found') {
        setState(() => _status = LyricsViewStatus.missing);
      } else {
        setState(() {
          _errorMsg = friendlyNetworkError(e);
          _status = LyricsViewStatus.error;
        });
      }
      _syncTickerState();
    }
  }

  void _syncTickerState() {
    if (!mounted) return;
    final playing = ref.read(playerProvider).playing;
    final shouldTick = playing && _lines.isNotEmpty;
    if (shouldTick && !_ticker.isActive) {
      _lastEnginePosMs = ref.read(playbackTimeProvider).position.inMilliseconds;
      _lastPosSyncAt = DateTime.now();
      _ticker.start();
    } else if (!shouldTick && _ticker.isActive) {
      _ticker.stop();
      _pinCurrentHighlight();
    }
  }

  int _smoothPositionMs() {
    final enginePosMs = ref.read(playbackTimeProvider).position.inMilliseconds;
    final playing = ref.read(playerProvider).playing;
    if (enginePosMs != _lastEnginePosMs) {
      _lastEnginePosMs = enginePosMs;
      _lastPosSyncAt = DateTime.now();
    }
    if (!playing) return enginePosMs;
    // Smoothly interpolate between audio engine position ticks (~200ms) without
    // overshooting during buffering or stalls.
    final delta = DateTime.now().difference(_lastPosSyncAt).inMilliseconds;
    return enginePosMs + delta.clamp(0, 350);
  }

  void _onTick(Duration _) {
    if (!mounted || _lines.isEmpty) return;
    final pos = _smoothPositionMs() + _offsetMs;
    final next = activeLyricIndex(_lines, pos);
    if (next != _activeIndex) {
      setState(() => _activeIndex = next);
      _scrollActiveIntoView(next);
    }
  }

  void _pinCurrentHighlight({bool forceScroll = false}) {
    if (!mounted || _lines.isEmpty) return;
    final pos =
        ref.read(playbackTimeProvider).position.inMilliseconds + _offsetMs;
    final next = activeLyricIndex(_lines, pos);
    if (next != _activeIndex) {
      setState(() => _activeIndex = next);
      _scrollActiveIntoView(next, force: forceScroll);
    } else if (forceScroll && next >= 0) {
      _scrollActiveIntoView(next, force: true);
    }
  }

  void _scrollActiveIntoView(int index, {bool force = false}) {
    if (index < 0 || (!force && _userDragging)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _lineKeys[index]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.40,
          duration: context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
        return;
      }
      // Target item isn't built yet by lazy ListView.builder (e.g. after seek
      // or opening lyrics mid-song): jump to approximate scroll offset first,
      // then center precisely once rendered.
      if (_scrollCtrl.hasClients && _lines.isNotEmpty) {
        final maxExt = _scrollCtrl.position.maxScrollExtent;
        if (maxExt > 0) {
          final frac = (index / _lines.length).clamp(0.0, 1.0);
          final approx = (frac * maxExt).clamp(0.0, maxExt);
          _scrollCtrl.jumpTo(approx);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final builtCtx = _lineKeys[index]?.currentContext;
            if (builtCtx != null) {
              Scrollable.ensureVisible(
                builtCtx,
                alignment: 0.40,
                duration: context.reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              );
            }
          });
        }
      }
    });
  }

  Future<void> _nudgeOffset(int deltaMs) async {
    final next = (_offsetMs + deltaMs).clamp(-5000, 5000);
    setState(() {
      _offsetMs = next;
      _savingOffset = true;
    });
    _pinCurrentHighlight(forceScroll: true);
    try {
      final saved =
          await ref.read(musicApiProvider).setLyricOffset(widget.track.id, next);
      if (mounted) setState(() => _offsetMs = saved);
    } catch (_) {
      // Offline: keep local session offset.
    } finally {
      if (mounted) setState(() => _savingOffset = false);
    }
  }

  void _handleUserScroll(UserScrollNotification n) {
    if (n.direction != ScrollDirection.idle) {
      _resumeAutoScrollTimer?.cancel();
      if (!_userDragging) setState(() => _userDragging = true);
    } else if (_userDragging) {
      _resumeAutoScrollTimer?.cancel();
      _resumeAutoScrollTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() => _userDragging = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    // Keep Ticker synced when play/pause or seek occurs.
    ref.listen<bool>(playerProvider.select((s) => s.playing), (_, _) {
      _syncTickerState();
    });
    ref.listen<Duration>(playbackTimeProvider.select((s) => s.position),
        (_, pos) {
      _lastEnginePosMs = pos.inMilliseconds;
      _lastPosSyncAt = DateTime.now();
      _pinCurrentHighlight();
    });

    switch (_status) {
      case LyricsViewStatus.loading:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 48 : 20),
          child: Center(
            child: Text(
              'Finding lyrics…',
              style: TextStyle(
                fontSize: widget.large ? 16 : 14,
                fontWeight: FontWeight.w600,
                color: c.mutedForeground,
              ),
            ),
          ),
        );

      case LyricsViewStatus.instrumental:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 52 : 24),
          child: Center(
            child: SparklesText(
              text: 'INSTRUMENTAL',
              sparklesCount: widget.large ? 12 : 8,
              colors: _palette,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: widget.large ? 24 : 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 4.0,
                color: c.mutedForeground,
              ),
            ),
          ),
        );

      case LyricsViewStatus.missing:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 40 : 18),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No lyrics found',
                  style: TextStyle(
                    fontSize: widget.large ? 16 : 14,
                    fontWeight: FontWeight.w600,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _loadForTrack(widget.track, fresh: true),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    side: BorderSide(
                      color: c.border.withValues(alpha: 0.8),
                      width: 1.6,
                    ),
                  ),
                  icon: Icon(LucideIcons.refreshCw, size: 14, color: c.foreground),
                  label: Text(
                    'Search again',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: c.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

      case LyricsViewStatus.error:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 40 : 18),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _errorMsg ?? 'Lyrics unavailable — check connection.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: widget.large ? 15 : 13.5,
                    fontWeight: FontWeight.w500,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _loadForTrack(widget.track, fresh: true),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    side: BorderSide(
                      color: c.border.withValues(alpha: 0.8),
                      width: 1.6,
                    ),
                  ),
                  icon: Icon(LucideIcons.refreshCw, size: 14, color: c.foreground),
                  label: Text(
                    'Retry',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: c.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

      case LyricsViewStatus.plain:
        final plainScroll = SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'UNSYNCED LYRICS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.8,
                      color: c.mutedForeground,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _loadForTrack(widget.track, fresh: true),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: Icon(LucideIcons.refreshCw, size: 13, color: c.primary),
                    label: Text(
                      'Find synced',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _plain ?? '',
                style: TextStyle(
                  fontSize: widget.large ? 19 : 15.5,
                  fontWeight: FontWeight.w600,
                  height: widget.large ? 1.8 : 1.6,
                  color: c.foreground.withValues(alpha: 0.92),
                ),
              ),
            ],
          ),
        );
        return widget.maxHeight != null
            ? ConstrainedBox(
                constraints: BoxConstraints(maxHeight: widget.maxHeight!),
                child: plainScroll,
              )
            : plainScroll;

      case LyricsViewStatus.synced:
        Widget list = NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            _handleUserScroll(n);
            return false;
          },
          child: ListView.builder(
            controller: _scrollCtrl,
            padding: EdgeInsets.symmetric(
              horizontal: widget.large ? 8 : 10,
              vertical: widget.large ? 28 : 12,
            ),
            itemCount: _lines.length,
            itemBuilder: (context, i) {
              final line = _lines[i];
              final isActive = i == _activeIndex;
              final isPast = i < _activeIndex;
              final displayText =
                  line.text.trim().isEmpty ? '· · ·' : line.text;

              final lineStyle = TextStyle(
                fontSize: widget.large ? (isActive ? 25 : 22) : 16,
                height: widget.large ? 1.38 : 1.42,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: widget.large ? -0.4 : -0.1,
                color: isActive
                    ? c.foreground
                    : isPast
                        ? c.mutedForeground.withValues(alpha: 0.45)
                        : c.mutedForeground.withValues(alpha: 0.80),
              );

              return KeyedSubtree(
                key: _lineKeys[i],
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _activeIndex = i;
                      _userDragging = false;
                    });
                    ref.read(playerProvider.notifier).seekToMs(line.ms);
                    _scrollActiveIntoView(i, force: true);
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: context.reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.large ? 12 : 8,
                      vertical: widget.large ? 10 : 7,
                    ),
                    decoration: isActive
                        ? BoxDecoration(
                            color: c.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: c.primary.withValues(alpha: 0.35),
                              width: 1.5,
                            ),
                          )
                        : null,
                    child: isActive
                        ? SparklesText(
                            text: displayText,
                            sparklesCount: widget.large ? 10 : 6,
                            colors: _palette,
                            style: lineStyle,
                          )
                        : Text(displayText, style: lineStyle),
                  ),
                ),
              );
            },
          ),
        );

        if (widget.edgeFade) {
          list = ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0.0, 0.08, 0.92, 1.0],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: list,
          );
        }

        final listContainer = Stack(
          children: [
            if (widget.maxHeight != null)
              SizedBox(height: widget.maxHeight, child: list)
            else
              Positioned.fill(child: list),
            if (_userDragging && _activeIndex >= 0)
              Positioned(
                right: 12,
                bottom: 10,
                child: FilledButton.icon(
                  onPressed: () {
                    setState(() => _userDragging = false);
                    _scrollActiveIntoView(_activeIndex, force: true);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 36),
                  ),
                  icon: const Icon(LucideIcons.locateFixed, size: 14),
                  label: const Text(
                    'Sync to current',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        );

        final offsetBar = Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _OffsetPillButton(
                label: '100ms',
                icon: LucideIcons.minus,
                disabled: _savingOffset,
                onTap: () => _nudgeOffset(-100),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _offsetMs == 0
                        ? 'in sync'
                        : '${_offsetMs > 0 ? '+' : ''}${_offsetMs}ms',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: c.mutedForeground,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: () => _loadForTrack(widget.track, fresh: true),
                    tooltip: 'Re-match lyrics',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      LucideIcons.refreshCw,
                      size: 14,
                      color: c.mutedForeground,
                    ),
                  ),
                ],
              ),
              _OffsetPillButton(
                label: '100ms',
                icon: LucideIcons.plus,
                disabled: _savingOffset,
                onTap: () => _nudgeOffset(100),
              ),
            ],
          ),
        );

        if (widget.maxHeight != null) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              listContainer,
              offsetBar,
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: listContainer),
            offsetBar,
          ],
        );
    }
  }
}

class _OffsetPillButton extends StatelessWidget {
  const _OffsetPillButton({
    required this.label,
    required this.icon,
    required this.disabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return OutlinedButton.icon(
      onPressed: disabled ? null : onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: c.card.withValues(alpha: 0.78),
        foregroundColor: c.foreground,
        side: BorderSide(color: c.border.withValues(alpha: 0.8), width: 1.6),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        minimumSize: const Size(0, 36),
      ),
      icon: Icon(icon, size: 14),
      label: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}
