/// Aggregated figures backing the admin Analysis screen for a given
/// reporting period ('Today', '7 Days', '30 Days', 'Custom').
class AnalyticsSummary {
  final int totalIncidents;
  final int newIncidentsThisPeriod;
  final int resolvedIncidents;
  final double resolutionRate;
  final List<double> leakIncidentCounts;
  final List<double> averagePressureTrend;

  const AnalyticsSummary({
    required this.totalIncidents,
    required this.newIncidentsThisPeriod,
    required this.resolvedIncidents,
    required this.resolutionRate,
    required this.leakIncidentCounts,
    required this.averagePressureTrend,
  });
}