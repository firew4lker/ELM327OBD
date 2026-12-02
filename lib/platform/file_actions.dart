import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Where the app keeps recordings and reports, visible to the user:
/// desktop: `~/Documents/ELM327 OBD/<sub>`; Android: the app's folder on shared
/// storage (`Android/data/<package>/files/<sub>`), reachable over USB.
Future<Directory> appFolder(String sub) async {
  Directory base;
  final debugDir = kDebugMode ? Platform.environment['ELM_DATA_DIR'] : null;
  if (debugDir != null && debugDir.isNotEmpty) {
    base = Directory(debugDir); // debug switch: keep test files elsewhere
  } else if (Platform.isAndroid) {
    base = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
  } else {
    base = Directory('${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}ELM327 OBD');
  }
  final dir = Directory('${base.path}${Platform.pathSeparator}$sub');
  await dir.create(recursive: true);
  return dir;
}

bool get isDesktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

/// Opens a file (or folder) with the system's default app. Desktop only.
Future<bool> openWithSystem(String path) async {
  try {
    final ProcessResult r;
    if (Platform.isLinux) {
      r = await Process.run('xdg-open', [path]);
    } else if (Platform.isMacOS) {
      r = await Process.run('open', [path]);
    } else if (Platform.isWindows) {
      r = await Process.run('explorer', [path]);
      return true; // explorer returns 1 even on success
    } else {
      return false;
    }
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Shares a file through the system share sheet (Android, macOS, Windows).
/// On Linux, which has no share sheet, the containing folder is opened.
Future<void> shareFile(String path, {String? subject, String? mimeType}) async {
  if (Platform.isLinux) {
    await openWithSystem(File(path).parent.path);
    return;
  }
  await SharePlus.instance.share(ShareParams(
    files: [XFile(path, mimeType: mimeType)],
    subject: subject,
  ));
}
