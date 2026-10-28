import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';
import '../core/detection/detection_config.dart';
import '../features/auth/auth_service.dart';
import '../models/detection_settings.dart';
import '../models/sensing_schedule.dart';
import '../models/threshold_config.dart';

class ConfigException implements Exception {
  final String code;
  final String message;

  const ConfigException(this.code, this.message);

  @override
  String toString() => 'ConfigException($code): $message';
}

/// What a save stored.
enum ConfigSaveOutcome {
  /// Schedule, thresholds and detection settings were all saved.
  complete,

  /// Schedule and thresholds were saved; the published security rules
  /// rejected the `detection` map (the updated rules are not deployed).
  detectionRejected,
}

class ConfigService {
  ConfigService._internal();

  static final ConfigService instance = ConfigService._internal();

  factory ConfigService() => instance;

  CollectionReference<Map<String, dynamic>> get _configs =>
      FirebaseFirestore.instance.collection('configs');

  String get currentHouseholdId =>
      AuthService.instance.currentUser?.householdId ??
      AppConstants.defaultHouseholdId;

  /// Combines the saved schedule, thresholds and detection settings into
  /// the classifier's configuration. Invalid parts fall back to defaults
  /// and are listed in [DetectionConfig.warnings].
  static DetectionConfig detectionConfigFrom(
    String householdId,
    Map<String, dynamic> row,
  ) {
    final schedule = SensingSchedule.fromDocument(householdId, row);
    final thresholds = ThresholdConfig.fromDocument(householdId, row);
    final detection = DetectionSettings.fromDocument(row);
    final warnings = <String>[
      ?detection.warning,
      if (thresholds.validate() case final problem?)
        'Saved thresholds are invalid ($problem); defaults are used.',
    ];
    return DetectionConfig(
      thresholds: thresholds.validate() == null
          ? thresholds
          : ThresholdConfig.defaults(householdId),
      settings: detection.settings,
      inactiveHoursEnabled:
          schedule.isEnabled &&
          schedule.inactiveStartMinute != schedule.inactiveEndMinute,
      inactiveStartMinute: schedule.inactiveStartMinute,
      inactiveEndMinute: schedule.inactiveEndMinute,
      inactiveSensitivity:
          schedule.boostMultiplier.isFinite && schedule.boostMultiplier >= 1
          ? schedule.boostMultiplier
          : 1.0,
      warnings: warnings,
    );
  }

  /// Live configuration for the classifier. Emits defaults when no
  /// document exists.
  Stream<DetectionConfig> watchDetectionConfig(String householdId) {
    try {
      return _configs
          .doc(householdId)
          .snapshots()
          .map(
            (snapshot) => detectionConfigFrom(
              householdId,
              snapshot.data() ?? <String, dynamic>{},
            ),
          );
    } catch (error) {
      return Stream.error(error);
    }
  }

  Future<SensingSchedule> loadSchedule(String householdId) async {
    try {
      final snapshot = await _configs.doc(householdId).get();
      final row = snapshot.data();

      return row == null
          ? SensingSchedule.defaults(householdId)
          : SensingSchedule.fromDocument(householdId, row);
    } on FirebaseException catch (error) {
      throw ConfigException(
        'load-failed',
        error.message ?? 'Could not load the saved configuration.',
      );
    }
  }

  Future<void> saveSchedule(SensingSchedule schedule) async {
    AuthService.instance.requireAdmin();
    try {
      await _configs.doc(schedule.householdId).set({
        ...schedule.toDocument(),
        'updated_at': FieldValue.serverTimestamp(),
        'updated_by': AuthService.instance.currentUser?.id,
      }, SetOptions(merge: true));
    } on FirebaseException catch (error) {
      throw ConfigException(
        'save-failed',
        error.message ?? 'Could not save this configuration.',
      );
    }
  }

  Future<
    ({
      SensingSchedule schedule,
      ThresholdConfig thresholds,
      DetectionSettings detection,
      String? detectionWarning,
    })
  >
  loadConfiguration(String householdId) async {
    try {
      final row =
          (await _configs.doc(householdId).get()).data() ?? <String, dynamic>{};
      final detection = DetectionSettings.fromDocument(row);
      return (
        schedule: SensingSchedule.fromDocument(householdId, row),
        thresholds: ThresholdConfig.fromDocument(householdId, row),
        detection: detection.settings,
        detectionWarning: detection.warning,
      );
    } on FirebaseException catch (error) {
      throw ConfigException(
        'load-failed',
        error.message ?? 'Could not load configuration.',
      );
    }
  }

  /// Saves in two writes. The schedule and legacy thresholds use fields the
  /// published security rules already accept. The `detection` map needs the
  /// updated `firestore.rules`; if the published rules reject it, the first
  /// write stands and [ConfigSaveOutcome.detectionRejected] is returned.
  Future<ConfigSaveOutcome> saveConfiguration(
    SensingSchedule schedule,
    ThresholdConfig thresholds, {
    DetectionSettings? detection,
  }) async {
    AuthService.instance.requireAdmin();
    final problem = thresholds.validate() ?? detection?.validate();
    if (problem != null) throw ConfigException('invalid-thresholds', problem);
    if (schedule.householdId != thresholds.householdId ||
        !schedule.boostMultiplier.isFinite ||
        schedule.boostMultiplier < 1) {
      throw const ConfigException(
        'invalid-config',
        'Check the household and sensitivity multiplier.',
      );
    }
    if (schedule.isEnabled && schedule.inactiveStart == schedule.inactiveEnd) {
      throw const ConfigException(
        'invalid-schedule',
        'Start and end times must be different.',
      );
    }
    final ref = _configs.doc(schedule.householdId);
    final stamp = {
      'updated_at': FieldValue.serverTimestamp(),
      'updated_by': AuthService.instance.currentUser!.id,
    };
    try {
      await ref.set({
        ...schedule.toDocument(),
        'alert_thresholds': thresholds.toDocument(),
        ...stamp,
      }, SetOptions(merge: true));
    } on FirebaseException catch (error) {
      throw ConfigException(
        'save-failed',
        error.message ?? 'Could not save configuration.',
      );
    }
    if (detection == null) return ConfigSaveOutcome.complete;
    try {
      await ref.set({
        DetectionSettings.documentKey: detection.toDocument(),
        ...stamp,
      }, SetOptions(merge: true));
      return ConfigSaveOutcome.complete;
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        return ConfigSaveOutcome.detectionRejected;
      }
      throw ConfigException(
        'save-failed',
        error.message ?? 'Could not save the detection settings.',
      );
    }
  }
}
