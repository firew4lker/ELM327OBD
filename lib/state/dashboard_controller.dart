import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dashboard_model.dart';
import 'live_controller.dart';

/// Dashboard layouts (persisted), the maximized chart, the shared cursor and
/// the paused view.
class DashboardController extends ChangeNotifier {
  DashboardController(this.live) {
    _load();
  }

  static const owner = 'dashboard';
  final LiveController live;

  List<DashboardLayout> layouts = presetLayouts();
  int _current = 0;

  /// Slot shown full screen, or null for the grid.
  int? maximized;

  /// Shared crosshair time (store seconds), or null when not hovering.
  final ValueNotifier<double?> cursor = ValueNotifier(null);
  bool syncCursor = true;

  /// When paused, the chart view stops at this time (data keeps recording).
  double? pausedAt;

  /// Chart on which the cursor is shown when cursors are not synced.
  int? cursorSlot;

  /// Increases on every configuration change; charts repaint on it.
  int revision = 0;

  bool loaded = false;
  Timer? _saveTimer;

  static const _prefsLayouts = 'dashboard.layouts';
  static const _prefsCurrent = 'dashboard.current';

  DashboardLayout get layout => layouts[_current.clamp(0, layouts.length - 1)];
  int get currentIndex => _current;
  bool get paused => pausedAt != null;

  /// Right edge of the charts' time axis.
  double get viewEnd => pausedAt ?? live.store.now;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsLayouts);
    if (raw != null) {
      try {
        final list = (jsonDecode(raw) as List).map((e) => DashboardLayout.fromJson((e as Map).cast<String, Object?>()));
        if (list.isNotEmpty) layouts = list.toList();
      } catch (_) {
        // Corrupt settings: fall back to the presets.
      }
    }
    _current = (prefs.getInt(_prefsCurrent) ?? 0).clamp(0, layouts.length - 1);
    loaded = true;
    _changed(save: false);
  }

  void _changed({bool save = true}) {
    revision++;
    live.setOwnerPids(owner, layout.pids);
    if (maximized != null && (maximized! >= layout.visibleSlots || layout.slots[maximized!] == null)) {
      maximized = null;
    }
    notifyListeners();
    if (save) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 500), _save);
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsLayouts, jsonEncode([for (final l in layouts) l.toJson()]));
    await prefs.setInt(_prefsCurrent, _current);
  }

  // ---- Charts ---------------------------------------------------------------

  void setChart(int slot, ChartConfig? chart) {
    layout.slots[slot] = chart;
    _changed();
  }

  void swap(int a, int b) {
    if (a == b) return;
    final s = layout.slots;
    final t = s[a];
    s[a] = s[b];
    s[b] = t;
    _changed();
  }

  /// Copies the chart into the first empty visible slot. False if none.
  bool duplicate(int slot) {
    final src = layout.slots[slot];
    if (src == null) return false;
    for (var i = 0; i < layout.visibleSlots; i++) {
      if (layout.slots[i] == null) {
        layout.slots[i] = src.copy(newId: true);
        _changed();
        return true;
      }
    }
    return false;
  }

  void toggleSeries(int slot, int index) {
    final c = layout.slots[slot];
    if (c == null) return;
    c.series[index].visible = !c.series[index].visible;
    _changed();
  }

  /// Mouse-wheel zoom of one chart's time window.
  void zoom(int slot, double factor) {
    final c = layout.slots[slot];
    if (c == null) return;
    c.window = (c.window * factor).clamp(5, 1800).toDouble();
    _changed();
  }

  void setGrid(int columns, int rows) {
    layout
      ..columns = columns
      ..rows = rows;
    _changed();
  }

  void toggleMaximized(int slot) {
    if (layout.slots[slot] == null) return;
    maximized = maximized == slot ? null : slot;
    notifyListeners();
  }

  void restore() {
    if (maximized == null) return;
    maximized = null;
    notifyListeners();
  }

  // ---- View -------------------------------------------------------------------

  void togglePause() {
    pausedAt = paused ? null : live.store.now;
    revision++;
    notifyListeners();
  }

  /// Pan the paused view by [seconds] (negative = back in time).
  void pan(double seconds) {
    if (!paused) pausedAt = live.store.now;
    pausedAt = (pausedAt! + seconds).clamp(0, live.store.now).toDouble();
    revision++;
    notifyListeners();
  }

  void setCursor(double? t, [int? slot]) {
    cursorSlot = slot;
    cursor.value = t;
  }

  void toggleSyncCursor() {
    syncCursor = !syncCursor;
    notifyListeners();
  }

  // ---- Layouts -----------------------------------------------------------------

  void selectLayout(int index) {
    _current = index.clamp(0, layouts.length - 1);
    maximized = null;
    _changed();
  }

  void newLayout(String name) {
    layouts.add(DashboardLayout(name: name, columns: 2, rows: 2));
    selectLayout(layouts.length - 1);
  }

  void duplicateLayout(String name) {
    layouts.add(layout.copy(name: name, newIds: true));
    selectLayout(layouts.length - 1);
  }

  void renameLayout(String name) {
    layout.name = name;
    _changed();
  }

  void deleteLayout() {
    if (layouts.length <= 1) return;
    layouts.removeAt(_current);
    selectLayout(_current - 1);
  }

  /// Adds the built-in presets again (existing layouts are kept).
  void restorePresets() {
    layouts.addAll(presetLayouts());
    _changed();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    cursor.dispose();
    super.dispose();
  }
}
