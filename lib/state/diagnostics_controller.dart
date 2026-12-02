import 'package:flutter/foundation.dart';
import 'package:obd_core/obd_core.dart';

import 'connection_controller.dart';

/// Result of one diagnostic read, with loading and error state.
class Section<T> {
  T? data;
  bool loading = false;
  String? error;
  DateTime? updated;

  void reset() {
    data = null;
    loading = false;
    error = null;
    updated = null;
  }
}

/// Runs the OBD services (status, DTCs, readiness, vehicle info) for the
/// connected vehicle and keeps the latest results.
class DiagnosticsController extends ChangeNotifier {
  DiagnosticsController(this.connection) {
    connection.addListener(_onConnectionChanged);
  }

  final ConnectionController connection;
  ObdClient? _client;

  final status = Section<VehicleStatus>();
  final dtcs = Section<DtcReport>();
  final freezeFrames = Section<List<FreezeFrame>>();
  final info = Section<VehicleInfo>();
  bool clearing = false;

  bool get available => _client != null;

  /// OBD client for the current connection, shared with live data.
  ObdClient? get client => _client;

  void _onConnectionChanged() {
    final elm = connection.elm;
    final adapter = connection.info;
    if (connection.isConnected && elm != null && adapter != null) {
      if (_client == null || !identical(_client!.elm, elm)) {
        _client = ObdClient(elm, adapter);
        for (final s in [status, dtcs, freezeFrames, info]) {
          s.reset();
        }
        notifyListeners();
        if (adapter.vehicleResponded) {
          refreshOverview().then((_) => refreshInfo());
        }
      }
    } else if (_client != null) {
      _client = null;
      notifyListeners();
    }
  }

  /// What the Status page shows on connect: status plus trouble codes.
  Future<void> refreshOverview() async {
    await refreshStatus();
    await refreshDtcs();
  }

  Future<void> refreshStatus() => _run(status, (c) => c.readStatus());

  Future<void> refreshDtcs() async {
    await _run(dtcs, (c) => c.readDtcs());
    await _run(freezeFrames, (c) => c.readFreezeFrames());
  }

  Future<void> refreshInfo() => _run(info, (c) => c.readVehicleInfo());

  /// Mode 04. Returns null on success, otherwise the reason it failed.
  Future<String?> clearDtcs() async {
    final c = _client;
    if (c == null) return 'Not connected';
    clearing = true;
    notifyListeners();
    try {
      final ecus = await c.clearDtcs();
      connection.log.add(TrafficEntry(
          TrafficKind.info, 'Codes cleared by ${ecus.map(ecuDisplayName).join(', ')}'));
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      clearing = false;
      notifyListeners();
      await refreshOverview();
    }
  }

  Future<void> _run<T>(Section<T> section, Future<T> Function(ObdClient) read) async {
    final c = _client;
    if (c == null || section.loading) return;
    section
      ..loading = true
      ..error = null;
    notifyListeners();
    try {
      section
        ..data = await read(c)
        ..updated = DateTime.now();
    } catch (e) {
      section.error = e.toString();
    } finally {
      section.loading = false;
      if (identical(c, _client)) notifyListeners();
    }
  }

  @override
  void dispose() {
    connection.removeListener(_onConnectionChanged);
    super.dispose();
  }
}
