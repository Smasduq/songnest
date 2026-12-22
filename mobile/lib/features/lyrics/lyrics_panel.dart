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

/// Time-synced lyrics panel mirroring `web/src/components/lyrics-panel.tsx`.
/// Driven by a 60fps `Ticker` interpolating smooth playback position + user
/// `offsetMs` so highlighting stays silky smooth on Android.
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
  int _prevPosMs = 0;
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

  Future<void> _loadForTrack(Song track) async {
    final gen = ++_fetchGen;
    _resumeAutoScrollTimer?.cancel();
    setState(() {
      _status = LyricsViewStatus.loading;
      _lines = const [];
      _plain = null;
      _activeIndex = -1;
      _errorMsg = null;
      _prevPosMs = 0;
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

    try {
      final res = await ref.read(musicApiProvider).fetchLyrics(track);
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
      _pinCurrentHighlight();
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
    return enginePosMs + delta.clamp(0, 1200);
  }

  void _onTick(Duration _) {
    if (!mounted || _lines.isEmpty) return;
    final pos = _smoothPositionMs() + _offsetMs;
    if ((pos - _prevPosMs).abs() > 1200) {
      _prevPosMs = pos;
      if (_activeIndex != -1) setState(() => _activeIndex = -1);
      return;
    }
    _prevPosMs = pos;
    final next = activeLyricIndex(_lines, pos);
    if (next != _activeIndex) {
      setState(() => _activeIndex = next);
      _scrollActiveIntoView(next);
    }
  }

  void _pinCurrentHighlight() {
    if (!mounted || _lines.isEmpty) return;
    final pos = ref.read(playbackTimeProvider).position.inMilliseconds + _offsetMs;
    final next = activeLyricIndex(_lines, pos);
    if (next != _activeIndex) {
      setState(() => _activeIndex = next);
      _scrollActiveIntoView(next);
    }
  }

  void _scrollActiveIntoView(int index, {bool force = false}) {
    if (index < 0 || (!force && _userDragging)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _lineKeys[index]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.42,
        duration: context.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _nudgeOffset(int deltaMs) async {
    final next = (_offsetMs + deltaMs).clamp(-5000, 5000);
    setState(() {
      _offsetMs = next;
      _savingOffset = true;
    });
    _pinCurrentHighlight();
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
      if (!ref.read(playerProvider).playing) {
        _pinCurrentHighlight();
      }
    });

    switch (_status) {
      case LyricsViewStatus.loading:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 48 : 20),
          child: Center(
            child: Text(
              'Finding lyrics…',
              style: TextStyle(
                fontSize: widget.large ? 15 : 13.5,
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
                fontSize: widget.large ? 22 : 14,
                fontWeight: FontWeight.w600,
                letterSpacing: 4.0,
                color: c.mutedForeground,
              ),
            ),
          ),
        );

      case LyricsViewStatus.missing:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: widget.large ? 48 : 20),
          child: Center(
            child: Text(
              'No lyrics found',
              style: TextStyle(
                fontSize: widget.large ? 15 : 13.5,
                color: c.mutedForeground,
              ),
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
                    fontSize: widget.large ? 14.5 : 13,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _loadForTrack(widget.track),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    side: BorderSide(color: c.border.withValues(alpha: 0.6)),
                  ),
                  icon: Icon(LucideIcons.refreshCw, size: 14, color: c.foreground),
                  label: Text('Retry', style: TextStyle(color: c.foreground)),
                ),
              ],
            ),
          ),
        );

      case LyricsViewStatus.plain:
        final plainScroll = SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(
            _plain ?? '',
            style: TextStyle(
              fontSize: widget.large ? 18 : 14.5,
              height: widget.large ? 1.8 : 1.6,
              color: c.foreground.withValues(alpha: 0.9),
            ),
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
                fontSize: widget.large ? 23 : 15,
                height: widget.large ? 1.38 : 1.4,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                letterSpacing: widget.large ? -0.4 : -0.1,
                color: isActive
                    ? c.foreground
                    : isPast
                        ? c.mutedForeground.withValues(alpha: 0.4)
                        : c.mutedForeground.withValues(alpha: 0.78),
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
                      vertical: widget.large ? 9 : 6,
                    ),
                    decoration: !widget.large && isActive
                        ? BoxDecoration(
                            color: c.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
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
                    backgroundColor: c.foreground,
                    foregroundColor: c.background,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                  ),
                  icon: const Icon(LucideIcons.locateFixed, size: 13),
                  label: const Text(
                    'Sync to current',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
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
              Text(
                _offsetMs == 0
                    ? 'in sync'
                    : '${_offsetMs > 0 ? '+' : ''}${_offsetMs}ms',
                style: TextStyle(
                  fontSize: 13,
                  color: c.mutedForeground.withValues(alpha: 0.8),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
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
        backgroundColor: c.card.withValues(alpha: 0.6),
        foregroundColor: c.mutedForeground,
        side: BorderSide(color: c.border.withValues(alpha: 0.6)),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        minimumSize: const Size(0, 34),
      ),
      icon: Icon(icon, size: 14),
      label: Text(
        label,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
      ),
    );
  }
}
