import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/leak_alert.dart';

/// Builds the PDF handed to the Reports Module's export/print action.
class ReportGenerator {
  ReportGenerator._();

  static Future<Uint8List> buildAlertHistoryReport({
    required String householdName,
    required List<LeakAlert> alerts,
  }) async {
    final doc = pw.Document();
    final dateFormat = DateFormat('MMM d, yyyy • hh:mm a');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Text('TuBerya — Leak Alert Report', style: const pw.TextStyle(fontSize: 20)),
          ),
          pw.Text(householdName, style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
          pw.Text('Generated ${dateFormat.format(DateTime.now())}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
          pw.SizedBox(height: 16),
          if (alerts.isEmpty)
            pw.Text('No alerts recorded.')
          else
            pw.TableHelper.fromTextArray(
              headers: ['Triggered', 'Segment', 'Severity', 'Status', 'Explanation'],
              data: alerts
                  .map((alert) => [
                        dateFormat.format(alert.triggeredAt),
                        alert.segmentLabel,
                        alert.severity,
                        alert.status,
                        alert.explanation,
                      ])
                  .toList(),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
              cellAlignment: pw.Alignment.centerLeft,
            ),
        ],
      ),
    );

    return doc.save();
  }
}
