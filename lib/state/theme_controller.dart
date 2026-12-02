import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light / dark / follow-the-system choice, remembered between runs.
/// Dark is the default (easier on the eyes in a car at night).
class ThemeController extends ChangeNotifier {
  ThemeController() {
    _load();
  }

  ThemeMode mode = ThemeMode.dark;
  bool _forced = false;
  static const _key = 'ui.themeMode';

  /// Use [m] this session without saving it (debug switch).
  void force(ThemeMode m) {
    _forced = true;
    mode = m;
    notifyListeners();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_forced) return;
    final saved = ThemeMode.values.asNameMap()[prefs.getString(_key)];
    if (saved != null && saved != mode) {
      mode = saved;
      notifyListeners();
    }
  }

  Future<void> set(ThemeMode m) async {
    if (m == mode) return;
    mode = m;
    notifyListeners();
    if (_forced) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, m.name);
  }
}
