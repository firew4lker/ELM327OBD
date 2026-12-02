import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:obd_core/obd_core.dart';

import '../platform/file_actions.dart';
import 'connection_controller.dart';
import 'diagnostics_controller.dart';
import 'live_controller.dart';

/// A recording file as listed on the Logs page.
class RecordingEntry {
  RecordingEntry({
    required this.file,
    required this.bytes,
    required this.modified,
    this.started,
    this.duration = 0,
    this.samples = 0,
    this.pids = const {},
    this.vin,
    this.adapter,
    this.error,
  });

  final File file;
  final int bytes;
  final DateTime modified;
  final DateTime? started;
  final double duration;
  final int samples;
  final Set<int> pids;
  final String? vin;
  final String? adapter;

  /// Set when the file could not be read.
  final String? error;

  String get name => file.uri.pathSegments.last;
}

/// Recording live data to CSV, listing/deleting/sharing recordings, and
/// starting replays.
class RecordingsController extends ChangeNotifier {
  RecordingsController(this.live, this.diag, this.connection);

  final LiveController live;
  final DiagnosticsController diag;
  final ConnectionController connection;

  /// Override for tests; otherwise the platform's documents folder.
  Directory? folderOverride;

  List<RecordingEntry> entries = [];
  bool loading = false;

  /// Why the folder could not be listed, if it couldn't.
  String? error;
  Directory? folder;

  RecordingWriter? _writer;
  Timer? _ticker;

  bool get recording => _writer != null;
  RecordingWriter? get writer => _writer;

  Future<Directory> _folder() async => folder ??= folderOverride ?? await appFolder('recordings');

  Future<void> refresh() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final dir = await _folder();
      final files = (await dir.list().toList())
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.csv'))
          .toList();
      final list = <RecordingEntry>[];
      for (final f in files) {
        final stat = await f.stat();
        try {
          final rec = await RecordingFormat.load(f);
          list.add(RecordingEntry(
            file: f,
            bytes: stat.size,
            modified: stat.modified,
            started: rec.startedAt,
            duration: rec.duration,
            samples: rec.samples.length,
            pids: rec.pids,
            vin: rec.meta['vin'],
            adapter: rec.meta['adapter'],
          ));
        } catch (e) {
          list.add(RecordingEntry(file: f, bytes: stat.size, modified: stat.modified, error: e.toString()));
        }
      }
      list.sort((a, b) => (b.started ?? b.modified).compareTo(a.started ?? a.modified));
      entries = list;
    } catch (e) {
      error = 'Cannot read the recordings folder: $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Starts recording everything that is polled. Starts polling if needed.
  /// Returns an error message, or null on success.
  Future<String?> startRecording() async {
    if (recording) return null;
    if (live.replaying) return 'Stop the replay first';
    if (!live.connected) return 'Connect to a vehicle first';
    if (!live.polling) live.start();

    final info = connection.info;
    final vin = diag.info.data?.vin;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final dir = await _folder();
    final file = File('${dir.path}${Platform.pathSeparator}drive-$stamp${vin == null ? '' : '-$vin'}.csv');

    _writer = await RecordingWriter.create(file, t0: live.store.now, meta: {
      if (vin != null) 'vin': vin,
      if (info != null) 'adapter': info.identity,
      if (info?.protocolDescription != null) 'protocol': info!.protocolDescription!,
      'connection': connection.settings.kind.label,
    });
    live.store.listeners.add(_writer!.add);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    notifyListeners();
    return null;
  }

  Future<void> stopRecording() async {
    final w = _writer;
    if (w == null) return;
    _writer = null;
    _ticker?.cancel();
    _ticker = null;
    live.store.listeners.remove(w.add);
    await w.close();
    notifyListeners();
    await refresh();
  }

  Future<void> delete(RecordingEntry e) async {
    if (await e.file.exists()) await e.file.delete();
    await refresh();
  }

  /// Loads [e] and replays it on the Live and Dashboard pages.
  Future<String?> replay(RecordingEntry e) async {
    if (recording) return 'Stop recording first';
    try {
      final rec = await RecordingFormat.load(e.file);
      if (rec.samples.isEmpty) return 'This recording has no data';
      await live.startReplay(rec, e.name);
      return null;
    } catch (err) {
      return 'Cannot read ${e.name}: $err';
    }
  }

  Future<void> share(RecordingEntry e) =>
      shareFile(e.file.path, subject: 'OBD recording ${e.name}', mimeType: 'text/csv');

  Future<void> openFolder() async => openWithSystem((await _folder()).path);

  @override
  void dispose() {
    _ticker?.cancel();
    final w = _writer;
    if (w != null) {
      live.store.listeners.remove(w.add);
      w.close();
    }
    super.dispose();
  }
}
