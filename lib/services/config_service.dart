import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';
import '../features/auth/auth_service.dart';
import '../models/sensing_schedule.dart';
import '../models/threshold_config.dart';

class ConfigException implements Exception {
  final String code;
  final String message;

  const ConfigException(this.code, this.message);

  @override
  String toString() => 'ConfigException($code): $message';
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

  Future<({SensingSchedule schedule, ThresholdConfig thresholds})>
  loadConfiguration(String householdId) async {
    try {
      final row =
          (await _configs.doc(householdId).get()).data() ?? <String, dynamic>{};
      return (
        schedule: SensingSchedule.fromDocument(householdId, row),
        thresholds: ThresholdConfig.fromDocument(householdId, row),
      );
    } on FirebaseException catch (error) {
      throw ConfigException(
        'load-failed',
        error.message ?? 'Could not load configuration.',
      );
    }
  }

  Future<void> saveConfiguration(
    SensingSchedule schedule,
    ThresholdConfig thresholds,
  ) async {
    AuthService.instance.requireAdmin();
    final problem = thresholds.validate();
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
    try {
      await _configs.doc(schedule.householdId).set({
        ...schedule.toDocument(),
        'alert_thresholds': thresholds.toDocument(),
        'updated_at': FieldValue.serverTimestamp(),
        'updated_by': AuthService.instance.currentUser!.id,
      }, SetOptions(merge: true));
    } on FirebaseException catch (error) {
      throw ConfigException(
        'save-failed',
        error.message ?? 'Could not save configuration.',
      );
    }
  }
}
