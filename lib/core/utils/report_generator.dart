import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/leak_alert.dart';
import '../../models/report_entry.dart';
import '../constants/app_constants.dart';
import '../constants/sensor_thresholds.dart';

/// One labelled line of the incident report template.
typedef ReportField = ({String label, String value});

/// Totals shown in the report's summary row.
typedef IncidentSummary = ({
  int total,
  int sensorAlerts,
  int residentReports,
  int resolved,
  int open,
  Duration? averageResolution,
});

/// The fonts and logo the report is drawn with.
typedef ReportAssets = ({pw.ThemeData theme, pw.ImageProvider logo});

/// One incident in the report — a sensor alert or a resident report — laid
/// out in the template's fields.
class ReportItem {
  /// A sensor alert, rather than a resident report.
  final bool isSensorAlert;
  final DateTime detectedAt;
  final String location;
  final String statusLabel;
  final bool isResolved;
  final bool isLeak;
  final Duration? resolveTime;
  final List<ReportField> fields;

  const ReportItem({
    required this.isSensorAlert,
    required this.detectedAt,
    required this.location,
    required this.statusLabel,
    required this.isResolved,
    required this.isLeak,
    required this.resolveTime,
    required this.fields,
    this.isSimulated = false,
  });

  /// Simulated incidents are generated data, never measurements.
  final bool isSimulated;

  String get source => !isSensorAlert
      ? 'Resident report'
      : isSimulated
      ? 'SIMULATED incident'
      : 'Sensor alert';
}

/// Builds the incident report behind the Reports Module's export/print
/// action.
///
/// The admin picks the sensor alerts and resident reports to include. The
/// template is fixed: the period they span, a summary, then every incident
/// with the same fields in the same order — source, type, location,
/// detection time, readings, description, action and resolution — so every
/// exported report reads alike.
class ReportGenerator {
  ReportGenerator._();

  static final DateFormat _date = DateFormat('MMM d, yyyy');
  static final DateFormat _dateTime = DateFormat(AppConstants.dateTimeFormat);
  static final DateFormat _fileDate = DateFormat('yyyy-MM-dd');

  static const PdfColor _accent = PdfColor.fromInt(0xFF1D4ED8);
  static const PdfColor _leak = PdfColor.fromInt(0xFFDC2626);
  static const PdfColor _suspect = PdfColor.fromInt(0xFFD97706);

  static const List<String> fieldLabels = [
    'Source',
    'Type',
    'Location',
    'Detection time',
    'Readings at detection',
    'Description',
    'Recommended action',
    'Resolution',
  ];

  /// Poppins (which, unlike the PDF's built-in fonts, has "²" and "—") and
  /// the TuBerya mark, from the app bundle.
  static Future<ReportAssets> loadAssets() async {
    final regular = await rootBundle.load('assets/fonts/Poppins-Regular.ttf');
    final bold = await rootBundle.load('assets/fonts/Poppins-SemiBold.ttf');
    final logo = await rootBundle.load('assets/branding/tuberya-mark.png');
    return (
      theme: pw.ThemeData.withFont(
        base: pw.Font.ttf(regular),
        bold: pw.Font.ttf(bold),
      ),
      logo: pw.MemoryImage(logo.buffer.asUint8List()),
    );
  }

  /// The selected [alerts] and [reports] as report items, oldest first.
  /// [names] maps user ids to display names.
  static List<ReportItem> items({
    Iterable<LeakAlert> alerts = const [],
    Iterable<ReportEntry> reports = const [],
    Map<String, String> names = const {},
  }) {
    return [
      for (final alert in alerts) alertItem(alert, names: names),
      for (final report in reports) residentReportItem(report, names: names),
    ]..sort((a, b) => a.detectedAt.compareTo(b.detectedAt));
  }

  static ReportItem alertItem(
    LeakAlert alert, {
    Map<String, String> names = const {},
  }) {
    final resolvedAt = alert.resolvedAt;
    return ReportItem(
      isSensorAlert: true,
      isSimulated: alert.isSimulated,
      detectedAt: alert.triggeredAt,
      location: alert.segmentLabel,
      statusLabel: alert.isResolved ? 'RESOLVED' : 'ACTIVE',
      isResolved: alert.isResolved,
      isLeak: alert.isLeakDetected,
      resolveTime: alert.isResolved && resolvedAt != null
          ? resolvedAt.difference(alert.triggeredAt)
          : null,
      fields: _fields(
        source: sourceText(alert),
        type: alert.isLeakDetected ? 'Leak detected' : 'Suspect condition',
        location: alert.locationDescription,
        detectedAt: alert.triggeredAt,
        readings: readingsText(alert.readings),
        description: descriptionText(alert),
        action: alert.suggestedAction,
        resolution: resolutionText(alert, names: names),
      ),
    );
  }

  static ReportItem residentReportItem(
    ReportEntry report, {
    Map<String, String> names = const {},
  }) {
    final isResolved = report.status == ReportEntry.statusResolved;
    final updatedAt = report.updatedAt;
    final reporter = _personName(report.reportedBy, names);
    return ReportItem(
      isSensorAlert: false,
      detectedAt: report.submittedAt,
      location: report.location,
      statusLabel: switch (report.status) {
        ReportEntry.statusResolved => 'RESOLVED',
        ReportEntry.statusInProgress => 'IN PROGRESS',
        _ => 'PENDING',
      },
      isResolved: isResolved,
      isLeak: report.type == ReportType.leak,
      resolveTime: isResolved && updatedAt != null
          ? updatedAt.difference(report.submittedAt)
          : null,
      fields: _fields(
        source: reporter == null
            ? 'Resident report'
            : 'Resident report, submitted by $reporter',
        type: report.typeLabel,
        location: report.location,
        detectedAt: report.submittedAt,
        readings: 'None — reported by a resident, not by the sensors',
        description: report.description,
        action: '',
        resolution: residentResolutionText(report, names: names),
      ),
    );
  }

  /// The template's fields, always in [fieldLabels] order.
  static List<ReportField> _fields({
    required String source,
    required String type,
    required String location,
    required DateTime detectedAt,
    required String readings,
    required String description,
    required String action,
    required String resolution,
  }) {
    final values = [
      source,
      type,
      _orNotRecorded(location),
      _dateTime.format(detectedAt),
      readings,
      _orNotRecorded(description),
      _orNotRecorded(action),
      resolution,
    ];
    return [
      for (var i = 0; i < fieldLabels.length; i++)
        (label: fieldLabels[i], value: values[i]),
    ];
  }

  /// The dates the items span, e.g. "Oct 5, 2026 – Oct 23, 2026", or a
  /// single date when they all fall on one day.
  static String periodLabel(List<ReportItem> items) {
    if (items.isEmpty) return 'No incidents selected';
    final first = _date.format(items.first.detectedAt);
    final last = _date.format(items.last.detectedAt);
    return first == last ? first : '$first – $last';
  }

  static String fileName(List<ReportItem> items) {
    if (items.isEmpty) return 'TuBerya-incident-report.pdf';
    final first = _fileDate.format(items.first.detectedAt);
    final last = _fileDate.format(items.last.detectedAt);
    return first == last
        ? 'TuBerya-incident-report_$first.pdf'
        : 'TuBerya-incident-report_${first}_to_$last.pdf';
  }

  static IncidentSummary summarize(List<ReportItem> items) {
    final resolveTimes = [
      for (final item in items)
        if (item.resolveTime != null) item.resolveTime!,
    ];
    final sensorAlerts = items.where((item) => item.isSensorAlert).length;
    final resolved = items.where((item) => item.isResolved).length;
    return (
      total: items.length,
      sensorAlerts: sensorAlerts,
      residentReports: items.length - sensorAlerts,
      resolved: resolved,
      open: items.length - resolved,
      averageResolution: resolveTimes.isEmpty
          ? null
          : resolveTimes.reduce((a, b) => a + b) ~/ resolveTimes.length,
    );
  }

  /// Who classified the record, from which data, under which settings.
  static String sourceText(LeakAlert alert) {
    final evidence = alert.evidence;
    final versions = evidence == null
        ? ''
        : '\nClassifier: ${evidence.algorithmVersion}; configuration '
              '${evidence.configVersion}';
    return switch ((alert.origin, alert.isSimulated)) {
      (AlertOrigin.server, _) =>
        'Sensor alert (server function record, automatic detection)',
      (AlertOrigin.device, false) =>
        'Sensor alert classified by the TuBerya app on one device from live '
            'telemetry (application classification, not independently '
            'verified)$versions',
      (AlertOrigin.device, true) =>
        'SIMULATED: app classification of generated telemetry; not a '
            'measurement$versions',
    };
  }

  /// The explanation plus, for device incidents, the evidence behind it.
  static String descriptionText(LeakAlert alert) {
    final evidence = alert.evidence;
    if (evidence == null) return alert.explanation;
    return [
      if (alert.explanation.trim().isNotEmpty) alert.explanation,
      ...evidence.reasons,
      if (evidence.missingEvidence.isNotEmpty)
        'Not evaluated: ${evidence.missingEvidence.join(' ')}',
      if (evidence.diagnostics.isNotEmpty)
        'Check: ${evidence.diagnostics.join(' ')}',
      if (alert.escalatedAt != null)
        'Escalated to Leak Detected: ${_dateTime.format(alert.escalatedAt!)}',
      if (alert.lastObservedAt != null)
        'Last observed: ${_dateTime.format(alert.lastObservedAt!)}',
    ].join('\n');
  }

  static String readingsText(AlertReadings? readings) {
    if (readings == null) return 'Not recorded';
    String reading(double? value, String unit) =>
        value == null ? 'not reported' : '${value.toStringAsFixed(2)} $unit';
    final difference = readings.flowDifferenceLpm;
    return [
      'Inlet flow: ${reading(readings.flowInLpm, 'L/min')}',
      'Outlet flow: ${reading(readings.flowOutLpm, 'L/min')}',
      'Flow difference (inlet − outlet): '
          '${difference == null ? 'not available' : '${difference >= 0 ? '+' : '−'}${difference.abs().toStringAsFixed(2)} L/min'}',
      if (readings.flowBasis != null) 'Flow basis: ${readings.flowBasis}',
      'Pressure: ${reading(readings.pressurePsi, 'PSI')}',
      'Vibration RMS, Sensor A: '
          '${reading(readings.vibrationARms, SensorThresholds.vibrationUnit)}',
      'Vibration RMS, Sensor B: '
          '${reading(readings.vibrationBRms, SensorThresholds.vibrationUnit)}',
      if (readings.observedAt != null)
        'Frame time: ${_dateTime.format(readings.observedAt!)}',
    ].join('\n');
  }

  static String resolutionText(
    LeakAlert alert, {
    Map<String, String> names = const {},
  }) {
    if (!alert.isResolved) return 'Unresolved — still active';
    return _resolvedLines(
      by: _personName(alert.resolvedBy, names),
      at: alert.resolvedAt,
      since: alert.triggeredAt,
    );
  }

  static String residentResolutionText(
    ReportEntry report, {
    Map<String, String> names = const {},
  }) {
    final by = _personName(report.updatedBy, names);
    final updatedAt = report.updatedAt;
    switch (report.status) {
      case ReportEntry.statusResolved:
        return _resolvedLines(by: by, at: updatedAt, since: report.submittedAt);
      case ReportEntry.statusInProgress:
        return [
          'In progress',
          if (by != null) 'Updated by: $by',
          if (updatedAt != null) 'Last updated: ${_dateTime.format(updatedAt)}',
        ].join('\n');
      default:
        return 'Pending — not yet acted on';
    }
  }

  static String _resolvedLines({
    required String? by,
    required DateTime? at,
    required DateTime since,
  }) {
    return [
      'Resolved',
      if (by != null) 'By: $by',
      if (at != null) ...[
        'On: ${_dateTime.format(at)}',
        'Time to resolve: ${formatDuration(at.difference(since))}',
      ],
    ].join('\n');
  }

  static String? _personName(String? userId, Map<String, String> names) {
    if (userId == null) return null;
    if (userId == 'system') return 'System';
    return names[userId] ?? userId;
  }

  /// e.g. "2d 3h", "4h 05m", "12m"; under a minute reads "under 1m".
  static String formatDuration(Duration duration) {
    if (duration < const Duration(minutes: 1)) return 'under 1m';
    final hours = duration.inHours.remainder(24);
    final minutes = duration.inMinutes.remainder(60);
    if (duration.inDays > 0) return '${duration.inDays}d ${hours}h';
    if (duration.inHours > 0) {
      return '${duration.inHours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    return '${minutes}m';
  }

  /// The report for exactly [items], which [items] builds oldest first.
  static Future<Uint8List> buildIncidentReport({
    required List<ReportItem> items,
    required String preparedBy,
    DateTime? generatedAt,
    ReportAssets? assets,
  }) async {
    final summary = summarize(items);
    final locations = {for (final item in items) item.location}.toList()
      ..sort();
    final generated = generatedAt ?? DateTime.now();
    final period = periodLabel(items);

    final doc = pw.Document(
      title: 'TuBerya Leak Incident Report ($period)',
      author: preparedBy,
    );

    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          theme: assets?.theme,
        ),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox()
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 12),
                child: pw.Text(
                  'TuBerya Leak Incident Report · $period',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey600,
                  ),
                ),
              ),
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 12),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Generated ${_dateTime.format(generated)}',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
        build: (context) => [
          _titleBlock(assets?.logo),
          pw.SizedBox(height: 16),
          _fieldTable([
            (label: 'Reporting period', value: period),
            (
              label: 'Locations involved',
              value: locations.isEmpty ? 'None' : locations.join('\n'),
            ),
            (label: 'Prepared by', value: preparedBy),
            (label: 'Date generated', value: _dateTime.format(generated)),
          ]),
          pw.SizedBox(height: 20),
          _sectionTitle('Summary'),
          _summaryRow(summary),
          pw.SizedBox(height: 20),
          _sectionTitle('Incident details'),
          if (items.isEmpty)
            pw.Text(
              'No incidents were selected for this report.',
              style: const pw.TextStyle(fontSize: 10),
            )
          else
            for (var i = 0; i < items.length; i++) ...[
              _incidentHeading(i + 1, items.length, items[i]),
              _fieldTable(items[i].fields),
              pw.SizedBox(height: 14),
            ],
          pw.SizedBox(height: 28),
          _signatures(preparedBy),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _titleBlock(pw.ImageProvider? logo) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _accent, width: 2)),
      ),
      child: pw.Row(
        children: [
          if (logo != null) ...[
            pw.Image(logo, width: 36, height: 36),
            pw.SizedBox(width: 12),
          ],
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Leak Incident Report',
                style: pw.TextStyle(
                  fontSize: 20,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'TuBerya Water Leak Monitoring System',
                style: const pw.TextStyle(
                  fontSize: 10,
                  color: PdfColors.grey700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _sectionTitle(String title) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Text(
        title.toUpperCase(),
        style: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: _accent,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  static pw.Widget _summaryRow(IncidentSummary summary) {
    final average = summary.averageResolution;
    final tiles = [
      ('Total incidents', '${summary.total}'),
      ('Sensor alerts', '${summary.sensorAlerts}'),
      ('Resident reports', '${summary.residentReports}'),
      ('Resolved', '${summary.resolved}'),
      ('Still open', '${summary.open}'),
      ('Avg. to resolve', average == null ? '—' : formatDuration(average)),
    ];
    return pw.Row(
      children: [
        for (var i = 0; i < tiles.length; i++)
          pw.Expanded(
            child: pw.Container(
              margin: pw.EdgeInsets.only(left: i == 0 ? 0 : 6),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    tiles[i].$2,
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    tiles[i].$1,
                    style: const pw.TextStyle(
                      fontSize: 7,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static pw.Widget _incidentHeading(int number, int count, ReportItem item) {
    final color = item.isLeak ? _leak : _suspect;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        border: pw.Border(left: pw.BorderSide(color: color, width: 3)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Incident $number of $count · ${item.source}',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            item.statusLabel,
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: item.isResolved ? PdfColors.green700 : color,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _fieldTable(List<ReportField> fields) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
      columnWidths: const {
        0: pw.FixedColumnWidth(130),
        1: pw.FlexColumnWidth(),
      },
      children: [
        for (final field in fields)
          pw.TableRow(
            // Stretches the shaded label cell to the value's height.
            verticalAlignment: pw.TableCellVerticalAlignment.full,
            children: [
              pw.Container(
                color: PdfColors.grey50,
                padding: const pw.EdgeInsets.all(6),
                child: pw.Text(
                  field.label,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.all(6),
                child: pw.Text(
                  field.value,
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _signatures(String preparedBy) {
    pw.Widget line(String role, String name) => pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(role, style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 28),
          pw.Container(
            width: double.infinity,
            height: 18,
            padding: const pw.EdgeInsets.only(top: 4),
            decoration: const pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(width: 0.7)),
            ),
            child: pw.Text(name, style: const pw.TextStyle(fontSize: 9)),
          ),
          pw.Text(
            'Signature over printed name',
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
          ),
        ],
      ),
    );

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        line('Prepared by:', preparedBy),
        pw.SizedBox(width: 48),
        line('Noted by:', ''),
      ],
    );
  }
}

String _orNotRecorded(String value) =>
    value.trim().isEmpty ? 'Not recorded' : value;
