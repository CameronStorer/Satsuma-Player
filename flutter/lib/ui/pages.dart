import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';

// Filler UI: plain lists over the core. The real design comes later.

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.app});
  final AppState app;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _server = TextEditingController(text: 'https://');
  final _user = TextEditingController();
  final _pass = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await widget.app.login(_server.text, _user.text, _pass.text);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
              Center(child: Image.asset('assets/icon.png', width: 96, height: 96)),
              const SizedBox(height: 8),
              Text('Satsuma Player', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 16),
              TextField(controller: _server, decoration: const InputDecoration(labelText: 'Navidrome address')),
              TextField(controller: _user, decoration: const InputDecoration(labelText: 'Username')),
              TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password'), onSubmitted: (_) => _go()),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(onPressed: _busy ? null : _go, child: Text(_busy ? 'Signing in...' : 'Sign in')),
            ]),
          ),
        ),
      );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.app});
  final AppState app;

  Future<void> _editHub(BuildContext context) async {
    final url = TextEditingController(text: app.hubUrl);
    final token = TextEditingController(text: app.hubToken);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Satsuma server'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Address', hintText: 'Empty: <music server>/finsuma')),
          TextField(controller: token, decoration: const InputDecoration(labelText: 'Token (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) await app.setHub(url.text, token.text);
  }

  Widget _quality(String title, int value, void Function(int) set) => ListTile(
        title: Text(title),
        trailing: DropdownButton<int>(
          value: value,
          onChanged: (v) => set(v!),
          items: const [
            DropdownMenuItem(value: 0, child: Text('Original')),
            DropdownMenuItem(value: 320, child: Text('320 kbps')),
            DropdownMenuItem(value: 192, child: Text('192 kbps')),
            DropdownMenuItem(value: 128, child: Text('128 kbps')),
            DropdownMenuItem(value: 96, child: Text('96 kbps')),
          ],
        ),
      );

  Widget _choice<T>(String title, T value, void Function(T) set, Map<T, String> options) => ListTile(
        title: Text(title),
        trailing: DropdownButton<T>(
          value: value,
          onChanged: (v) => set(v as T),
          items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(children: [
          SwitchListTile(
            title: const Text('Auto DJ'),
            subtitle: const Text('Keeps the music going with similar songs'),
            value: app.autoDj,
            onChanged: (v) => app.set('autoDj', v),
          ),
          if (app.autoDj) ...[
            _choice<String>('Auto DJ adds', app.get('autoDjMode'), (v) => app.set('autoDjMode', v),
                {'songs': 'Songs', 'albums': 'Whole albums'}),
            _choice<String>('Auto DJ picks from', app.get('autoDjSource'), (v) => app.set('autoDjSource', v),
                {'similar': 'Similar music', 'library_random': 'Your whole library'}),
            SwitchListTile(
              title: const Text('Only similar songs'),
              subtitle: const Text('Stop instead of falling back to genre or random picks'),
              value: app.get<bool>('onlySimilar'),
              onChanged: (v) => app.set('onlySimilar', v),
            ),
            SwitchListTile(
              title: const Text('Allow repeats'),
              subtitle: const Text('Auto DJ may add songs already in the queue'),
              value: app.get<bool>('allowRepeats'),
              onChanged: (v) => app.set('allowRepeats', v),
            ),
          ],
          SwitchListTile(
            title: const Text('Smooth transitions'),
            subtitle: const Text('Blends Auto DJ songs when crossfade is off'),
            value: app.smoothTransitions,
            onChanged: (v) => app.set('smoothTransitions', v),
          ),
          ListTile(
            title: const Text('Crossfade'),
            subtitle: Slider(
              value: app.crossfade.toDouble(),
              max: 12,
              divisions: 12,
              label: app.crossfade == 0 ? 'Off (gapless)' : '${app.crossfade} s',
              onChanged: (v) => app.set('crossfade', v.round()),
            ),
            trailing: Text(app.crossfade == 0 ? 'Off' : '${app.crossfade} s'),
          ),
          ListTile(
            title: const Text('ReplayGain'),
            subtitle: const Text('Evens out loudness between songs'),
            trailing: DropdownButton<String>(
              value: app.replayGain,
              onChanged: (v) => app.set('replayGain', v!),
              items: const [
                DropdownMenuItem(value: 'off', child: Text('Off')),
                DropdownMenuItem(value: 'track', child: Text('Track')),
                DropdownMenuItem(value: 'album', child: Text('Album')),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('Scrobbling'),
            subtitle: const Text('Report plays to your music server (Last.fm, ListenBrainz)'),
            value: app.get<bool>('scrobble'),
            onChanged: (v) => app.set('scrobble', v),
          ),
          _quality('Quality on Wi-Fi', app.wifiBitRate, (v) => app.setBitRate(wifi: v)),
          _quality('Quality on mobile data', app.mobileBitRate, (v) => app.setBitRate(mobile: v)),
          if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
            SwitchListTile(
              title: const Text('Close to tray'),
              subtitle: const Text('Closing the window keeps the music playing; quit from the tray icon'),
              value: app.get<bool>('closeToTray'),
              onChanged: (v) => app.set('closeToTray', v),
            ),
          SwitchListTile(
            title: const Text('Your devices'),
            subtitle: const Text('Music follows you: the last device you play on has it'),
            value: app.liveSync,
            onChanged: (v) => app.setLiveSync(v),
          ),
          ListTile(
            title: const Text('Satsuma server'),
            subtitle: Text(app.hubUrl.isEmpty ? 'Same address as the music server' : app.hubUrl),
            onTap: () => _editHub(context),
          ),
          ListTile(
            title: const Text('Signed in'),
            subtitle: Text('${app.subsonic?.user} at ${app.subsonic?.server}\nThis device: ${app.deviceName}'),
            isThreeLine: true,
          ),
          ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: app.logout),
        ]),
      );
}
