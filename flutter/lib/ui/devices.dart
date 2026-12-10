import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/cast.dart';
import '../core/chromecast.dart';
import '../core/models.dart';
import 'theme.dart';

/// Your devices, like Spotify Connect: what each one is playing, with controls, and moving
/// the music between them. Commands go through the Satsuma server's hub.
class DevicesList extends StatefulWidget {
  const DevicesList({super.key, required this.app});
  final AppState app;

  @override
  State<DevicesList> createState() => _DevicesListState();
}

class _DevicesListState extends State<DevicesList> {
  List<HubDevice>? _devices;
  List<UpnpRenderer>? _renderers;
  List<ChromecastDevice>? _chromecasts;
  bool _searching = false;

  Future<void> _search() async {
    setState(() => _searching = true);
    final (found, casts) = await (UpnpRenderer.discover(), ChromecastDevice.discover()).wait;
    if (!mounted) return;
    setState(() {
      _renderers = found;
      _chromecasts = casts;
      _searching = false;
    });
  }
  double _now = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _search();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final r = await widget.app.hub?.devices();
    if (!mounted) return;
    setState(() {
      _devices = r?.devices ?? const [];
      _now = r?.now ?? 0;
    });
  }

  Future<void> _send(HubDevice d, String cmd, [Object? value]) async {
    await widget.app.hub?.sendCommand(d.id, cmd, value);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final me = app.deviceId;
    final hasMusic = app.engine?.current != null;
    // Others: online ones, then those seen in the last week, which can still be picked up here.
    final others = [
      for (final d in _devices ?? const <HubDevice>[])
        if (d.id != me && (d.online || _now - d.updated < 7 * 86400) && (d.online || d.song != null)) d,
    ]..sort((a, b) => (b.online ? 1 : 0) - (a.online ? 1 : 0));
    return SizedBox(
      width: 340,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Text('Your devices', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SatsumaColors.foreground)),
        ),
        _row(
          icon: LucideIcons.monitorSpeaker,
          title: 'This device',
          subtitle: app.engine?.cast == null ? app.deviceName : 'Casting to ${app.engine!.cast!.name}',
          active: app.engine?.cast == null && (app.engine?.playing ?? false),
        ),
        if (app.engine?.cast != null)
          Align(alignment: Alignment.centerRight, child: _text('Play on this device', () async {
            await app.engine!.stopCast();
            setState(() {});
          })),
        if (_devices == null)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
        else if (app.hub == null || others.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              app.hub == null ? 'Connect the Satsuma server to see your other devices' : 'Open Satsuma Player on another device to control it from here',
              style: TextStyle(fontSize: 13, color: SatsumaColors.muted),
            ),
          )
        else
          for (final d in others) ...[
            Divider(height: 12, color: SatsumaColors.divider),
            _row(
              icon: LucideIcons.speaker,
              title: d.name,
              subtitle: d.song == null ? (d.online ? 'Not playing' : 'Offline') : '${d.song!.title} - ${d.song!.artist}${d.online ? '' : ' (offline)'}',
              active: d.online && d.playing,
            ),
            Row(children: [
              const SizedBox(width: 36),
              if (d.online) ...[
                _icon(RemixIcons.skip_back_fill, 'Previous', () => _send(d, 'previous')),
                _icon(d.playing ? RemixIcons.pause_fill : RemixIcons.play_fill, d.playing ? 'Pause' : 'Play', () => _send(d, 'toggle')),
                _icon(RemixIcons.skip_forward_fill, 'Next', () => _send(d, 'next')),
              ],
              const Spacer(),
              if (d.song != null)
                _text('Play here', () async {
                  await app.sync?.playHere(d, _now);
                  await _load();
                }),
              if (d.online && hasMusic) _text('Play there', () => _send(d, 'pull', me)),
            ]),
          ],
        Divider(height: 16, color: SatsumaColors.divider),
        Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text('Speakers and TVs', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SatsumaColors.foreground)),
            ),
          ),
          _searching
              ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
              : _icon(LucideIcons.refreshCw, 'Search again', _search),
        ]),
        if (_renderers != null && _renderers!.isEmpty && (_chromecasts ?? const []).isEmpty && !_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text('None found on this network', style: TextStyle(fontSize: 12, color: SatsumaColors.muted)),
          ),
        for (final r in _renderers ?? const <UpnpRenderer>[])
          InkWell(
            onTap: () async {
              await app.engine?.startCast(UpnpOutput(r));
              if (mounted) setState(() {});
            },
            child: _row(
              icon: LucideIcons.cast,
              title: r.name,
              subtitle: app.engine?.cast?.name == r.name ? 'Playing here now' : 'DLNA • ${r.location.host}',
              active: app.engine?.cast?.name == r.name,
            ),
          ),
        for (final c in _chromecasts ?? const <ChromecastDevice>[])
          InkWell(
            onTap: () async {
              await app.engine?.startCast(ChromecastOutput(c));
              if (mounted) setState(() {});
            },
            child: _row(
              icon: LucideIcons.cast,
              title: c.name,
              subtitle: app.engine?.cast?.name == c.name ? 'Playing here now' : 'Chromecast • ${c.host}',
              active: app.engine?.cast?.name == c.name,
            ),
          ),
      ]),
    );
  }

  Widget _row({required IconData icon, required String title, required String subtitle, required bool active}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          Icon(icon, size: 20, color: active ? SatsumaColors.primary : SatsumaColors.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: active ? SatsumaColors.primary : SatsumaColors.foreground)),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: SatsumaColors.muted)),
            ]),
          ),
        ]),
      );

  Widget _icon(IconData icon, String tooltip, VoidCallback onTap) =>
      IconButton(tooltip: tooltip, iconSize: 18, visualDensity: VisualDensity.compact, color: SatsumaColors.foreground, onPressed: onTap, icon: Icon(icon));

  Widget _text(String label, VoidCallback onTap) => TextButton(
        onPressed: onTap,
        child: Text(label, style: TextStyle(fontSize: 13, color: SatsumaColors.primary)),
      );
}
