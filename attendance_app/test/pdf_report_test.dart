import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hp_attendance/models/models.dart';
import 'package:hp_attendance/services/pdf_report_service.dart';

/// Builds the PDFs from real API responses (fixtures captured from the
/// Django server) to make sure layout never throws.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> fixture(String name) =>
      jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

  test('company report with employee pages', () async {
    final report = RangeReport.fromJson(fixture('report.json'));
    expect(report.rows, isNotEmpty);
    final bytes = await PdfReportService.company(report, includeEmployeePages: true);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    File('build/test_company.pdf').writeAsBytesSync(bytes);
  });

  test('employee report', () async {
    final report = EmployeeRangeReport.fromJson(fixture('employee.json'));
    final bytes = await PdfReportService.employee(report);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    File('build/test_employee.pdf').writeAsBytesSync(bytes);
  });
}
