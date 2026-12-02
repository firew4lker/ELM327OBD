import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../platform/file_actions.dart';
import '../state/connection_controller.dart';
import '../state/diagnostics_controller.dart';
import 'report_html.dart';

/// Reads whatever is missing, writes the HTML report and opens it (desktop:
/// default browser; Android: share sheet).
Future<void> exportReport(BuildContext context, DiagnosticsController diag, ConnectionController conn) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!diag.available) {
    messenger.showSnackBar(const SnackBar(content: Text('Connect to a vehicle first')));
    return;
  }
  messenger.showSnackBar(const SnackBar(content: Text('Preparing report…'), duration: Duration(seconds: 2)));
  if (diag.status.data == null) await diag.refreshStatus();
  if (diag.dtcs.data == null) await diag.refreshDtcs();
  if (diag.info.data == null) await diag.refreshInfo();

  final now = DateTime.now();
  final html = buildReportHtml(ReportData(
    generatedAt: now,
    adapter: conn.info,
    status: diag.status.data,
    dtcs: diag.dtcs.data,
    freezeFrames: diag.freezeFrames.data ?? const [],
    info: diag.info.data,
  ));
  String two(int v) => v.toString().padLeft(2, '0');
  final vin = diag.info.data?.vin;
  final name = 'report-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}'
      '${vin == null ? '' : '-$vin'}.html';
  final dir = await appFolder('reports');
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsString(html);

  if (isDesktop) {
    final opened = await openWithSystem(file.path);
    messenger.showSnackBar(SnackBar(
      content: Text(opened
          ? 'Report saved and opened: ${file.path}. Use Print → Save as PDF for a PDF.'
          : 'Report saved: ${file.path}'),
      duration: const Duration(seconds: 6),
    ));
  } else {
    await shareFile(file.path, subject: 'OBD-II diagnostic report', mimeType: 'text/html');
  }
}
