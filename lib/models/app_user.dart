import '../core/constants/app_constants.dart';

/// The authenticated account. Named AppUser (not User) to avoid clashing
/// with the auth SDK's own user type once the backend is wired up.
class AppUser {
  final String id;
  final String name;
  final String email;
  final String role;
  final String? householdId;

  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.householdId,
  });

  bool get isAdmin => role == AppConstants.roleAdmin;
  bool get isResident => role == AppConstants.roleResident;

  AppUser copyWith({
    String? id,
    String? name,
    String? email,
    String? role,
    String? householdId,
  }) {
    return AppUser(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      householdId: householdId ?? this.householdId,
    );
  }
}
