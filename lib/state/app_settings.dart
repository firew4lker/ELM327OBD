import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connection_controller.dart';

/// App-wide preferences that aren't tied to one page.
class AppSettings extends ChangeNotifier {
  AppSettings();

  /// Connect with the saved connection settings when the app starts.
  bool autoConnect = false;

  /// Phones: keep the screen on while connected (dashboard in the car).
  bool keepScreenOn = true;

  /// Poll up to 6 PIDs per request on CAN (off: one per request).
  bool batchPids = true;

  /// Use the response-count hint (`010C1`) for faster single-ECU replies.
  bool responseHint = true;

  static const _p = 'app.';
  bool loaded = false;

  static bool get isPhone => Platform.isAndroid || Platform.isIOS;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    autoConnect = p.getBool('${_p}autoConnect') ?? false;
    keepScreenOn = p.getBool('${_p}keepScreenOn') ?? true;
    batchPids = p.getBool('${_p}batchPids') ?? true;
    responseHint = p.getBool('${_p}responseHint') ?? true;
    loaded = true;
    notifyListeners();
  }

  Future<void> update({bool? autoConnect, bool? keepScreenOn, bool? batchPids, bool? responseHint}) async {
    this.autoConnect = autoConnect ?? this.autoConnect;
    this.keepScreenOn = keepScreenOn ?? this.keepScreenOn;
    this.batchPids = batchPids ?? this.batchPids;
    this.responseHint = responseHint ?? this.responseHint;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool('${_p}autoConnect', this.autoConnect);
    await p.setBool('${_p}keepScreenOn', this.keepScreenOn);
    await p.setBool('${_p}batchPids', this.batchPids);
    await p.setBool('${_p}responseHint', this.responseHint);
  }

  /// Keeps the phone screen on while [connection] is connected, if enabled.
  void bindWakelock(ConnectionController connection) {
    if (!isPhone) return;
    var on = false;
    void apply() {
      final want = keepScreenOn && connection.isConnected;
      if (want == on) return;
      on = want;
      WakelockPlus.toggle(enable: want).catchError((Object _) {});
    }

    connection.addListener(apply);
    addListener(apply);
  }
}
