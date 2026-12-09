import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'nav.dart';
import 'shell.dart' show section;
import 'sidebar.dart' show searchFocus;
import 'widgets.dart' show isDesktop;

/// The app hotkeys, as in 1.2's Settings > Hotkeys: (label, keys shown, activator, action).
List<(String, String, SingleActivator, VoidCallback)> appHotkeys(AppState app, AppNav nav, void Function(String panel) togglePanel, {VoidCallback? palette}) {
  final e = app.engine!;
  void rate(int r) {
    final s = e.current;
    if (s == null) return;
    final old = s.rating;
    s.rating = r;
    app.setRating(s.id, r, old);
    e.touch();
  }

  void favorite(bool? on) {
    final s = e.current;
    if (s == null) return;
    s.starred = on ?? !s.starred;
    app.setStarred(s.id, s.starred);
    e.touch();
  }

  return [
    ('Command palette', 'Ctrl+K', const SingleActivator(LogicalKeyboardKey.keyK, control: true), palette ?? () {}),
    ('In-page search', 'Ctrl+F', const SingleActivator(LogicalKeyboardKey.keyF, control: true), searchFocus.requestFocus),
    ('Browser back', 'Alt+Left', const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true), nav.back),
    ('Browser forward', 'Alt+Right', const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true), nav.forward),
    ('Navigate to home', 'Ctrl+H', const SingleActivator(LogicalKeyboardKey.keyH, control: true), () => nav.root(section(app, 'home'))),
    ('Play / pause', 'Space', const SingleActivator(LogicalKeyboardKey.space), e.toggle),
    ('Stop', 'Ctrl+.', const SingleActivator(LogicalKeyboardKey.period, control: true), e.stop),
    ('Next track', 'Ctrl+Right', const SingleActivator(LogicalKeyboardKey.arrowRight, control: true), e.next),
    ('Previous track', 'Ctrl+Left', const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true), e.previous),
    ('Skip forward', 'Shift+Right', const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true), () => e.seek(e.position + Duration(seconds: app.get<int>('skipForwardSeconds')))),
    ('Skip backward', 'Shift+Left', const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true), () => e.seek(e.position - Duration(seconds: app.get<int>('skipBackSeconds')))),
    ('Volume up', 'Ctrl+Up', const SingleActivator(LogicalKeyboardKey.arrowUp, control: true), () => e.setVolume((e.volume + 5).clamp(0, 100))),
    ('Volume down', 'Ctrl+Down', const SingleActivator(LogicalKeyboardKey.arrowDown, control: true), () => e.setVolume((e.volume - 5).clamp(0, 100))),
    if (isDesktop) ...[
      ('Zoom in', 'Ctrl+=', const SingleActivator(LogicalKeyboardKey.equal, control: true), () => app.set('zoom', (app.get<int>('zoom') + 5).clamp(50, 300))),
      ('Zoom out', 'Ctrl+-', const SingleActivator(LogicalKeyboardKey.minus, control: true), () => app.set('zoom', (app.get<int>('zoom') - 5).clamp(50, 300))),
    ],
    ('Volume mute', 'Ctrl+M', const SingleActivator(LogicalKeyboardKey.keyM, control: true), e.toggleMute),
    ('Toggle shuffle', 'Ctrl+S', const SingleActivator(LogicalKeyboardKey.keyS, control: true), e.shuffleUpcoming),
    ('Toggle repeat', 'Ctrl+R', const SingleActivator(LogicalKeyboardKey.keyR, control: true), e.cycleRepeat),
    ('Toggle full screen player', 'Ctrl+Shift+P', const SingleActivator(LogicalKeyboardKey.keyP, control: true, shift: true), () => togglePanel('fullscreen')),
    ('Toggle queue', 'Ctrl+Shift+Q', const SingleActivator(LogicalKeyboardKey.keyQ, control: true, shift: true), () => togglePanel('queue')),
    ('Toggle Current Track favorite', 'Ctrl+Shift+F', const SingleActivator(LogicalKeyboardKey.keyF, control: true, shift: true), () => favorite(null)),
    ('Rating clear', 'Ctrl+0', const SingleActivator(LogicalKeyboardKey.digit0, control: true), () => rate(0)),
    ('Rating 1 star', 'Ctrl+1', const SingleActivator(LogicalKeyboardKey.digit1, control: true), () => rate(1)),
    ('Rating 2 stars', 'Ctrl+2', const SingleActivator(LogicalKeyboardKey.digit2, control: true), () => rate(2)),
    ('Rating 3 stars', 'Ctrl+3', const SingleActivator(LogicalKeyboardKey.digit3, control: true), () => rate(3)),
    ('Rating 4 stars', 'Ctrl+4', const SingleActivator(LogicalKeyboardKey.digit4, control: true), () => rate(4)),
    ('Rating 5 stars', 'Ctrl+5', const SingleActivator(LogicalKeyboardKey.digit5, control: true), () => rate(5)),
  ];
}
