import 'package:elm327obd/report/report_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obd_core/obd_core.dart';

void main() {
  test('report contains codes, readiness and VIN, escaped', () {
    final html = buildReportHtml(ReportData(
      generatedAt: DateTime(2026, 12, 2, 16, 40),
      status: VehicleStatus(ecus: [
        EcuMilStatus(ecu: '7E8', milOn: true, dtcCount: 1, readiness: ReadinessStatus.decode(0x07, 0x65, 0x04)),
      ]),
      dtcs: DtcReport(
        stored: [Dtc(code: 'P0301', kind: DtcKind.stored, ecu: '7E8')],
        pending: const [],
        permanent: const [],
      ),
      info: VehicleInfo(vin: '1HGCM82633A004352', ecuNames: {'7E8': 'ECM <Engine> & co'}),
    ));
    expect(html, startsWith('<!doctype html>'));
    expect(html, contains('P0301'));
    expect(html, contains('Cylinder 1 Misfire Detected'));
    expect(html, contains('Check engine light ON'));
    expect(html, contains('1HGCM82633A004352'));
    expect(html, contains('Honda'));
    expect(html, contains('Evaporative system'));
    expect(html, contains('ECM &lt;Engine&gt; &amp; co'));
    expect(html, isNot(contains('<Engine>')));
  });
}
