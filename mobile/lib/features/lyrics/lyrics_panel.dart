import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/music_api_client.dart';
import '../../core/api/music_backend.dart';
import '../../core/platform/platform_utils.dart';
import '../../core/artwork/artwork_color_extractor.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/sparkles_text.dart';
import '../player/player_controller.dart';

/// Computes a rich, vibrant Spotify-style solid Lyrics surface color from
/// cover artwork (clamped to medium-deep lightness so both pure white active
/// lines and dark ink upcoming lines remain crisp and legible).
Color spotifyLyricsSurfaceColor(Color? seed) {
  if (seed == null ||
      seed.toARGB32() == ArtworkPalette.fallback.first.toARGB32()) {
    return const Color(0xFF2D6659);
  }
  final hsl = HSLColor.fromColor(seed);
  return hsl
      .withSaturation(hsl.saturation.clamp(0.46, 0.68))
      .withLightness(hsl.lightness.clamp(0.36, 0.43))
      .toColor();
}

enum LyricsViewStatus {
  loading,
  synced,
  plain,
  instrumental,
  missing,
  error,
}

/// Authentic Spotify-style time-synced lyrics panel driven by a 60fps `Ticker`
/// + `playbackTimeProvider` with smooth interpolation, off-screen lazy
/// ListView centering, sleek translucent `±100ms` offset calibration pill, and
/// one-tap fresh re-matching.
class LyricsPanel extends ConsumerStatefulWidget {
  const LyricsPanel({
    super.key,
    required this.track,
    this.large = true,
    this.edgeFade = false,
    this.onColoredSurface = false,
    this.maxHeight,
    this.onShareLines,
  });

  final Song track;
  final bool large;
  final bool edgeFade;
  final bool onColoredSurface;
  final double? maxHeight;
  final void Function(List<String> lines, int activeIndex)? onShareLines;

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
          alignment: 0.34,
          duration: context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        );
        return;
      }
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
                alignment: 0.34,
                duration: context.reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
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
    final hideSyncBar = ref.watch(hideLyricsSyncControlsProvider);
    final sparklesEnabled = ref.watch(lyricsSparklesProvider);
    final artPalette =
        ref.watch(activeArtworkPaletteProvider) ?? ArtworkPalette.fallback;
    final onColor = widget.onColoredSurface;
    final primaryInk = onColor ? Colors.white : c.foreground;
    final secondaryInk = onColor
        ? Colors.white.withValues(alpha: 0.72)
        : c.mutedForeground;
    final upcomingInk = onColor
        ? Colors.black.withValues(alpha: 0.56)
        : c.mutedForeground.withValues(alpha: 0.52);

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
          padding: EdgeInsets.symmetric(
            vertical: widget.large ? 44 : 20,
            horizontal: 6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ShimmerLine(widthFactor: 0.82, onColor: onColor),
              const SizedBox(height: 14),
              _ShimmerLine(widthFactor: 0.64, onColor: onColor),
              const SizedBox(height: 14),
              _ShimmerLine(widthFactor: 0.74, onColor: onColor),
              const SizedBox(height: 18),
              Text(
                'Finding lyrics…',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: secondaryInk,
                ),
              ),
            ],
          ),
        );

      case LyricsViewStatus.instrumental:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 56 : 26),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.music_note_rounded,
                  size: widget.large ? 38 : 28,
                  color: primaryInk.withValues(alpha: 0.85),
                ),
                const SizedBox(height: 10),
                Text(
                  'INSTRUMENTAL',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: widget.large ? 22 : 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3.0,
                    color: primaryInk,
                  ),
                ),
              ],
            ),
          ),
        );

      case LyricsViewStatus.missing:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 44 : 20),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No lyrics found',
                  style: TextStyle(
                    fontSize: widget.large ? 19 : 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: primaryInk,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => _loadForTrack(widget.track, fresh: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: onColor ? Colors.white : c.primary,
                    foregroundColor: onColor ? Colors.black : c.primaryForeground,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.sync_rounded, size: 17),
                  label: const Text(
                    'Search again',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        );

      case LyricsViewStatus.error:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 44 : 20),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _errorMsg ?? "Couldn't load lyrics — check connection.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: widget.large ? 17 : 14.5,
                    fontWeight: FontWeight.w700,
                    color: primaryInk,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => _loadForTrack(widget.track, fresh: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: onColor ? Colors.white : c.primary,
                    foregroundColor: onColor ? Colors.black : c.primaryForeground,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.sync_rounded, size: 17),
                  label: const Text(
                    'Retry',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        );

      case LyricsViewStatus.plain:
        final plainScroll = SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: onColor
                          ? Colors.black.withValues(alpha: 0.24)
                          : c.muted,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Unsynced',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: primaryInk,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _loadForTrack(widget.track, fresh: true),
                    style: TextButton.styleFrom(
                      backgroundColor: onColor
                          ? Colors.black.withValues(alpha: 0.24)
                          : c.muted,
                      foregroundColor: primaryInk,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 14),
                    label: const Text(
                      'Find synced',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _plain ?? '',
                style: TextStyle(
                  fontSize: widget.large ? 22 : 17.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  height: widget.large ? 1.5 : 1.48,
                  color: primaryInk,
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
              horizontal: widget.large ? 6 : 2,
              vertical: widget.large ? 28 : 10,
            ),
            itemCount: _lines.length,
            itemBuilder: (context, i) {
              final line = _lines[i];
              final isActive = i == _activeIndex;
              final isPast = i < _activeIndex;
              final displayText =
                  line.text.trim().isEmpty ? '· · ·' : line.text;

              final Color lineColor;
              if (isActive) {
                lineColor = primaryInk;
              } else if (isPast) {
                lineColor = secondaryInk;
              } else {
                lineColor = upcomingInk;
              }

              return KeyedSubtree(
                key: _lineKeys[i],
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    setState(() {
                      _activeIndex = i;
                      _userDragging = false;
                    });
                    ref.read(playerProvider.notifier).seekToMs(line.ms);
                    _scrollActiveIntoView(i, force: true);
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: widget.large ? 10 : 7,
                    ),
                    child: Builder(
                      builder: (context) {
                      final largeFontSize = isDesktop ? 22.0 : 26.5;
                      final smallFontSize = isDesktop ? 16.0 : 19.5;
                      final fontSize = widget.large ? largeFontSize : smallFontSize;
                      final spacing = widget.large ? -0.55 : -0.35;
                      return AnimatedDefaultTextStyle(
                      duration: context.reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      style: TextStyle(
                        fontSize: fontSize,
                        height: 1.32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: spacing,
                        color: lineColor,
                      ),
                      child: isActive && sparklesEnabled
                          ? SparklesText(
                              text: displayText,
                              textAlign: TextAlign.center,
                              sparklesCount: widget.large ? 10 : 6,
                              colors: artPalette,
                              style: TextStyle(
                                fontSize: fontSize,
                                height: 1.32,
                                fontWeight: FontWeight.w800,
                                letterSpacing: spacing,
                                color: lineColor,
                              ),
                            )
                          : Text(
                              displayText,
                              textAlign: TextAlign.center,
                            ),
                    );
                    },
                    ),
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
              stops: [0.0, 0.08, 0.90, 1.0],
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
                right: 6,
                bottom: 8,
                child: FilledButton.icon(
                  onPressed: () {
                    setState(() => _userDragging = false);
                    _scrollActiveIntoView(_activeIndex, force: true);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: onColor ? Colors.white : c.primary,
                    foregroundColor: onColor ? Colors.black : c.primaryForeground,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                  ),
                  icon: const Icon(Icons.my_location_rounded, size: 15),
                  label: const Text(
                    'Sync',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
          ],
        );

        final offsetBar = hideSyncBar
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: _SpotifySyncPill(
                    offsetMs: _offsetMs,
                    disabled: _savingOffset,
                    onColoredSurface: onColor,
                    onMinus: () => _nudgeOffset(-100),
                    onPlus: () => _nudgeOffset(100),
                    onRematch: () => _loadForTrack(widget.track, fresh: true),
                    onShare: widget.onShareLines == null
                        ? null
                        : () => widget.onShareLines!(
                              _lines
                                  .map((l) => l.text.trim())
                                  .where((t) => t.isNotEmpty)
                                  .toList(),
                              _activeIndex,
                            ),
                  ),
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

/// Compact Spotify-style floating translucent pill for ±100ms timing sync and
/// one-tap LRCLIB lyrics re-match.
class _SpotifySyncPill extends StatelessWidget {
  const _SpotifySyncPill({
    required this.offsetMs,
    required this.disabled,
    required this.onColoredSurface,
    required this.onMinus,
    required this.onPlus,
    required this.onRematch,
    this.onShare,
  });

  final int offsetMs;
  final bool disabled;
  final bool onColoredSurface;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onRematch;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pillBg = onColoredSurface
        ? Colors.black.withValues(alpha: 0.28)
        : c.card;
    final fg = onColoredSurface ? Colors.white : c.foreground;
    final muted = onColoredSurface
        ? Colors.white.withValues(alpha: 0.78)
        : c.mutedForeground;
    final divider = onColoredSurface
        ? Colors.white.withValues(alpha: 0.16)
        : c.border;

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: divider, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SyncNudgeChip(
            icon: Icons.remove_rounded,
            label: '100ms',
            fg: fg,
            disabled: disabled,
            onTap: onMinus,
          ),
          Container(width: 1, height: 16, color: divider),
          Padding(
            padding: const EdgeInsets.only(left: 10, right: 2),
            child: Text(
              offsetMs == 0
                  ? 'in sync'
                  : '${offsetMs > 0 ? '+' : ''}${offsetMs}ms',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: offsetMs == 0 ? muted : fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            onPressed: disabled ? null : onRematch,
            tooltip: 'Re-match lyrics',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            icon: Icon(Icons.sync_rounded, size: 16, color: fg),
          ),
          Container(width: 1, height: 16, color: divider),
          _SyncNudgeChip(
            icon: Icons.add_rounded,
            label: '100ms',
            fg: fg,
            disabled: disabled,
            onTap: onPlus,
          ),
          if (onShare != null) ...[
            Container(width: 1, height: 16, color: divider),
            IconButton(
              onPressed: onShare,
              tooltip: 'Share lyrics PNG',
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(6),
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              icon: Icon(Icons.share_rounded, size: 15, color: fg),
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncNudgeChip extends StatelessWidget {
  const _SyncNudgeChip({
    required this.icon,
    required this.label,
    required this.fg,
    required this.disabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color fg;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: disabled ? null : onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShimmerLine extends StatelessWidget {
  const _ShimmerLine({required this.widthFactor, required this.onColor});

  final double widthFactor;
  final bool onColor;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        height: 18,
        decoration: BoxDecoration(
          color: onColor
              ? Colors.white.withValues(alpha: 0.18)
              : context.colors.muted,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}
