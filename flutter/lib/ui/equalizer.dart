import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/player.dart';

/// Equalizer presets in dB for the 10 bands (31 Hz to 16 kHz).
const eqPresets = <String, List<double>>{
  'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Bass boost': [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
  'Bass reducer': [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0],
  'Treble boost': [0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
  'Vocal': [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1],
  'Rock': [5, 4, 2, -1, -2, -1, 2, 3, 4, 4],
  'Pop': [-1, 0, 2, 4, 4, 2, 0, -1, -1, -1],
  'Jazz': [3, 2, 1, 2, -1, -1, 0, 1, 2, 3],
  'Classical': [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
  'Electronic': [5, 4, 1, 0, -2, 1, 0, 1, 4, 5],
  'Loudness': [5, 3, 0, 0, -1, 0, -1, 0, 3, 4],
};

/// The equalizer from the 1.2 Android app (Settings > Sound), on both apps: on/off, presets,
/// 10 bands and a preamp. Changes apply while you drag.
class EqualizerPanel extends StatelessWidget {
  const EqualizerPanel({super.key, required this.app});
  final AppState app;

  String _label(int hz) => hz >= 1000 ? '${hz ~/ 1000}k' : '$hz';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final on = app.get<bool>('eqOn');
          final gains = app.eqGains;
          final preset = eqPresets.entries.where((e) => e.value.join(',') == gains.join(',')).firstOrNull?.key;
          void setGains(List<double> g) => app.set('eqGains', g.map((v) => v.toStringAsFixed(1)).join(','), share: false);
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(title: const Text('Equalizer'), value: on, onChanged: (v) => app.set('eqOn', v, share: false)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                const Text('Preset'),
                const Spacer(),
                DropdownButton<String>(
                  value: preset,
                  hint: const Text('Custom'),
                  onChanged: on ? (p) => setGains(eqPresets[p]!) : null,
                  items: [for (final p in eqPresets.keys) DropdownMenuItem(value: p, child: Text(p))],
                ),
              ]),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: Row(children: [
                for (final (i, hz) in PlayerEngine.eqBands.indexed)
                  Expanded(
                    child: Column(children: [
                      Text('${gains[i] > 0 ? '+' : ''}${gains[i].round()}', style: const TextStyle(fontSize: 11)),
                      Expanded(
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Slider(
                            min: -12,
                            max: 12,
                            divisions: 24,
                            value: gains[i].clamp(-12, 12),
                            onChanged: on ? (v) => setGains([...gains]..[i] = v) : null,
                          ),
                        ),
                      ),
                      Text(_label(hz), style: const TextStyle(fontSize: 11)),
                    ]),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                const Text('Preamp'),
                Expanded(
                  child: Slider(
                    min: -12,
                    max: 12,
                    divisions: 24,
                    value: app.get<int>('eqPreamp').toDouble().clamp(-12, 12),
                    label: '${app.get<int>('eqPreamp')} dB',
                    onChanged: on ? (v) => app.set('eqPreamp', v.round(), share: false) : null,
                  ),
                ),
                SizedBox(width: 48, child: Text('${app.get<int>('eqPreamp')} dB', textAlign: TextAlign.right)),
              ]),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton(onPressed: on ? () => setGains(eqPresets['Flat']!) : null, child: const Text('Reset')),
              ),
            ),
          ]);
        },
      );
}

/// The equalizer as a dialog (desktop settings) or a page (phone settings).
Future<void> showEqualizer(BuildContext context, AppState app, {bool page = false}) => page
    ? Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Equalizer')), body: SingleChildScrollView(child: EqualizerPanel(app: app)))))
    : showDialog(
        context: context,
        builder: (c) => AlertDialog(
          contentPadding: const EdgeInsets.only(top: 12),
          content: SizedBox(width: 520, child: EqualizerPanel(app: app)),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done'))],
        ),
      );
