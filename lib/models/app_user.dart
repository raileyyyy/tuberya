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

  const AppUser({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    required this.role,
    required this.requestedRole,
    required this.status,
    this.householdId,
  });

  bool get isAdmin => role == AppConstants.roleAdmin;
  bool get isResident => role == AppConstants.roleResident;

  bool get isApproved => status == AppConstants.statusApproved;
  bool get isPending => status == AppConstants.statusPending;
  bool get isRejected => status == AppConstants.statusRejected;
  bool get isDisabled => status == AppConstants.statusDisabled;

  bool get wantsAdmin => requestedRole == AppConstants.roleAdmin && !isAdmin;

  String get displayIdentifier => email ?? phone ?? '—';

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
    );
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
    );
  }
}
