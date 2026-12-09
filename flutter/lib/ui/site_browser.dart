import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:webview_all/webview_all.dart';

import '../core/app_state.dart';
import '../core/site_links.dart';
import 'nav.dart';
import 'theme.dart';
import 'widgets.dart' show phoneUi;

/// YouTube or SoundCloud inside the app, with the 1.2 floating Back and Download buttons.
/// Download opens "Save to your music server" for whatever page is showing.
class SiteBrowser extends StatefulWidget {
  const SiteBrowser({super.key, required this.app, required this.home});
  final AppState app;
  final String home;

  @override
  State<SiteBrowser> createState() => _SiteBrowserState();
}

class _SiteBrowserState extends State<SiteBrowser> {
  late final WebViewController _web;
  late String _url = widget.home;

  /// On Linux the page is a native window drawn over the app, so nothing can float on top of it:
  /// the buttons get a strip below it, and the page hides while the popup is open.
  static final _native = Platform.isLinux;
  bool _hidden = false;
  AppNav? _nav;

  /// Phone back: back inside the site first (1.2 Android).
  Future<bool> _backInSite() async {
    if (!await _web.canGoBack()) return false;
    await _web.goBack();
    return true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _nav = NavScope.of(context)..interceptBack = _backInSite;
  }

  @override
  void initState() {
    super.initState();
    widget.app.downloads?.watch(); // finish messages + library rescan while this page is open
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onUrlChange: (c) {
          if (c.url != null && mounted) setState(() => _url = c.url!);
        },
        onPageFinished: (u) {
          if (mounted) setState(() => _url = u);
        },
      ))
      ..loadRequest(Uri.parse(widget.home));
  }

  @override
  void dispose() {
    widget.app.downloads?.unwatch();
    if (_nav?.interceptBack == _backInSite) _nav!.interceptBack = null;
    super.dispose();
  }

  Future<void> _download() async {
    final url = await _web.currentUrl() ?? _url;
    if (!mounted) return;
    if (_native) setState(() => _hidden = true);
    await showSaveToServer(context, widget.app, url);
    if (mounted && _native) setState(() => _hidden = false);
  }

  @override
  Widget build(BuildContext context) {
    final canDownload = DownloadTarget.of(_url).ok;
    final page = Offstage(offstage: _hidden, child: WebViewWidget(controller: _web));
    if (phoneUi) {
      // 1.2 Android: one orange download button at the bottom right, dimmed off a song page.
      final fab = AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: canDownload ? 1 : 0.55,
        child: FloatingActionButton(
          heroTag: null,
          backgroundColor: const Color(0xFFF28C28),
          foregroundColor: Colors.white,
          tooltip: 'Download',
          onPressed: _download,
          child: const Icon(Icons.download),
        ),
      );
      if (_native) return Column(children: [Expanded(child: page), Padding(padding: const EdgeInsets.fromLTRB(0, 8, 20, 8), child: Align(alignment: Alignment.centerRight, child: fab))]);
      return Stack(children: [Positioned.fill(child: page), Positioned(right: 20, bottom: 16, child: fab)]);
    }
    final buttons = Row(mainAxisSize: MainAxisSize.min, children: [
          _FloatingButton(
            size: 40,
            color: const Color(0xE6282828),
            tooltip: 'Back',
            onTap: () async {
              if (await _web.canGoBack()) await _web.goBack();
            },
            child: const Icon(RemixIcons.arrow_left_line, size: 20, color: Colors.white),
          ),
          const SizedBox(width: 12),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: canDownload ? 1 : 0.55,
            child: _FloatingButton(
              size: 56,
              color: const Color(0xFFF28C28),
              tooltip: canDownload ? 'Download to music server' : 'Open a song or playlist first',
              onTap: _download,
              child: const Icon(RemixIcons.download_2_fill, size: 26, color: Colors.white),
            ),
          ),
        ]);
    if (_native) {
      return Column(children: [
        Expanded(child: page),
        Padding(padding: const EdgeInsets.fromLTRB(24, 12, 24, 12), child: Align(alignment: Alignment.centerRight, child: buttons)),
      ]);
    }
    return Stack(children: [
      Positioned.fill(child: page),
      Positioned(right: 24, bottom: 24, child: buttons),
    ]);
  }
}

class _FloatingButton extends StatelessWidget {
  const _FloatingButton({required this.size, required this.color, required this.tooltip, required this.onTap, required this.child});
  final double size;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: color,
          shape: const CircleBorder(),
          elevation: 0,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x73000000), blurRadius: 14, offset: Offset(0, 4))]),
              child: child,
            ),
          ),
        ),
      );
}

/// The 1.2 "Save to your music server" popup: song or playlist, with editable artist and title
/// read from the link first.
Future<void> showSaveToServer(BuildContext context, AppState app, String url) => showDialog(
      context: context,
      builder: (_) => _SaveToServer(app: app, url: url),
    );

class _SaveToServer extends StatefulWidget {
  const _SaveToServer({required this.app, required this.url});
  final AppState app;
  final String url;

  @override
  State<_SaveToServer> createState() => _SaveToServerState();
}

class _SaveToServerState extends State<_SaveToServer> {
  late final DownloadTarget target = DownloadTarget.of(widget.url);
  late String mode = target.isPlaylistPage || !target.hasVideo ? 'playlist' : 'single';
  final artist = TextEditingController();
  final title = TextEditingController();
  Map<String, dynamic>? preview;
  String? previewError;
  bool submitting = false;

  @override
  void initState() {
    super.initState();
    if (target.ok && target.hasVideo) _loadPreview();
  }

  Future<void> _loadPreview() async {
    try {
      final p = await widget.app.hub!.preview(widget.url);
      if (!mounted) return;
      setState(() {
        preview = p;
        artist.text = '${p['artist'] ?? ''}';
        title.text = '${p['title'] ?? ''}';
      });
    } catch (e) {
      if (mounted) setState(() => previewError = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _submit() async {
    setState(() => submitting = true);
    final p = preview;
    try {
      await widget.app.hub!.download(
        widget.url,
        mode,
        artist: mode == 'single' && p != null && artist.text != p['artist'] ? artist.text : null,
        title: mode == 'single' && p != null && title.text != p['title'] ? title.text : null,
      );
      widget.app.downloads?.started();
      widget.app.onMessage?.call(mode == 'playlist'
          ? 'Download started: the whole playlist is going to your server'
          : 'Download started: ${title.text.isEmpty ? 'song' : title.text} is going to your server');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      widget.app.onMessage?.call("Couldn't start download: ${'$e'.replaceFirst('Exception: ', '')}");
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final single = DownloadTarget.isSoundcloud(widget.url) ? 'Track' : 'Video';
    if (!target.ok) {
      return AlertDialog(
        title: const Text('Save to your music server'),
        content: Text('Open a ${single.toLowerCase()} or a playlist first, then press the download button.'),
        actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      );
    }
    final loading = mode == 'single' && preview == null && previewError == null;
    return AlertDialog(
      title: const Text('Save to your music server'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 'single', label: Text(single), enabled: target.hasVideo),
              ButtonSegment(value: 'playlist', label: const Text('Playlist'), enabled: target.hasList),
            ],
            selected: {mode},
            onSelectionChanged: (s) => setState(() => mode = s.first),
          ),
          const SizedBox(height: 16),
          if (mode == 'single')
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox.square(
                  dimension: 96,
                  child: preview?['thumbnail'] != null
                      ? Image.network('${preview!['thumbnail']}', fit: BoxFit.cover)
                      : const ColoredBox(color: SatsumaColors.surface),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextField(controller: artist, enabled: preview != null, decoration: const InputDecoration(labelText: 'Artist')),
                  const SizedBox(height: 8),
                  TextField(controller: title, enabled: preview != null, decoration: const InputDecoration(labelText: 'Title')),
                  if (previewError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text("Couldn't read details ($previewError). The song will still download with automatic tags.", style: mutedText(context, size: 12)),
                    ),
                ]),
              ),
            ])
          else
            Text(
              'Every song in this playlist is saved as an MP3 in a folder named after the playlist, each with its own artist, title and cover.',
              style: mutedText(context, size: 14),
            ),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: loading || submitting ? null : _submit, child: Text(submitting ? 'Starting...' : 'Download')),
      ],
    );
  }
}
