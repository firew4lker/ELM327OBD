import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:obd_core/obd_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_controller.dart';

/// Built-in and user-defined calculated values; runs the engine on the live
/// data store and keeps the user's formulas.
class CalculatedController extends ChangeNotifier {
  CalculatedController(this.live) : engine = CalculatedEngine(live.store) {
    live.calculated = () => all;
    _apply();
  }

  final LiveController live;
  final CalculatedEngine engine;
  final List<CalculatedPid> builtIns = builtInCalculatedPids();
  List<CalculatedPid> user = [];

  static const _key = 'calc.user';

  List<CalculatedPid> get all => [...builtIns, ...user];

  /// Must finish before dashboard layouts load, so charts using user values
  /// find them.
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null) {
      try {
        user = [
          for (final j in jsonDecode(raw) as List)
            CalculatedPid.fromJson((j as Map).cast<String, Object?>()),
        ];
      } catch (_) {
        user = []; // unreadable settings: start clean
      }
    }
    _apply();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final c in user) c.toJson()]));
  }

  void _apply() {
    engine.setAll(all);
    live.refreshSupported();
    notifyListeners();
  }

  int nextUserId() {
    var id = firstUserCalculatedPid;
    for (final c in user) {
      if (c.id >= id) id = c.id + 1;
    }
    return id;
  }

  /// Adds or replaces (same id) a user-defined value.
  Future<void> put(CalculatedPid c) async {
    final i = user.indexWhere((u) => u.id == c.id);
    if (i >= 0) {
      user[i] = c;
    } else {
      user.add(c);
    }
    _apply();
    await _save();
  }

  Future<void> delete(int id) async {
    user.removeWhere((c) => c.id == id);
    _apply();
    await _save();
  }

  @override
  void dispose() {
    engine.dispose();
    super.dispose();
  }
}
