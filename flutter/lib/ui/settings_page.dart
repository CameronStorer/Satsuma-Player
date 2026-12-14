import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hub.dart';
import '../core/player_filters.dart';
import '../core/song_notifications.dart';
import 'artist_page.dart' show artistItemLabels, releaseTypeLabels;
import 'equalizer.dart';
import 'home.dart' show homeItemLabels;
import 'item_config.dart';
import 'hotkeys.dart';
import 'library_pages.dart' show Segmented;
import 'nav.dart';
import 'sidebar.dart' show sidebarExtraItems;
import 'theme.dart';
import 'track_table.dart' show PageSearch, ToolTextButton;
import 'widgets.dart' show phoneUi, Clickable;
import '../core/version.dart';

/// The 1.2 Settings page: title, search and Reset to default; General / Playback / Hotkeys /
/// Advanced tabs; sections of rows with a title, a description and a control on the right.
/// Only settings this app really applies are listed.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.app});
  final AppState app;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

typedef _Row = ({String title, String description, Widget control});

/// A settings section and who it is for: 'all' (both apps), 'desktop' or 'mobile'. Each app lists
/// the shared sections first, then its own; desktop-only layout settings never reach the phone.
typedef _Section = (String title, String scope, List<_Row> rows);

final _desktop = !phoneUi;

class _SettingsPageState extends State<SettingsPage> {
  int _tab = 0;
  String _query = '';

  AppState get app => widget.app;

  Widget _switch(String key, {bool? value, void Function(bool)? onChanged}) => !_desktop
      ? Switch(value: value ?? app.get<bool>(key), onChanged: onChanged ?? (v) => app.set(key, v))
      : Transform.scale(
        scale: 0.7,
        child: Switch(
          value: value ?? app.get<bool>(key),
          inactiveThumbColor: SatsumaColors.foreground,
          inactiveTrackColor: SatsumaColors.track,
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          onChanged: onChanged ?? (v) => app.set(key, v),
        ),
      );

  List<PlayerFilter> get _filters => PlayerFilter.decode(app.get('playerFilters'));
  void _setFilters(List<PlayerFilter> f) => app.set('playerFilters', PlayerFilter.encode(f));

  /// One Player Filter: field, operator, value, on/off and delete.
  Widget _filterRow(int i, PlayerFilter f) {
    void change(void Function(PlayerFilter) edit) {
      final all = _filters;
      edit(all[i]);
      _setFilters(all);
    }

    final ops = PlayerFilter.opsFor(f.field);
    return SizedBox(
      width: _desktop ? 600 : 260,
      child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: 150, child: _select<String>(f.field, PlayerFilter.fields, (v) => change((x) {
              x.field = v;
              if (!PlayerFilter.opsFor(v).containsKey(x.operator)) x.operator = PlayerFilter.opsFor(v).keys.first;
              if (v == 'favorite') x.value = 'true';
            }))),
        SizedBox(width: 150, child: _select<String>(ops.containsKey(f.operator) ? f.operator : ops.keys.first, ops, (v) => change((x) => x.operator = v))),
        SizedBox(
          width: 150,
          height: 36,
          child: f.field == 'favorite'
              ? _select<String>(f.value == 'false' ? 'false' : 'true', const {'true': 'Yes', 'false': 'No'}, (v) => change((x) => x.value = v))
              : TextFormField(
                  key: ValueKey('filter-$i-${f.field}'),
                  initialValue: f.value,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: f.operator == 'inTheRange' ? 'from - to' : 'Value',
                    isDense: true,
                    filled: true,
                    fillColor: SatsumaColors.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(3), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  onChanged: (v) => change((x) => x.value = v),
                ),
        ),
        _switch('', value: f.enabled, onChanged: (v) => change((x) => x.enabled = v)),
        IconButton(tooltip: 'Remove', icon: Icon(LucideIcons.x, size: 16, color: SatsumaColors.muted), onPressed: () => _setFilters(_filters..removeAt(i))),
      ]),
    );
  }

  Widget _select<T>(T value, Map<T, String> options, void Function(T) onChanged) => Container(
        width: 250,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(3)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            icon: const Icon(LucideIcons.chevronsUpDown, size: 16),
            style: TextStyle(fontSize: 13, color: SatsumaColors.foreground),
            dropdownColor: SatsumaColors.raised,
            onChanged: (v) => onChanged(v as T),
            items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          ),
        ),
      );

  Widget _number(String key, {required int min, required int max, String? unit}) => SizedBox(
        width: 250,
        child: Row(children: [
          Expanded(
            child: Slider(
              value: app.get<int>(key).toDouble().clamp(min.toDouble(), max.toDouble()),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: max - min,
              label: '${app.get<int>(key)}${unit ?? ''}',
              onChanged: (v) => app.set(key, v.round()),
            ),
          ),
          SizedBox(width: 44, child: Text('${app.get<int>(key)}${unit ?? ''}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
        ]),
      );

  Widget _text(String key, {String? hint}) => SizedBox(
        width: 250,
        height: 36,
        child: TextFormField(
          key: ValueKey('$key-${app.get<String>(key)}'),
          initialValue: app.get<String>(key),
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            filled: true,
            fillColor: SatsumaColors.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(3), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          onFieldSubmitted: (v) => app.set(key, v.trim()),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          onChanged: (v) => _textEdits[key] = v,
        ),
      );
  final _textEdits = <String, String>{};

  @override
  void dispose() {
    for (final MapEntry(:key, :value) in _textEdits.entries) {
      if (value.trim() != app.get<String>(key)) app.set(key, value.trim());
    }
    super.dispose();
  }

  Widget _quality(int value, void Function(int) set) =>
      _select<int>(value, const {0: 'Original', 320: '320 kbps', 192: '192 kbps', 128: '128 kbps', 96: '96 kbps'}, set);

  Future<void> _editSidebar() => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Sidebar configuration'),
          content: ListenableBuilder(
            listenable: app,
            builder: (context, _) {
              final on = app.get<String>('sidebarExtra').split(',').where((e) => e.isNotEmpty).toSet();
              return Column(mainAxisSize: MainAxisSize.min, children: [
                for (final (id, label, icon, _) in sidebarExtraItems)
                  CheckboxListTile(
                    value: on.contains(id),
                    secondary: Icon(icon, size: 16),
                    title: Text(label, style: const TextStyle(fontSize: 14)),
                    onChanged: (v) => app.set('sidebarExtra', (v == true ? ({...on, id}) : (on..remove(id))).join(',')),
                  ),
              ]);
            },
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done'))],
        ),
      );

  Future<void> _editHub() async {
    final url = TextEditingController(text: app.hubUrl);
    final token = TextEditingController(text: app.hubToken);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Satsuma server'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Address', hintText: 'Empty: found automatically')),
          TextField(controller: token, obscureText: true, decoration: const InputDecoration(labelText: 'Token (optional: your music server sign-in is used)')),
          const SizedBox(height: 12),
          Text('Downloads, play history, mixes and your devices go through the Satsuma server next to your music server. '
              'Left empty, the app tries <music server>/finsuma, then port 3200 on the same machine.', style: mutedText(context, size: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) await app.setHub(url.text, token.text);
  }

  String _hubStatus() {
    final h = app.hub;
    if (h == null) return 'Not signed in';
    return switch (h.status.value) {
      HubStatus.checking => 'Looking for it...',
      HubStatus.connected => 'Connected at ${h.base}',
      HubStatus.signInRefused => "Found at ${h.base}, but it didn't accept your sign-in: set its token",
      HubStatus.unreachable => "Can't reach it (tried ${h.candidates.join(', ')}). Downloads, mixes and device sync need it.",
    };
  }

  String _offlineSize() {
    final o = app.offline;
    if (o == null) return 'Nothing saved';
    final mb = o.bytes / (1024 * 1024);
    return '${o.songs.length} ${o.songs.length == 1 ? 'song' : 'songs'}, ${mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '${mb.toStringAsFixed(0)} MB'}'
        '${o.pending.isEmpty ? '' : ' (${o.pending.length} waiting)'}';
  }

  Future<void> _deleteOffline() async {
    final o = app.offline;
    if (o == null || o.songs.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete saved songs?'),
        content: Text('This removes the ${o.songs.length} songs saved on this device. They stay on your music server.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      if (app.get<bool>('syncStarredOffline')) await app.set('syncStarredOffline', false);
      await o.remove(o.songs.keys);
      setState(() {});
    }
  }

  Future<void> _checkUpdate() async {
    final v = await app.newerRelease();
    app.onMessage?.call(v == null ? 'Satsuma Player $appVersion is the latest release' : 'Satsuma Player $v is out: get it from the GitHub releases page');
  }

  static const _accents = [0xFFFF8C00, 0xFFE03131, 0xFFD6336C, 0xFFAE3EC9, 0xFF7048E8, 0xFF4263EB, 0xFF1C7ED6, 0xFF1098AD, 0xFF0CA678, 0xFF37B24D, 0xFF74B816, 0xFFF59F00];

  Widget _accentPicker([String key = 'accentColor']) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final c in _accents)
          Clickable(
            onTap: () => app.set(key, c),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Color(c),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: app.get<int>(key) == c ? SatsumaColors.foreground : Colors.transparent, width: 2),
              ),
            ),
          ),
      ]);

  Map<String, String> _themeNames({bool? dark}) => {
        for (final MapEntry(:key, :value) in appThemes.entries)
          if (dark == null || value.dark == dark) key: value.name,
      };

  List<_Section> _general() => [
        (
          'Theme',
          'desktop',
          [
            (title: 'Use system theme', description: 'Follow the system-defined light or dark preference', control: _switch('followSystemTheme')),
            if (app.get<bool>('followSystemTheme')) ...[
              (title: 'Dark theme', description: 'The theme to use while the system is dark', control: _select<String>(app.get('appTheme'), _themeNames(dark: true), (v) => app.set('appTheme', v))),
              (title: 'Light theme', description: 'The theme to use while the system is light', control: _select<String>(app.get('appThemeLight'), _themeNames(dark: false), (v) => app.set('appThemeLight', v))),
            ] else
              (title: 'Theme', description: 'Sets the theme to use for the application', control: _select<String>(app.get('appTheme'), _themeNames(), (v) => app.set('appTheme', v))),
            (
              title: 'Use theme accent color',
              description: 'Use the primary color defined in the selected theme instead of the custom accent color',
              control: _switch('useThemeAccent'),
            ),
            if (!app.get<bool>('useThemeAccent')) (title: 'Accent color', description: 'Sets the accent color for the application', control: _accentPicker()),
          ],
        ),
        (
          'Application',
          'desktop',
          [
            (title: 'Zoom percentage', description: 'Sets the zoom percentage for the application (Ctrl+= and Ctrl+-)', control: _number('zoom', min: 50, max: 300, unit: '%')),
            (
              title: 'Font type',
              description: 'Built-in font selects one of the fonts provided by Satsuma Player. System font allows you to select any font provided by your operating system. Custom allows you to provide your own font',
              control: _select<String>(app.get('fontType'), const {'builtin': 'Built-in font', 'system': 'System font', 'custom': 'Custom font'}, (v) => app.set('fontType', v)),
            ),
            if (app.get<String>('fontType') == 'builtin')
              (title: 'Font', description: 'Sets the font to use for the application', control: _select<String>(app.get('font'), const {'Inter': 'Inter', 'Poppins': 'Poppins'}, (v) => app.set('font', v)))
            else if (app.get<String>('fontType') == 'system')
              (title: 'Font', description: 'The name of a font installed on this computer, such as "Noto Sans"', control: _text('systemFont', hint: 'Font family'))
            else
              (
                title: 'Font',
                description: app.get<String>('customFont').isEmpty ? 'Choose a .ttf or .otf font file' : app.get<String>('customFont'),
                control: TextButton(
                  onPressed: () async {
                    final r = await FilePicker.pickFiles(dialogTitle: 'Choose a font', type: FileType.custom, allowedExtensions: const ['ttf', 'otf']);
                    final path = r.firstOrNull?.path;
                    if (path != null) app.set('customFont', path);
                  },
                  child: const Text('Choose file'),
                ),
              ),
            (
              title: 'Home page configuration',
              description: 'Configure what items are shown, and in what order, on the home page',
              control: ToolTextButton(label: 'Edit', onTap: () => editItemOrder(context, app, 'homeItems', 'Home page configuration', homeItemLabels)),
            ),
            (
              title: 'Album artist page configuration',
              description: 'Configure what items are shown, and in what order, on the album artist page',
              control: ToolTextButton(label: 'Edit', onTap: () => editItemOrder(context, app, 'artistItems', 'Album artist page configuration', artistItemLabels)),
            ),
            (
              title: 'Artist release type configuration',
              description: 'Configure what release types are shown, and in what order, on the album artist page',
              control: ToolTextButton(label: 'Edit', onTap: () => editItemOrder(context, app, 'artistReleaseTypes', 'Artist release type configuration', releaseTypeLabels)),
            ),
            (title: 'Confirm queue changes', description: 'Ask for confirmation before discarding the current queue', control: _switch('confirmQueue')),
            (
              title: 'Side play queue style',
              description: 'Sets the style of the side play queue',
              control: _select<String>(app.get('sideQueueType'), const {'sideQueue': 'Attached', 'sideDrawerQueue': 'Floating'}, (v) => app.set('sideQueueType', v)),
            ),
            if (app.get<String>('sideQueueType') == 'sideQueue')
              (
                title: 'Side play queue layout',
                description: 'Sets the layout of the attached side play queue',
                control: _select<String>(app.get('sideQueueLayout'), const {'horizontal': 'Horizontal', 'vertical': 'Vertical'}, (v) => app.set('sideQueueLayout', v)),
              ),
            (title: 'Album background image', description: 'Adds a background image for album pages containing the album art', control: _switch('albumBackground')),
            if (app.get<bool>('albumBackground'))
              (title: 'Album background image blur size', description: 'Adjusts the amount of blur applied to the album background image', control: _number('albumBackgroundBlur', min: 0, max: 6, unit: ' rem')),
            (title: 'Artist background image', description: 'Adds a background image for artist pages containing the artist art', control: _switch('artistBackground')),
            if (app.get<bool>('artistBackground'))
              (title: 'Artist background image blur size', description: 'Adjusts the amount of blur applied to the artist background image', control: _number('artistBackgroundBlur', min: 0, max: 6, unit: ' rem')),
            (
              title: 'Use native cover art aspect ratio',
              description: 'If enabled, cover art will be shown using their native aspect ratio. For art that is not 1:1, the remaining space will be empty',
              control: _switch('nativeAspectRatio'),
            ),
            (title: 'Blur explicit images', description: 'Album and song artwork tagged as explicit will be blurred', control: _switch('blurExplicit')),
            (
              title: 'Image resolution',
              description: 'The resolution for the images used around the app. Original uses the image file as it is',
              control: _select<int>(app.get('imageRes'), const {0: 'Sized to fit (default)', 300: '300 px', 600: '600 px', 1000: '1000 px', -1: 'Original'}, (v) => app.set('imageRes', v)),
            ),
            (title: 'Show favorites', description: 'Controls if the favorite (heart) buttons show up in the interface', control: _switch('showFavorites')),
            (title: 'Show star ratings', description: 'Controls if the star ratings feature shows up in the interface', control: _switch('showRatings')),
            (title: 'Home featured carousel', description: 'Controls whether to show the large featured carousel on the home page', control: _switch('homeCarousel')),
            (
              title: 'Window bar style',
              description: 'The style of the window title bar (Native: the system frame)',
              control: _select<String>(app.get('windowBar'), const {'auto': 'Default for this system', 'windows': 'Windows', 'macos': 'macOS', 'native': 'Native'}, (v) => app.set('windowBar', v)),
            ),
            (title: 'Close to tray', description: 'Closing the window keeps the music playing; quit from the tray icon', control: _switch('closeToTray')),
            (title: 'Playerbar fullscreen toggle', description: 'Allows clicking the album art on the player bar to open the full screen player', control: _switch('playerBarFullscreen')),
            (
              title: 'Fullscreen player auto-open timeout (minutes)',
              description: 'Automatically opens the full screen player after this many minutes without input while a song is playing. 0 turns it off',
              control: _number('fullscreenAfter', min: 0, max: 60),
            ),
            (title: 'Show skip buttons', description: 'Show or hide the skip buttons on the player bar', control: _switch('skipButtons')),
            (title: 'Skip backward (seconds)', description: 'How far the skip backward button and hotkey go back', control: _number('skipBackSeconds', min: 1, max: 60, unit: 's')),
            (title: 'Skip forward (seconds)', description: 'How far the skip forward button and hotkey go ahead', control: _number('skipForwardSeconds', min: 1, max: 60, unit: 's')),
            (title: 'Volume wheel step', description: 'The amount of volume to change when scrolling the mouse wheel on the volume slider', control: _number('volumeWheelStep', min: 1, max: 20)),
          ],
        ),
        (
          'Satsuma',
          'all',
          [
            (title: 'Your devices', description: 'Music follows you: the last device you play on has it, and the others pause', control: _switch('liveSync', value: app.liveSync, onChanged: app.setLiveSync)),
            (title: 'Satsuma server', description: _hubStatus(), control: ToolTextButton(label: 'Edit', onTap: _editHub)),
            (
              title: 'Scan library',
              description: 'Ask the music server to look for new and changed files now',
              control: ToolTextButton(
                label: 'Scan',
                onTap: () => app.subsonic!.startScan().then(
                      (_) => app.onMessage?.call('The music server is scanning your library'),
                      onError: (e) => app.onMessage?.call("Couldn't start the scan: $e"),
                    ),
              ),
            ),
            (
              title: 'Signed in',
              description: '${app.subsonic?.user} at ${app.subsonic?.server}. This device: ${app.deviceName}',
              control: ToolTextButton(label: 'Sign out', onTap: app.logout),
            ),
          ],
        ),
        (
          'External links',
          'all',
          [
            (title: 'Show external links', description: 'Enables showing external links (Last.fm, MusicBrainz, Qobuz, Spotify) on artist/album pages', control: _switch('externalLinks')),
            if (app.get<bool>('externalLinks')) ...[
              (title: 'Show Last.fm links', description: 'Show links to Last.fm on artist/album pages', control: _switch('link_lastfm')),
              (title: 'Show ListenBrainz links', description: 'Show links to ListenBrainz on artist/album pages', control: _switch('link_listenbrainz')),
              (title: 'Show MusicBrainz links', description: 'Show links to MusicBrainz on artist pages', control: _switch('link_musicbrainz')),
              (title: 'Show Qobuz links', description: 'Show links to Qobuz on artist/album pages', control: _switch('link_qobuz')),
              (title: 'Show Spotify links', description: 'Show links to Spotify on artist/album pages', control: _switch('link_spotify')),
              if (_desktop && app.get<bool>('link_spotify'))
                (title: 'Use Spotify app', description: 'Open in the Spotify app instead of your browser', control: _switch('spotifyApp')),
            ],
          ],
        ),
        (
          'Controls',
          'all',
          [
            if (!_desktop)
              (
                title: 'Queue history',
                description: 'The queue opens on the current song. Scroll up to see the songs already played; turn off to show only what plays next',
                control: _switch('queueHistory'),
              ),
            if (_desktop) ...[
              (
                title: 'Play button behavior',
                description: 'Sets the default behavior of the play button when adding songs to the queue',
                control: _select<String>(app.get('playButtonBehavior'), const {'now': 'Play', 'next': 'Add next', 'last': 'Add last', 'shuffle': 'Shuffle'}, (v) => app.set('playButtonBehavior', v)),
              ),
              (
                title: 'Up next queue',
                description: 'Play next adds songs to an Up next section after the current song, in the order they were added. Up next stays next when the queue is shuffled. Disable to insert each Play next directly after the current song',
                control: _switch('upNextQueue'),
              ),
              (
                title: 'Expand album art button',
                description: "Show a button on the player bar's album art to expand it into the sidebar. Disabling this also hides the button and collapses the album art if it is currently expanded",
                control: _switch('sidebarArtButton'),
              ),
              (title: 'Player bar button size', description: 'The size of the player bar buttons', control: _number('buttonSize', min: 10, max: 30, unit: ' px')),
              (title: 'Volume slider width', description: 'The width of the volume slider', control: _number('volumeWidth', min: 40, max: 300, unit: ' px')),
              (
                title: 'Playerbar slider',
                description: 'The waveform is not recommended if on a slow or metered internet connection (needs the Satsuma server)',
                control: _select<String>(app.get('playerbarSlider'), const {'slider': 'Slider', 'waveform': 'Waveform'}, (v) => app.set('playerbarSlider', v)),
              ),
              (title: 'Follow current song', description: 'Automatically scroll the play queue to the current playing song', control: _switch('followCurrentSong')),
              (title: 'Microtonal pitch controls', description: 'Add more pitch controls to go between semi-tones', control: _switch('microtonalPitch')),
            ],
            (title: 'Artist/track radio count', description: 'Sets the number of songs to fetch for artist radio and album radio', control: _number('radioCount', min: 10, max: 100)),
            (
              title: 'Skip low-rated songs',
              description: 'Skip songs rated under this many stars when they come up (0: off; unrated songs always play)',
              control: _number('skipBelowRating', min: 0, max: 5),
            ),
          ],
        ),
        (
          'Remote control',
          'desktop',
          [
            (title: 'Enable remote control server', description: 'Enables the remote control server to allow other devices to control the application', control: _switch('remoteEnabled')),
            if (app.get<bool>('remoteEnabled'))
              (title: 'Remote control address', description: 'Open this on a phone or computer on the same network', control: _RemoteAddress(port: app.get<int>('remotePort'))),
            (title: 'Remote control server port', description: 'Sets the port for the remote control server', control: _number('remotePort', min: 1024, max: 65535)),
            (
              title: 'Remote control server username',
              description: 'Sets the username for the remote control server. If both username and password are empty, authentication will be disabled',
              control: _text('remoteUsername'),
            ),
            (
              title: 'Remote control server password',
              description: 'Sets the password for the remote control server. It is sent without encryption, so use a password you use nowhere else',
              control: _text('remotePassword'),
            ),
          ],
        ),
        (
          'Discord',
          'desktop',
          [
            (
              title: 'Discord rich presence',
              description: 'Shows the song playing on your Discord profile (the Discord app must be running)',
              control: _switch('discord'),
            ),
            (
              title: 'Discord application ID',
              description: 'The Discord application used for the presence (default is the one 1.2 used). Press Enter to save',
              control: _text('discordClientId', hint: '1165957668758900787'),
            ),
            (title: 'Show paused', description: 'Keep showing the song while it is paused', control: _switch('discordShowPaused')),
            (title: 'Show as listening', description: 'Shows "Listening to" instead of "Playing" on your profile', control: _switch('discordListening')),
          ],
        ),
        (
          'Sidebar',
          'desktop',
          [
            (title: 'Sidebar playlist list', description: 'Show or hide the playlist list in the sidebar', control: _switch('sidebarPlaylists')),
            (
              title: 'Playlist filter regex',
              description: 'Hide playlists in the sidebar that match this regular expression. Press Enter to save',
              control: _text('sidebarPlaylistRegex', hint: r'^\[Archive\]'),
            ),
            (
              title: 'Sidebar playlist mode',
              description: 'Show playlists with their cover and song count, or as a compact list of names',
              control: SizedBox(
                width: 150,
                child: _select<String>(app.get<String>('sidebarPlaylistMode'), const {'expanded': 'Expanded', 'compact': 'Compact'}, (v) => app.set('sidebarPlaylistMode', v)),
              ),
            ),
            (title: 'Sidebar playlist sorting', description: 'Drag playlists in the sidebar to set their order', control: _switch('sidebarPlaylistSorting')),
            (title: 'Playlist folders', description: 'Group playlists into folders by splitting their names on a separator', control: _switch('sidebarPlaylistFolders')),
            (title: 'Playlist folder separator', description: 'The text that splits a playlist name into folders. Press Enter to save', control: _text('playlistFolderSeparator', hint: '/')),
            (title: 'Sidebar (collapsed) navigation', description: 'Show the navigation buttons in the collapsed sidebar', control: _switch('railNavigation')),
            (title: 'Sidebar configuration', description: 'Select the extra pages that appear in the sidebar', control: ToolTextButton(label: 'Edit', onTap: _editSidebar)),
          ],
        ),
        (
          'Server extras',
          'all',
          [
            if (!_desktop)
              (
                title: 'Extras on Wi-Fi only',
                description: 'Online lyrics and artist and cover lookups wait for Wi-Fi. Playback is not affected.',
                control: _switch('extrasWifiOnly'),
              ),
            (
              title: 'Fill missing artists and covers',
              description: 'About once a day the Satsuma server looks up downloaded songs with no artist or picture. The server does the work, not this device.',
              control: _switch('metadataAutoFill'),
            ),
            (
              title: 'Fill missing artists and covers now',
              description: 'Ask the Satsuma server to scan its downloaded songs. It also joins albums that show up as one single per song.',
              control: ToolTextButton(label: 'Start', onTap: () => app.fillMetadata(manual: true)),
            ),
          ],
        ),
        (
          'Lyrics',
          'all',
          [
            (
              title: 'Find lyrics online',
              description: 'When your music server has no lyrics for a song, look them up on LRCLIB',
              control: _switch('onlineLyrics'),
            ),
            (title: 'Follow current lyric', description: 'Scroll the lyric to the current playing position', control: _switch('followLyric')),
          ],
        ),
        (
          'Playlists',
          'all',
          [
            (
              title: 'Allow adding duplicates to playlist',
              description: 'If enabled, songs already in a playlist are added again instead of being skipped',
              control: _switch('playlistDuplicates'),
            ),
          ],
        ),
        (
          'Offline',
          'all',
          [
            (
              title: 'Sync starred tracks for offline use',
              description: 'Keep your favorite songs saved on this device',
              control: _switch('syncStarredOffline'),
            ),
            (
              title: 'Saved on this device',
              description: _offlineSize(),
              control: ToolTextButton(label: 'Delete all', onTap: _deleteOffline),
            ),
          ],
        ),
        (
          'Scrobble',
          'all',
          [
            (title: 'Scrobble', description: 'Scrobble plays to your media server', control: _switch('scrobble')),
            (title: 'Minimum scrobble duration (percentage)', description: 'The minimum percentage of the song that must be played before it is scrobbled', control: _number('scrobblePercent', min: 0, max: 90, unit: '%')),
            (title: 'Minimum scrobble (seconds)', description: 'The minimum duration in seconds of the song that must be played before it is scrobbled', control: _number('scrobbleSeconds', min: 0, max: 600, unit: 's')),
            if (SongNotifications.supported)
              (title: 'Enable song notifications', description: 'Show notifications when changing the current song', control: _switch('songNotifications')),
          ],
        ),
      ];

  List<_Section> _playback() => [
        (
          'Audio',
          'all',
          [
            if (_desktop) (title: 'Audio player', description: 'Select the audio player to use for playback', control: _select<String>('mpv', const {'mpv': 'MPV'}, (_) {})),
            (
              title: 'ReplayGain mode',
              description: 'Adjust volume gain according to ReplayGain values stored in the file metadata',
              control: _select<String>(app.replayGain, const {'off': 'None', 'track': 'Track', 'album': 'Album'}, (v) => app.set('replayGain', v)),
            ),
            (
              title: 'ReplayGain preamp (dB)',
              description: 'Raise or lower every song on top of its ReplayGain value',
              control: _number('rgPreamp', min: -15, max: 15, unit: ' dB'),
            ),
            (title: 'ReplayGain clipping', description: 'Prevent clipping caused by ReplayGain by automatically lowering the gain', control: _switch('rgClip')),
            (
              title: 'ReplayGain fallback',
              description: 'Gain for songs without ReplayGain values (dB)',
              control: _number('rgFallback', min: -15, max: 15, unit: ' dB'),
            ),
            (title: 'Preserve pitch', description: 'Preserves pitch when modifying playback speed', control: _switch('preservePitch')),
            (title: 'Audio fade on status change', description: 'Enables fade out and fade in when play/pause status changes', control: _switch('fadeOnStatus')),
            (
              title: 'Sample rate',
              description: 'Select the output sample rate to be used if the sample frequency selected is different from that of the current media',
              control: _select<int>(app.get('sampleRate'), const {0: 'Same as the song', 44100: '44100 Hz', 48000: '48000 Hz', 88200: '88200 Hz', 96000: '96000 Hz', 192000: '192000 Hz'}, (v) => app.set('sampleRate', v)),
            ),
            (title: 'Compressor', description: 'Dynamic range compressor: evens out loud and quiet parts', control: _switch('compressor')),
            (title: 'Crossfade', description: 'Blend the end of each song into the next (0: gapless)', control: _number('crossfade', min: 0, max: 15, unit: 's')),
            (
              title: 'Equalizer',
              description: app.get<bool>('eqOn') ? 'On' : 'Shape the sound with 10 bands, presets and a preamp',
              control: ToolTextButton(label: 'Edit', onTap: () => showEqualizer(context, app, page: !_desktop)),
            ),
          ],
        ),
        (
          'Player Filters',
          'all',
          [
            (
              title: 'Filter songs from the queue',
              description: 'Omit songs from being added to the queue based on the following criteria',
              control: ToolTextButton(label: 'Add', onTap: () => _setFilters([..._filters, PlayerFilter()])),
            ),
            for (final (i, f) in _filters.indexed) (title: 'Filter ${i + 1}', description: 'Leave out songs where', control: _filterRow(i, f)),
          ],
        ),
        (
          'Transcoding',
          'all',
          [
            _desktop
                ? (title: 'Streaming quality', description: 'Stream at this bitrate (Original: no transcoding)', control: _quality(app.wifiBitRate, (v) => app.setBitRate(wifi: v)))
                : (title: 'Quality on Wi-Fi', description: 'Stream at this bitrate on Wi-Fi and wired networks', control: _quality(app.wifiBitRate, (v) => app.setBitRate(wifi: v))),
          ],
        ),
        (
          'Appearance',
          'mobile',
          [
            (title: 'Wallpaper colors', description: 'Take the accent colors from your wallpaper (Material You, Android 12 and up)', control: _switch('phoneDynamicColor')),
            (
              title: 'Theme',
              description: 'Dark, light, or follow the system',
              control: SizedBox(
                width: 130,
                child: _select<String>(app.get<String>('phoneThemeMode'), const {'dark': 'Dark', 'light': 'Light', 'system': 'System'}, (v) => app.set('phoneThemeMode', v)),
              ),
            ),
            if (!app.get<bool>('phoneDynamicColor'))
              (title: 'Accent color', description: 'The color of buttons, sliders and highlights', control: SizedBox(width: 170, child: _accentPicker('phoneAccent'))),
            (title: 'Pure black', description: 'AMOLED dark theme: black backgrounds', control: _switch('phoneAmoled')),
            (title: 'Rounded corners', description: 'Round the corners of covers and cards', control: _switch('phoneRounded')),
            (
              title: 'Font',
              description: 'The font for the whole app',
              control: SizedBox(
                width: 130,
                child: _select<String>(app.get<String>('phoneFont'), const {'Inter': 'Inter', 'Poppins': 'Poppins', 'system': 'System'}, (v) => app.set('phoneFont', v)),
              ),
            ),
            (title: 'Text size', description: 'Makes text bigger or smaller, on top of your phone\'s own text size', control: _number('phoneTextScale', min: 80, max: 150, unit: '%')),
            (title: 'Show song star rating', description: 'Show the stars you gave a song in song lists', control: _switch('showSongRating')),
            (title: 'Show track number', description: 'Album pages show track numbers instead of covers', control: _switch('showTrackNumber')),
            (title: 'Sort recent searches chronologically', description: 'Newest first; off sorts them A to Z', control: _switch('recentChronological')),
            (title: 'Always on display', description: 'Keep the screen on while Satsuma Player is open', control: _switch('alwaysOnDisplay')),
            (title: 'Show audio quality', description: 'The bitrate and audio format are shown for each song', control: _switch('showQuality')),
            (title: 'Show album year', description: 'Shows the year of each album on artist pages', control: _switch('showAlbumYear')),
            (title: 'Devices button in the player', description: 'Show the devices and casting button under the player controls (Home always has one)', control: _switch('phonePlayerDevices')),
            (title: 'Grid columns', description: 'Columns in the playlist, track and album grids (pinch a grid to change it there)', control: _number('phoneSpan', min: 1, max: 6)),
          ],
        ),
        (
          'Headphones',
          'mobile',
          [
            (
              title: 'Play when Bluetooth connects',
              description: 'Start playing when Bluetooth headphones, a speaker or a car connect. Unplugging or disconnecting headphones always pauses.',
              control: _switch('bluetoothAutoPlay'),
            ),
          ],
        ),
        (
          'Mobile data',
          'mobile',
          [
            (title: 'Quality on mobile data', description: 'Stream at this bitrate on mobile data', control: _quality(app.mobileBitRate, (v) => app.setBitRate(mobile: v))),
            (title: 'Download on Wi-Fi only', description: 'Hold offline downloads until you are on Wi-Fi', control: _switch('downloadWifiOnly')),
          ],
        ),
        (
          'Auto DJ',
          'all',
          [
            (title: 'Enable', description: 'Keep the music going when the queue runs out', control: _switch('autoDj')),
            (
              title: 'Mode',
              description: 'Choose to add either songs or entire albums to the queue',
              control: Segmented<String>(value: app.get('autoDjMode'), height: 32, fontSize: 13, options: const [('songs', 'Songs'), ('albums', 'Albums')], onChanged: (v) => app.set('autoDjMode', v)),
            ),
            (
              title: app.get<String>('autoDjMode') == 'albums' ? 'Album selection mode' : 'Song selection mode',
              description: 'Pick similar music or anything from your library',
              control: _select<String>(app.get('autoDjSource'), const {'similar': 'Similar', 'library_random': 'Random'}, (v) => app.set('autoDjSource', v)),
            ),
            (title: 'Item count', description: 'The number of items attempted to be added to the queue', control: _number('autoDjCount', min: 1, max: 50)),
            (title: 'Timing', description: 'The number of songs remaining in the queue before auto DJ is triggered', control: _number('autoDjTiming', min: 1, max: 5)),
            (title: 'Allow duplicates', description: 'Allow songs or albums already in the queue to be added again by Auto DJ', control: _switch('allowRepeats')),
            (
              title: 'Only similar',
              description: 'Only add items that are similar to the triggering song. The item count is treated as a maximum amount of items to add instead of being filled up to the limit by other sources',
              control: _switch('onlySimilar'),
            ),
            (title: 'Smooth transitions', description: 'Blend each song into the next while Auto DJ is on, like a DJ. Your own crossfade comes back when Auto DJ is off.', control: _switch('smoothTransitions')),
          ],
        ),
      ];

  List<_Section> _hotkeys() {
    final defaults = {for (final (label, keys, _) in defaultHotkeys(app, NavScope.of(context), (_) {})) label: keys};
    return [
        (
          'Application hotkeys',
          'desktop',
          [
            for (final (label, keys, _, _) in appHotkeys(app, NavScope.of(context), (_) {}))
              (title: label, description: '', control: HotkeyField(app: app, label: label, keys: keys, defaultKeys: defaults[label] ?? '')),
          ],
        ),
    ];
  }

  List<_Section> _advanced() => [
        (
          'Update',
          'all',
          [
            (
              title: 'Check for updates',
              description: 'Look for a newer Satsuma Player release on GitHub when the app starts',
              control: _switch('updateCheck'),
            ),
          ],
        ),
        (
          'About',
          'all',
          [
            (
              title: 'Version',
              description: 'Satsuma Player $appVersion. Test builds are published to the satsuma-flutter-preview release',
              control: ToolTextButton(label: 'Check now', onTap: _checkUpdate),
            ),
          ],
        ),
        (
          'Backup',
          'all',
          [
            (
              title: 'Export settings',
              description: 'Save your settings to a file (no sign-in details)',
              control: ToolTextButton(label: 'Export', onTap: _export),
            ),
            (
              title: 'Import settings',
              description: 'Load settings from a file you exported',
              control: ToolTextButton(label: 'Import', onTap: _import),
            ),
          ],
        ),
        (
          'Cache',
          'all',
          [
            (
              title: 'Clear Satsuma Player cache',
              description: 'Reloads playlists and images. Settings, server credentials and offline downloads are kept',
              control: ToolTextButton(
                label: 'Clear',
                onTap: () {
                  PaintingBinding.instance.imageCache
                    ..clear()
                    ..clearLiveImages();
                  app.libraryChanged();
                },
              ),
            ),
          ],
        ),
      ];

  /// Every section this device shows, shared ones first.
  List<_Section> _mine() {
    final mine = _desktop ? 'desktop' : 'mobile';
    return [..._general(), ..._playback(), if (_desktop) ..._hotkeys(), ..._advanced()].where((s) => s.$2 == 'all' || s.$2 == mine).toList()
      ..sort((a, b) => (a.$2 == 'all' ? 0 : 1).compareTo(b.$2 == 'all' ? 0 : 1));
  }

  /// Our sections under the 1.2 Android categories (global_preferences.xml), in its order.
  static const _phoneCategories = {
    'Satsuma': 'General',
    'Appearance': 'UI',
    'External links': 'UI',
    'Audio': 'Sound',
    'Auto DJ': 'Auto DJ',
    'Mobile data': 'Battery and data',
    'Controls': 'Players',
    'Cache': 'Data',
    'Transcoding': 'Transcoding',
    'Scrobble': 'Miscellaneous',
    'Update': 'Updates',
    'About': 'About',
    'Server extras': 'Battery and data',
    'Lyrics': 'Players',
    'Headphones': 'Players',
    'Playlists': 'Playlist',
    'Offline': 'Data',
    'Backup': 'Data',
  };
  static const _categoryOrder = ['General', 'UI', 'Sound', 'Auto DJ', 'Battery and data', 'Players', 'Playlist', 'Data', 'Transcoding', 'Miscellaneous', 'Updates', 'About'];

  List<_Row> _category(String c) => [
        for (final (title, _, rows) in _mine())
          if ((_phoneCategories[title] ?? 'General') == c) ...rows,
      ];

  /// The 1.2 Android settings: a list of categories, each opening its own page.
  Widget _phone(BuildContext context) => ListView(children: [
        for (final title in _categoryOrder.where((c) => _category(c).isNotEmpty)) ...[
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: const SizedBox(width: 40, child: Icon(Icons.chevron_right)),
            title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _PhoneCategory(title: title, rows: () => _category(title), app: app))),
          ),
          const Divider(height: 1),
        ],
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: const SizedBox(width: 40, child: Icon(Icons.restart_alt)),
          title: const Text('Reset to default', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
          onTap: _confirmReset,
        ),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([app, app.hub?.status, app.offline]),
        builder: (context, _) {
          if (!_desktop) return _phone(context);
          final q = _query.toLowerCase();
          final tabs = [('General', _general), ('Playback', _playback), if (_desktop) ('Hotkeys', _hotkeys), ('Advanced', _advanced)];
          final tab = _tab.clamp(0, tabs.length - 1);
          final mine = _desktop ? 'desktop' : 'mobile';
          final all = tabs[tab].$2().where((s) => s.$2 == 'all' || s.$2 == mine).toList()
            ..sort((a, b) => (a.$2 == 'all' ? 0 : 1).compareTo(b.$2 == 'all' ? 0 : 1)); // shared first
          final sections = [
            for (final (title, scope, rows) in all)
              (title, scope, [for (final r in rows) if (q.isEmpty || '${r.title} ${r.description}'.toLowerCase().contains(q)) r]),
          ].where((s) => s.$3.isNotEmpty);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              height: 60,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 44, 0),
                child: Row(children: [
                  Text('Settings', style: TextStyle(fontFamily: displayFont, fontSize: 36, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  PageSearch(query: _query, onChanged: (v) => setState(() => _query = v)),
                  const SizedBox(width: 4),
                  Material(
                    color: SatsumaColors.surface,
                    borderRadius: BorderRadius.circular(3),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(3),
                      onTap: _confirmReset,
                      child: const SizedBox(height: 36, child: Padding(padding: EdgeInsets.symmetric(horizontal: 19), child: Center(child: Text('Reset to default', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500))))),
                    ),
                  ),
                ]),
              ),
            ),
            Container(
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: SatsumaColors.border, width: 2))),
              child: Row(children: [
                for (final (i, (label, _)) in tabs.indexed)
                  InkWell(
                    onTap: () => setState(() => _tab = i),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tab == i ? SatsumaColors.primary : Colors.transparent, width: 2))),
                      transform: Matrix4.translationValues(0, 2, 0),
                      child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(8, 16, 8, 32), children: [
                for (final (title, scope, rows) in sections) ...[
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(switch (scope) { 'all' => 'Desktop and phone', 'desktop' => 'This computer', _ => 'This phone' }, style: TextStyle(fontSize: 12, color: SatsumaColors.muted)),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  for (final r in rows)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                      child: Row(children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(r.title, style: const TextStyle(fontSize: 14)),
                                if (r.description.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(r.description, style: TextStyle(fontSize: 13, color: SatsumaColors.muted)),
                                ],
                              ]),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        r.control,
                      ]),
                    ),
                  Divider(height: 1, color: SatsumaColors.raised),
                  const SizedBox(height: 14),
                ],
              ]),
            ),
          ]);
        },
      );

  Future<void> _export() async {
    final json = const JsonEncoder.withIndent('  ').convert(app.exportSettings());
    try {
      final uri = await FilePicker.saveFile(fileName: 'satsuma-settings.json', bytes: Uint8List.fromList(utf8.encode(json)), dialogTitle: 'Export settings');
      if (uri != null) app.onMessage?.call('Settings exported');
    } catch (e) {
      app.onMessage?.call('Could not export settings: $e');
    }
  }

  Future<void> _import() async {
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Import settings', type: FileType.custom, allowedExtensions: const ['json']);
      if (files.isEmpty) return;
      final values = jsonDecode(utf8.decode(await files.first.readAsBytes()));
      if (values is! Map<String, dynamic>) throw const FormatException('not a settings file');
      final n = await app.importSettings(values);
      app.onMessage?.call('Imported $n settings');
    } catch (e) {
      app.onMessage?.call('Could not import settings: $e');
    }
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset to default'),
        content: const Text('Put every setting back to its default? Shared settings change on your other devices too.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) await app.resetSettings();
  }
}

/// One 1.2 Android settings category: title and summary on the left, the control on the right.
class _PhoneCategory extends StatelessWidget {
  const _PhoneCategory({required this.title, required this.rows, required this.app});
  final String title;
  final List<_Row> Function() rows;
  final AppState app;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListenableBuilder(
          listenable: Listenable.merge([app, app.hub?.status, app.offline]),
          builder: (context, _) => ListView(children: [
            for (final r in rows())
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 14, 16, 14),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.title, style: const TextStyle(fontSize: 16)),
                      if (r.description.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(r.description, style: TextStyle(fontSize: 14, color: SatsumaColors.muted)),
                      ],
                    ]),
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: r.control),
                ]),
              ),
          ]),
        ),
      );
}

/// The addresses the remote control page answers on (1.2 shows a localhost link).
class _RemoteAddress extends StatelessWidget {
  const _RemoteAddress({required this.port});
  final int port;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<NetworkInterface>>(
        future: NetworkInterface.list(type: InternetAddressType.IPv4),
        builder: (context, snap) {
          final ips = [for (final i in snap.data ?? const <NetworkInterface>[]) for (final a in i.addresses) a.address];
          return SizedBox(
            width: 250,
            child: SelectableText(
              [for (final ip in ips.isEmpty ? ['localhost'] : ips) 'http://$ip:$port'].join('\n'),
              style: TextStyle(fontSize: 13, color: SatsumaColors.primary),
            ),
          );
        },
      );
}
