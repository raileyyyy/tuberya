import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';

class AppUser {
  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String role;
  final String requestedRole;
  final String status;
  final String? householdId;
  final DateTime? createdAt;

  const AppUser({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    required this.role,
    required this.requestedRole,
    required this.status,
    this.householdId,
    this.createdAt,
  });

  bool get isAdmin => role == AppConstants.roleAdmin;
  bool get isResident => role == AppConstants.roleResident;

  bool get isApproved => status == AppConstants.statusApproved;
  bool get isPending => status == AppConstants.statusPending;
  bool get isRejected => status == AppConstants.statusRejected;
  bool get isDisabled => status == AppConstants.statusDisabled;

  bool get wantsAdmin => requestedRole == AppConstants.roleAdmin && !isAdmin;

  String get displayIdentifier => email ?? phone ?? '—';

  int? get daysActive {
    final createdAt = this.createdAt;
    if (createdAt == null) return null;
    return DateTime.now().difference(createdAt).inDays;
  }

  factory AppUser.fromProfile(String id, Map<String, dynamic> row) {
    return AppUser(
      id: id,
      name: row['name'] as String? ?? '',
      email: row['email'] as String?,
      phone: row['phone'] as String?,
      role: row['role'] as String? ?? AppConstants.roleResident,
      requestedRole:
          row['requested_role'] as String? ?? AppConstants.roleResident,
      status: row['status'] as String? ?? AppConstants.statusPending,
      householdId: row['household_id'] as String?,
      createdAt: _asDateTime(row['created_at']),
    );
  }

  static DateTime? _asDateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  AppUser copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? role,
    String? requestedRole,
    String? status,
    String? householdId,
    DateTime? createdAt,
  }) {
    return AppUser(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      requestedRole: requestedRole ?? this.requestedRole,
      status: status ?? this.status,
      householdId: householdId ?? this.householdId,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
