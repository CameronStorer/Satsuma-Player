import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'nav.dart';
import 'shell.dart' show section;
import 'sidebar.dart' show searchFocus;
import 'theme.dart';
import 'widgets.dart' show isDesktop;

/// Display name of a key in a binding ("Ctrl+Shift+K").
String keyName(LogicalKeyboardKey k) => switch (k) {
      LogicalKeyboardKey.arrowLeft => 'Left',
      LogicalKeyboardKey.arrowRight => 'Right',
      LogicalKeyboardKey.arrowUp => 'Up',
      LogicalKeyboardKey.arrowDown => 'Down',
      LogicalKeyboardKey.space => 'Space',
      _ => k.keyLabel.length == 1 ? k.keyLabel.toUpperCase() : k.keyLabel,
    };

final _modifiers = {
  LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlRight, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight,
};

/// The binding a key press makes ("Ctrl+Shift+K"), or null for a lone modifier.
String? bindingOf(KeyEvent e) {
  if (_modifiers.contains(e.logicalKey)) return null;
  final h = HardwareKeyboard.instance;
  return [if (h.isControlPressed) 'Ctrl', if (h.isAltPressed) 'Alt', if (h.isShiftPressed) 'Shift', if (h.isMetaPressed) 'Meta', keyName(e.logicalKey)].join('+');
}

Map<String, LogicalKeyboardKey>? _byName;

/// The activator for a binding, or null when it is empty or unknown.
SingleActivator? activatorOf(String keys) {
  if (keys.isEmpty) return null;
  final parts = keys.split('+');
  // "Ctrl+=" and "Ctrl+-" end in the key itself; "Ctrl++" is not a binding we make.
  final key = (_byName ??= {for (final k in LogicalKeyboardKey.knownLogicalKeys) keyName(k): k})[parts.last];
  if (key == null) return null;
  final mods = parts.sublist(0, parts.length - 1);
  return SingleActivator(key, control: mods.contains('Ctrl'), alt: mods.contains('Alt'), shift: mods.contains('Shift'), meta: mods.contains('Meta'));
}

/// Saved bindings that differ from the defaults: label -> keys ('' = none).
Map<String, String> savedBindings(AppState app) {
  final raw = app.get<String>('hotkeyBindings');
  if (raw.isEmpty) return {};
  try {
    return (jsonDecode(raw) as Map).cast<String, String>();
  } catch (_) {
    return {};
  }
}

/// The app hotkeys, as in 1.2's Settings > Hotkeys: (label, keys, activator, action), with the
/// user's bindings applied. An unbound action has keys '' and a null activator.
List<(String, String, SingleActivator?, VoidCallback)> appHotkeys(AppState app, AppNav nav, void Function(String panel) togglePanel, {VoidCallback? palette}) {
  final saved = savedBindings(app);
  return [
    for (final (label, keys, action) in defaultHotkeys(app, nav, togglePanel, palette: palette))
      (label, saved[label] ?? keys, activatorOf(saved[label] ?? keys), action),
  ];
}

/// Labels of the hotkeys that also work while the app is in the background (1.2's "global"
/// checkbox; desktop only).
Set<String> globalHotkeyLabels(AppState app) => app.get<String>('globalHotkeys').split(',').where((l) => l.isNotEmpty).toSet();

String _globalSig = '';

/// Hotkeys the system took; the in-app handler leaves them alone so they don't act twice.
final registeredGlobalHotkeys = <String>{};
Map<String, VoidCallback> _globalActions = {};

/// Registers the global hotkeys with the system, again only when they changed.
void syncGlobalHotkeys(AppState app, List<(String, String, SingleActivator?, VoidCallback)> hotkeys) {
  if (!isDesktop) return;
  final labels = globalHotkeyLabels(app);
  final chosen = [for (final h in hotkeys) if (labels.contains(h.$1) && h.$3 != null) h];
  _globalActions = {for (final h in chosen) h.$1: h.$4};
  final sig = chosen.map((h) => '${h.$1}=${h.$2}').join(';');
  if (sig == _globalSig) return;
  _globalSig = sig;
  () async {
    try {
      await hotKeyManager.unregisterAll();
      registeredGlobalHotkeys.clear();
      for (final (label, _, a, _) in chosen) {
        await hotKeyManager.register(
          HotKey(key: a!.trigger, modifiers: [
            if (a.control) HotKeyModifier.control,
            if (a.alt) HotKeyModifier.alt,
            if (a.shift) HotKeyModifier.shift,
            if (a.meta) HotKeyModifier.meta,
          ]),
          keyDownHandler: (_) => _globalActions[label]?.call(),
        );
        registeredGlobalHotkeys.add(label);
      }
    } catch (e) {
      debugPrint('Global hotkeys: $e'); // taken by another app, or no desktop support
    }
  }();
}

/// The actions and their default keys.
List<(String, String, VoidCallback)> defaultHotkeys(AppState app, AppNav nav, void Function(String panel) togglePanel, {VoidCallback? palette}) {
  final e = app.engine!;
  void rate(int r) {
    final s = e.current;
    if (s == null) return;
    final old = s.rating;
    s.rating = r;
    app.setRating(s.id, r, old);
    e.touch();
  }

  void favorite(bool? on, {bool previous = false}) {
    final s = previous ? (e.index > 0 && e.index <= e.queue.length ? e.queue[e.index - 1] : null) : e.current;
    if (s == null) return;
    s.starred = on ?? !s.starred;
    app.setStarred(s.id, s.starred);
    e.touch();
  }

  // 1.2 Next/Previous album: the first song of the next album in the queue, or the start of this
  // album (or the one before it when already at its start).
  void album(int dir) {
    final q = e.queue;
    var i = e.index;
    if (i >= q.length) return;
    final here = q[i].albumId;
    if (dir > 0) {
      while (i < q.length && q[i].albumId == here) {
        i++;
      }
      if (i < q.length) e.jump(i);
      return;
    }
    while (i > 0 && q[i - 1].albumId == here) {
      i--;
    }
    if (i == e.index && i > 0) {
      final before = q[i - 1].albumId;
      i--;
      while (i > 0 && q[i - 1].albumId == before) {
        i--;
      }
    }
    e.jump(i);
  }

  return [
    ('Command palette', 'Ctrl+K', palette ?? () {}),
    ('In-page search', 'Ctrl+F', searchFocus.requestFocus),
    ('Browser back', 'Alt+Left', nav.back),
    ('Browser forward', 'Alt+Right', nav.forward),
    ('Navigate to home', 'Ctrl+H', () => nav.root(section(app, 'home'))),
    ('Play / pause', 'Space', e.toggle),
    ('Stop', 'Ctrl+.', e.stop),
    ('Next track', 'Ctrl+Right', e.next),
    ('Previous track', 'Ctrl+Left', e.previous),
    ('Next album', '', () => album(1)),
    ('Previous album', '', () => album(-1)),
    ('Play', '', e.play),
    ('Pause', '', e.pause),
    ('Skip forward', 'Shift+Right', () => e.seek(e.position + Duration(seconds: app.get<int>('skipForwardSeconds')))),
    ('Skip backward', 'Shift+Left', () => e.seek(e.position - Duration(seconds: app.get<int>('skipBackSeconds')))),
    ('Volume up', 'Ctrl+Up', () => e.setVolume((e.volume + 5).clamp(0, 100))),
    ('Volume down', 'Ctrl+Down', () => e.setVolume((e.volume - 5).clamp(0, 100))),
    if (isDesktop) ...[
      ('Zoom in', 'Ctrl+=', () => app.set('zoom', (app.get<int>('zoom') + 5).clamp(50, 300))),
      ('Zoom out', 'Ctrl+-', () => app.set('zoom', (app.get<int>('zoom') - 5).clamp(50, 300))),
    ],
    ('Volume mute', 'Ctrl+M', e.toggleMute),
    ('Toggle shuffle', 'Ctrl+S', e.shuffleUpcoming),
    ('Toggle repeat', 'Ctrl+R', e.cycleRepeat),
    ('Toggle full screen player', 'Ctrl+Shift+P', () => togglePanel('fullscreen')),
    ('Toggle queue', 'Ctrl+Shift+Q', () => togglePanel('queue')),
    ('Favorite Current Track', '', () => favorite(true)),
    ('Unfavorite Current Track', '', () => favorite(false)),
    ('Toggle Current Track favorite', 'Ctrl+Shift+F', () => favorite(null)),
    ('Favorite Previous Track', '', () => favorite(true, previous: true)),
    ('Unfavorite Previous Track', '', () => favorite(false, previous: true)),
    ('Toggle Previous Track favorite', '', () => favorite(null, previous: true)),
    ('Rating clear', 'Ctrl+0', () => rate(0)),
    ('Rating 1 star', 'Ctrl+1', () => rate(1)),
    ('Rating 2 stars', 'Ctrl+2', () => rate(2)),
    ('Rating 3 stars', 'Ctrl+3', () => rate(3)),
    ('Rating 4 stars', 'Ctrl+4', () => rate(4)),
    ('Rating 5 stars', 'Ctrl+5', () => rate(5)),
  ];
}

/// 1.2's hotkey box in Settings > Hotkeys: click, then press the new keys. Escape cancels,
/// Backspace clears the binding.
class HotkeyField extends StatefulWidget {
  const HotkeyField({super.key, required this.app, required this.label, required this.keys, required this.defaultKeys});
  final AppState app;
  final String label, keys, defaultKeys;

  @override
  State<HotkeyField> createState() => _HotkeyFieldState();
}

class _HotkeyFieldState extends State<HotkeyField> {
  final _focus = FocusNode();
  bool _recording = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _save(String keys) {
    final saved = savedBindings(widget.app);
    if (keys == widget.defaultKeys) {
      saved.remove(widget.label);
    } else {
      saved[widget.label] = keys;
    }
    widget.app.set('hotkeyBindings', saved.isEmpty ? '' : jsonEncode(saved));
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.handled;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _focus.unfocus();
    } else if (e.logicalKey == LogicalKeyboardKey.backspace || e.logicalKey == LogicalKeyboardKey.delete) {
      _save('');
      _focus.unfocus();
    } else {
      final keys = bindingOf(e);
      if (keys == null) return KeyEventResult.handled;
      _save(keys);
      _focus.unfocus();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final changed = widget.keys != widget.defaultKeys;
    final global = globalHotkeyLabels(widget.app);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (isDesktop)
        Tooltip(
          message: 'Global: works while the app is in the background',
          child: Checkbox(
            value: global.contains(widget.label),
            onChanged: (on) => widget.app.set('globalHotkeys', ({...global}..removeWhere((l) => l == widget.label)..addAll([if (on == true) widget.label])).join(',')),
          ),
        ),
      const SizedBox(width: 8),
      Focus(
        focusNode: _focus,
        onKeyEvent: _key,
        onFocusChange: (f) => setState(() => _recording = f),
        child: GestureDetector(
          onTap: _focus.requestFocus,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              width: 250,
              height: 36,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: SatsumaColors.surface,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: _recording ? SatsumaColors.primary : Colors.transparent),
              ),
              child: Text(
                _recording ? 'Press keys (Esc cancels, Backspace clears)' : widget.keys,
                style: TextStyle(fontSize: 13, color: _recording ? SatsumaColors.muted : SatsumaColors.foreground),
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        width: 36,
        child: changed
            ? IconButton(
                tooltip: 'Reset to ${widget.defaultKeys.isEmpty ? 'none' : widget.defaultKeys}',
                iconSize: 16,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                onPressed: () => _save(widget.defaultKeys),
                icon: const Icon(Icons.restart_alt),
              )
            : null,
      ),
    ]);
  }
}
