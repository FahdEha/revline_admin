// lib/features/auth/widgets/watch_demo_player.dart
//
// Full-screen "Watch Demo" overlay for the auth pages (Login / Register).
//
// * Plays the static web asset `web/demo/watch-demo.mp4` (H.264 + poster +
//   WebVTT subtitles in English and Egyptian Arabic) through a native
//   <video> element, so the browser streams it and renders the subtitles.
// * Custom controls: play/pause, timeline with chapter markers, volume,
//   subtitles, fullscreen, close, keyboard (Esc, Space/K, ←/→, F, M).
// * Pushed as its own route, so closing it restores the page as it was.
//
// Chapter start times come from the video edit
// (demo_video/edit/src/timeline.ts). Keep them in sync if the video changes.

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui';

import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import '../../../core/i18n/i18n.dart';
import 'auth_shell.dart';

/// Where the demo starts playing.
enum WatchDemoStart { registration, login }

class _Chapter {
  const _Chapter(this.title, this.start);
  final String title;
  final double start; // seconds
}

const List<_Chapter> _kChapters = [
  _Chapter('Create your center', 4.2),
  _Chapter('Account details', 24.8),
  _Chapter('Service code & free trial', 39.4),
  _Chapter('Sign in', 53.0),
];

const String _kVideo = 'demo/watch-demo.mp4';
const String _kPoster = 'demo/watch-demo-poster.jpg';
const Map<String, String> _kSubtitles = {
  'en': 'demo/watch-demo.en.vtt',
  'ar': 'demo/watch-demo.ar.vtt',
};

/// Opens the demo overlay. [start] picks the first chapter to play.
Future<void> showWatchDemo(BuildContext context, {WatchDemoStart start = WatchDemoStart.registration}) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      // Opaque: the auth page underneath stays alive (and is restored on
      // close) but is not painted, so nothing shows through the player.
      opaque: true,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, _) => _WatchDemoOverlay(start: start),
      transitionsBuilder: (context, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        child: child,
      ),
    ),
  );
}

enum _Load { loading, ready, error }

class _WatchDemoOverlay extends StatefulWidget {
  const _WatchDemoOverlay({required this.start});
  final WatchDemoStart start;

  @override
  State<_WatchDemoOverlay> createState() => _WatchDemoOverlayState();
}

class _WatchDemoOverlayState extends State<_WatchDemoOverlay> {
  web.HTMLVideoElement? _video;
  final Map<String, web.HTMLTrackElement> _tracks = {};
  final List<(String, JSFunction)> _listeners = [];
  JSFunction? _fullscreenListener;
  Timer? _ticker;
  final FocusNode _focus = FocusNode(debugLabel: 'watch-demo');

  _Load _load = _Load.loading;
  bool _buffering = false;
  bool _playing = false;
  bool _ended = false;
  bool _muted = false;
  double _volume = 1;
  double _position = 0;
  double _duration = 0;
  double? _scrub; // timeline value while dragging
  bool _startApplied = false;
  bool _fullscreen = false;
  late String _subtitles = I18n.isArabic ? 'ar' : 'en'; // 'en' | 'ar' | 'off'

  double get _startAt => widget.start == WatchDemoStart.login ? _kChapters[3].start : _kChapters[0].start;

  @override
  void initState() {
    super.initState();
    _ensureCueStyle();
    _fullscreenListener = ((web.Event _) {
      if (mounted) setState(() => _fullscreen = web.document.fullscreenElement != null);
    }).toJS;
    web.document.addEventListener('fullscreenchange', _fullscreenListener);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    web.document.removeEventListener('fullscreenchange', _fullscreenListener);
    if (web.document.fullscreenElement != null) {
      web.document.exitFullscreen().toDart.catchError((_) => null);
    }
    final v = _video;
    if (v != null) {
      for (final (type, fn) in _listeners) {
        v.removeEventListener(type, fn);
      }
      v.pause();
      // Stop any further download of the video.
      v.removeAttribute('src');
      v.load();
    }
    _focus.dispose();
    super.dispose();
  }

  // ─────────────────────────── <video> setup ───────────────────────────

  /// Styles the subtitles once per page (`::cue` cannot be set inline).
  static void _ensureCueStyle() {
    const id = 'revline-demo-cue-style';
    if (web.document.getElementById(id) != null) return;
    final style = web.document.createElement('style') as web.HTMLStyleElement
      ..id = id
      ..textContent = 'video.revline-demo::cue{'
          'background:rgba(12,10,11,.78);color:#F2E8D8;'
          "font-family:Inter,'Segoe UI',Tahoma,Arial,sans-serif;"
          'font-size:clamp(13px,2.1vw,24px);line-height:1.45;}';
    web.document.head?.appendChild(style);
  }

  void _onVideoCreated(Object element) {
    final v = element as web.HTMLVideoElement;
    _video = v;
    v
      ..className = 'revline-demo'
      ..preload = 'auto'
      ..playsInline = true
      ..poster = _kPoster
      ..controls = false;
    v.setAttribute('aria-label', I18n.translate('Watch Demo'));
    v.style
      ..width = '100%'
      ..height = '100%'
      ..objectFit = 'contain'
      ..backgroundColor = '#000'
      ..display = 'block';

    _subtitlesFor(v);

    void on(String type, void Function() handler) {
      final fn = ((web.Event _) => handler()).toJS;
      v.addEventListener(type, fn);
      _listeners.add((type, fn));
    }

    on('loadedmetadata', () {
      _duration = v.duration.isFinite ? v.duration : 0;
      if (!_startApplied) {
        _startApplied = true;
        v.currentTime = _startAt;
        _position = _startAt;
      }
      _applySubtitles();
      _set(() => _load = _Load.ready);
      _play();
    });
    on('play', () => _set(() {
          _playing = true;
          _ended = false;
        }));
    on('pause', () => _set(() => _playing = false));
    on('ended', () => _set(() {
          _playing = false;
          _ended = true;
        }));
    on('waiting', () => _set(() => _buffering = true));
    on('playing', () => _set(() => _buffering = false));
    on('canplay', () => _set(() => _buffering = false));
    on('seeked', () => _set(() => _position = v.currentTime));
    on('volumechange', () => _set(() {
          _muted = v.muted;
          _volume = v.volume;
        }));
    on('error', () => _set(() => _load = _Load.error));

    v.src = _kVideo;
    _ticker = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final cur = _video;
      if (cur == null || !mounted || _scrub != null) return;
      final t = cur.currentTime;
      if ((t - _position).abs() > 0.05) setState(() => _position = t);
    });
  }

  void _subtitlesFor(web.HTMLVideoElement v) {
    const labels = {'en': 'English', 'ar': 'العربية'};
    for (final entry in _kSubtitles.entries) {
      final track = web.document.createElement('track') as web.HTMLTrackElement
        ..kind = 'subtitles'
        ..srclang = entry.key
        ..label = labels[entry.key]!
        ..src = entry.value;
      v.appendChild(track);
      _tracks[entry.key] = track;
    }
  }

  void _applySubtitles() {
    _tracks.forEach((lang, el) {
      el.track.mode = lang == _subtitles ? 'showing' : 'disabled';
    });
  }

  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  // ───────────────────────────── actions ─────────────────────────────

  void _play() {
    final v = _video;
    if (v == null) return;
    if (_ended) v.currentTime = 0;
    // Autoplay may be refused by the browser; the big play button then shows.
    v.play().toDart.catchError((_) => null);
  }

  void _togglePlay() {
    final v = _video;
    if (v == null || _load != _Load.ready) return;
    if (_playing) {
      v.pause();
    } else {
      _play();
    }
  }

  void _seek(double seconds) {
    final v = _video;
    if (v == null || _duration <= 0) return;
    final t = seconds.clamp(0.0, _duration);
    v.currentTime = t;
    setState(() {
      _position = t;
      _ended = false;
    });
  }

  void _jumpToChapter(int i) {
    _seek(_kChapters[i].start);
    _play(); // no-op when already playing
  }

  void _toggleMute() {
    final v = _video;
    if (v == null) return;
    v.muted = !v.muted;
    if (!v.muted && v.volume == 0) v.volume = 0.6;
  }

  void _setVolume(double value) {
    final v = _video;
    if (v == null) return;
    v.volume = value;
    v.muted = value == 0;
  }

  void _setSubtitles(String lang) {
    setState(() => _subtitles = lang);
    _applySubtitles();
  }

  bool get _canDocumentFullscreen => web.document.fullscreenEnabled;

  void _toggleFullscreen() {
    if (web.document.fullscreenElement != null) {
      web.document.exitFullscreen().toDart.catchError((_) => null);
      return;
    }
    if (_canDocumentFullscreen) {
      web.document.documentElement?.requestFullscreen().toDart.catchError((_) => null);
      return;
    }
    // iOS Safari: only the <video> itself can go fullscreen (native player).
    final v = _video as JSObject?;
    if (v != null && v.has('webkitEnterFullscreen')) {
      v.callMethod('webkitEnterFullscreen'.toJS);
    }
  }

  void _retry() {
    final v = _video;
    if (v == null) return;
    setState(() {
      _load = _Load.loading;
      _startApplied = false;
    });
    v.src = _kVideo;
    v.load();
  }

  void _close() => Navigator.of(context).maybePop();

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      _close();
    } else if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      _togglePlay();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seek(_position + 5);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seek(_position - 5);
    } else if (k == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
    } else if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  int get _currentChapter {
    final t = _scrub ?? _position;
    var idx = -1;
    for (var i = 0; i < _kChapters.length; i++) {
      if (t >= _kChapters[i].start - 0.05) idx = i;
    }
    return idx;
  }

  // ───────────────────────────── build ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 640;
    final pad = compact ? 12.0 : 28.0;

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          // Own backdrop: hides the auth page behind the player.
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.6, -0.9),
              radius: 1.4,
              colors: [Color(0xFF240911), Color(0xFF0C0A0B)],
            ),
          ),
          child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad, pad * 0.6, pad, pad * 0.6),
            child: Column(
              children: [
                _TopBar(compact: compact, onClose: _close),
                SizedBox(height: compact ? 10 : 14),
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(compact ? 12 : 18),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            const ColoredBox(color: Colors.black),
                            HtmlElementView.fromTagName(
                              tagName: 'video',
                              onElementCreated: _onVideoCreated,
                              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
                            ),
                            // Tap the picture to play / pause.
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _togglePlay,
                              onDoubleTap: _toggleFullscreen,
                            ),
                            if (_load == _Load.loading || (_buffering && _playing))
                              const Center(child: _Spinner()),
                            if (_load == _Load.ready && !_playing && !_buffering)
                              Center(child: _BigPlay(ended: _ended, onTap: _play)),
                            if (_load == _Load.error) _ErrorState(onRetry: _retry, onClose: _close),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: compact ? 10 : 14),
                _ChapterBar(current: _currentChapter, onSelect: _load == _Load.ready ? _jumpToChapter : null),
                const SizedBox(height: 10),
                Directionality(
                  // Media timelines read left-to-right in both languages.
                  textDirection: TextDirection.ltr,
                  child: _Controls(
                    compact: compact,
                    enabled: _load == _Load.ready,
                    playing: _playing,
                    ended: _ended,
                    position: _scrub ?? _position,
                    duration: _duration,
                    muted: _muted,
                    volume: _volume,
                    subtitles: _subtitles,
                    fullscreen: _fullscreen,
                    onTogglePlay: _togglePlay,
                    onScrubStart: (v) => setState(() => _scrub = v),
                    onScrub: (v) => setState(() => _scrub = v),
                    onScrubEnd: (v) {
                      setState(() => _scrub = null);
                      _seek(v);
                    },
                    onToggleMute: _toggleMute,
                    onVolume: _setVolume,
                    onSubtitles: _setSubtitles,
                    onFullscreen: _toggleFullscreen,
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
//  PIECES
// ═══════════════════════════════════════════════════════════════

const Color _cream = Color(0xFFF2E8D8);

String _fmt(double s) {
  if (!s.isFinite || s < 0) s = 0;
  final m = s ~/ 60;
  final sec = (s % 60).floor();
  return '$m:${sec.toString().padLeft(2, '0')}';
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.compact, required this.onClose});
  final bool compact;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AuthTheme.ctaGradient),
          child: const Icon(CupertinoIcons.play_fill, size: 13, color: Colors.white),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Watch Demo', maxLines: 1, overflow: TextOverflow.ellipsis, style: AuthTheme.display(compact ? 16 : 19, color: _cream)),
              if (!compact)
                Text(
                  'Getting started with Revline',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AuthTheme.body(12, color: AuthTheme.textMuted),
                ),
            ],
          ),
        ),
        _GlassIconButton(
          icon: CupertinoIcons.xmark,
          tooltip: 'Close',
          onTap: onClose,
          size: compact ? 40 : 44,
        ),
      ],
    );
  }
}

class _ChapterBar extends StatelessWidget {
  const _ChapterBar({required this.current, required this.onSelect});
  final int current;
  final void Function(int)? onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _kChapters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final active = i == current;
          return Semantics(
            button: true,
            selected: active,
            child: MouseRegion(
              cursor: onSelect == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onSelect == null ? null : () => onSelect!(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: active ? AuthTheme.crimson.withValues(alpha: 0.28) : Colors.white.withValues(alpha: 0.07),
                    border: Border.all(color: active ? AuthTheme.crimsonSoft.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('0${i + 1}', style: AuthTheme.mono(11, color: active ? AuthTheme.crimsonSoft : AuthTheme.textMuted)),
                      const SizedBox(width: 8),
                      Text(
                        _kChapters[i].title,
                        style: AuthTheme.body(12.5, color: active ? _cream : AuthTheme.textSecondary, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.compact,
    required this.enabled,
    required this.playing,
    required this.ended,
    required this.position,
    required this.duration,
    required this.muted,
    required this.volume,
    required this.subtitles,
    required this.fullscreen,
    required this.onTogglePlay,
    required this.onScrubStart,
    required this.onScrub,
    required this.onScrubEnd,
    required this.onToggleMute,
    required this.onVolume,
    required this.onSubtitles,
    required this.onFullscreen,
  });

  final bool compact, enabled, playing, ended, muted, fullscreen;
  final double position, duration, volume;
  final String subtitles;
  final VoidCallback onTogglePlay, onToggleMute, onFullscreen;
  final ValueChanged<double> onScrubStart, onScrub, onScrubEnd, onVolume;
  final ValueChanged<String> onSubtitles;

  @override
  Widget build(BuildContext context) {
    final max = duration > 0 ? duration : 1.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: EdgeInsets.fromLTRB(compact ? 8 : 14, 6, compact ? 8 : 14, 8),
          color: Colors.white.withValues(alpha: 0.07),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Timeline(
                enabled: enabled,
                value: position.clamp(0.0, max),
                max: max,
                onStart: onScrubStart,
                onChanged: onScrub,
                onEnd: onScrubEnd,
              ),
              Row(
                children: [
                  _GlassIconButton(
                    icon: playing ? CupertinoIcons.pause_fill : (ended ? CupertinoIcons.arrow_counterclockwise : CupertinoIcons.play_fill),
                    tooltip: playing ? 'Pause' : (ended ? 'Replay' : 'Play'),
                    onTap: enabled ? onTogglePlay : null,
                    filled: true,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${_fmt(position)} / ${_fmt(duration)}',
                    style: AuthTheme.mono(compact ? 11 : 12, color: AuthTheme.textSecondary, weight: FontWeight.w500),
                  ),
                  const Spacer(),
                  _GlassIconButton(
                    icon: muted || volume == 0 ? CupertinoIcons.speaker_slash_fill : CupertinoIcons.speaker_2_fill,
                    tooltip: muted ? 'Unmute' : 'Mute',
                    onTap: enabled ? onToggleMute : null,
                  ),
                  if (!compact)
                    SizedBox(
                      width: 110,
                      child: SliderTheme(
                        data: _sliderTheme(context, thin: true),
                        child: Slider(
                          value: muted ? 0 : volume.clamp(0.0, 1.0),
                          onChanged: enabled ? onVolume : null,
                          semanticFormatterCallback: (v) => '${I18n.translate('Volume')} ${(v * 100).round()}%',
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  _SubtitlesButton(value: subtitles, onChanged: onSubtitles),
                  const SizedBox(width: 4),
                  _GlassIconButton(
                    icon: fullscreen ? CupertinoIcons.fullscreen_exit : CupertinoIcons.fullscreen,
                    tooltip: fullscreen ? 'Exit fullscreen' : 'Fullscreen',
                    onTap: onFullscreen,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

SliderThemeData _sliderTheme(BuildContext context, {bool thin = false}) {
  return SliderTheme.of(context).copyWith(
    trackHeight: thin ? 3 : 4,
    activeTrackColor: AuthTheme.crimson,
    inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
    thumbColor: _cream,
    overlayColor: AuthTheme.crimson.withValues(alpha: 0.18),
    thumbShape: RoundSliderThumbShape(enabledThumbRadius: thin ? 6 : 7),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
    disabledActiveTrackColor: Colors.white.withValues(alpha: 0.2),
    disabledInactiveTrackColor: Colors.white.withValues(alpha: 0.1),
    disabledThumbColor: Colors.white.withValues(alpha: 0.3),
  );
}

class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.enabled,
    required this.value,
    required this.max,
    required this.onStart,
    required this.onChanged,
    required this.onEnd,
  });
  final bool enabled;
  final double value, max;
  final ValueChanged<double> onStart, onChanged, onEnd;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: LayoutBuilder(
        builder: (context, c) {
          // Slider has 24px of internal padding on each side at this overlay size.
          const inset = 14.0;
          final w = c.maxWidth - inset * 2;
          return Stack(
            alignment: Alignment.center,
            children: [
              // Chapter markers
              for (final ch in _kChapters)
                Positioned(
                  left: inset + w * (ch.start / max).clamp(0.0, 1.0) - 1,
                  top: 9,
                  bottom: 9,
                  child: IgnorePointer(
                    child: Container(width: 2, color: _cream.withValues(alpha: 0.55)),
                  ),
                ),
              SliderTheme(
                data: _sliderTheme(context).copyWith(
                  padding: const EdgeInsets.symmetric(horizontal: inset),
                ),
                child: Slider(
                  value: value,
                  max: max,
                  onChangeStart: enabled ? onStart : null,
                  onChanged: enabled ? onChanged : null,
                  onChangeEnd: enabled ? onEnd : null,
                  semanticFormatterCallback: (v) => _fmt(v),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SubtitlesButton extends StatelessWidget {
  const _SubtitlesButton({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String)>[('en', 'English'), ('ar', 'العربية'), ('off', 'Subtitles off')];
    return PopupMenuButton<String>(
      tooltip: I18n.translate('Subtitles'),
      initialValue: value,
      onSelected: onChanged,
      color: const Color(0xFF1A1316),
      position: PopupMenuPosition.over,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (context) => [
        for (final (code, label) in items)
          PopupMenuItem<String>(
            value: code,
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: code == value ? const Icon(CupertinoIcons.checkmark_alt, size: 15, color: AuthTheme.crimsonSoft) : null,
                ),
                Text(label, style: AuthTheme.body(13, color: _cream)),
              ],
            ),
          ),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: value == 'off' ? Colors.transparent : AuthTheme.crimson.withValues(alpha: 0.22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.captions_bubble, size: 17, color: _cream),
            const SizedBox(width: 6),
            Text(value == 'off' ? 'Off' : value.toUpperCase(), style: AuthTheme.mono(11, color: _cream)),
          ],
        ),
      ),
    );
  }
}

class _GlassIconButton extends StatefulWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 40,
    this.filled = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final bool filled;

  @override
  State<_GlassIconButton> createState() => _GlassIconButtonState();
}

class _GlassIconButtonState extends State<_GlassIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Tooltip(
      message: I18n.translate(widget.tooltip),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: I18n.translate(widget.tooltip),
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: widget.filled && enabled ? AuthTheme.ctaGradient : null,
                color: widget.filled && enabled ? null : Colors.white.withValues(alpha: _hover && enabled ? 0.14 : 0.07),
              ),
              child: Icon(widget.icon, size: widget.size * 0.42, color: enabled ? _cream : _cream.withValues(alpha: 0.35)),
            ),
          ),
        ),
      ),
    );
  }
}

class _BigPlay extends StatelessWidget {
  const _BigPlay({required this.ended, required this.onTap});
  final bool ended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: I18n.translate(ended ? 'Replay' : 'Play'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AuthTheme.ctaGradient,
              boxShadow: [BoxShadow(color: AuthTheme.crimson.withValues(alpha: 0.45), blurRadius: 30)],
            ),
            child: Icon(ended ? CupertinoIcons.arrow_counterclockwise : CupertinoIcons.play_fill, size: 30, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(strokeWidth: 3, color: AuthTheme.crimsonGlow),
        ),
        const SizedBox(height: 12),
        Text('Loading demo…', style: AuthTheme.body(12.5, color: AuthTheme.textSecondary)),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry, required this.onClose});
  final VoidCallback onRetry, onClose;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xE60C0A0B),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.exclamationmark_triangle, size: 30, color: AuthTheme.crimsonSoft),
              const SizedBox(height: 12),
              Text("Couldn't load the demo video.", textAlign: TextAlign.center, style: AuthTheme.display(17, color: _cream)),
              const SizedBox(height: 6),
              Text(
                'Check your connection and try again.',
                textAlign: TextAlign.center,
                style: AuthTheme.body(12.5, color: AuthTheme.textSecondary),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  AuthButton(label: 'Try again', icon: CupertinoIcons.refresh, dense: true, onTap: onRetry),
                  AuthButton(label: 'Close', ghost: true, dense: true, onTap: onClose),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
