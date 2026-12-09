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
  bool get canBack => _back.length > 1;
  bool get canForward => _forward.isNotEmpty;

  void open(NavEntry e) {
    if (e.kind != null && current.kind == e.kind) _back.removeLast();
    _back.add(e);
    _forward.clear();
    notifyListeners();
  }

  /// A top-level section: starts a fresh history from it.
  void root(NavEntry e) {
    _back
      ..clear()
      ..add(e);
    _forward.clear();
    notifyListeners();
  }

  void back() {
    if (!canBack) return;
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
