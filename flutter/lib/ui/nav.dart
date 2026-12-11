import 'package:material_ui/material_ui.dart';

/// One screen in the content area. [section] is the sidebar / bottom bar entry it belongs to.
class NavEntry {
  NavEntry(this.section, this.build, {this.kind, this.id, this.ownBar = false});

  /// The page draws its own toolbar with a back button (phone detail pages).
  final bool ownBar;
  final String section;

  /// What this screen shows ('home', `playlist:ID`, ...), so the sidebar can light it up.
  final String? id;

  /// Entries of the same kind replace each other instead of piling up (search as you type).
  final String? kind;
  final WidgetBuilder build;
}

/// Back/forward history for the content area, like the desktop app's arrows. The sidebar and
/// player bar stay put while this changes.
class AppNav extends ChangeNotifier {
  AppNav(NavEntry home) : _back = [home];

  final List<NavEntry> _back;
  final List<NavEntry> _forward = [];

  NavEntry get current => _back.last;

  /// The pages behind the current one, oldest first.
  List<NavEntry> get history => List.unmodifiable(_back);

  /// Where this history started (the phone tab it was opened from).
  NavEntry get start => _back.first;
  bool get canBack => _back.length > 1;
  bool get canForward => _forward.isNotEmpty;

  /// Set by a page that goes back inside itself first (a website); true: it went back.
  Future<bool> Function()? interceptBack;

  /// The phone back button and gesture: back inside the page if it can, else to the last page.
  Future<void> goBack() async {
    final inPage = interceptBack;
    if (inPage != null && await inPage()) return;
    back();
  }

  void open(NavEntry e) {
    interceptBack = null;
    if (e.kind != null && current.kind == e.kind) _back.removeLast();
    _back.add(e);
    _forward.clear();
    notifyListeners();
  }

  /// A top-level section: starts a fresh history from it.
  void root(NavEntry e) {
    interceptBack = null;
    _back
      ..clear()
      ..add(e);
    _forward.clear();
    notifyListeners();
  }

  /// A top-level section with [base] behind it, so back returns there (the phone tabs sit on
  /// Home, as in the old Android app).
  void rootOver(NavEntry base, NavEntry e) {
    interceptBack = null;
    _back
      ..clear()
      ..add(base)
      ..add(e);
    _forward.clear();
    notifyListeners();
  }

  void back() {
    if (!canBack) return;
    interceptBack = null;
    _forward.add(_back.removeLast());
    notifyListeners();
  }

  void forward() {
    if (!canForward) return;
    _back.add(_forward.removeLast());
    notifyListeners();
  }
}

class NavScope extends InheritedWidget {
  const NavScope({super.key, required this.nav, required super.child});
  final AppNav nav;

  static AppNav of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<NavScope>()!.nav;

  @override
  bool updateShouldNotify(NavScope old) => old.nav != nav;
}
