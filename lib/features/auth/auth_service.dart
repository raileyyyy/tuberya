import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../models/app_user.dart';
import '../../routes/app_routes.dart';
import '../../services/mock_data_service.dart';

class AuthException implements Exception {
  final String code;
  final String message;

  const AuthException(this.code, this.message);
}

/// Mock authentication for front-end development.
///
/// Accounts only live in memory (reset on cold start) while the session
/// itself (which user id is logged in) persists via SharedPreferences, so
/// the splash-screen routing flow can be built and tested end-to-end before
/// Supabase Auth is wired in as the real backend.
class AuthService {
  AuthService._internal();

  static final AuthService instance = AuthService._internal();

  factory AuthService() => instance;

  static const String _sessionUserIdKey = 'session_user_id';

  final Map<String, _MockAccount> _accountsByEmail = {};
  final StreamController<AppUser?> _authStateController = StreamController<AppUser?>.broadcast();

  AppUser? _currentUser;
  AppUser? get currentUser => _currentUser;

  Stream<AppUser?> authStateChanges() => _authStateController.stream;

  String routeForRole(String role) {
    return role == AppConstants.roleAdmin ? AppRoutes.adminDashboard : AppRoutes.residentHome;
  }

  Future<bool> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString(_sessionUserIdKey);
    if (userId == null) {
      return false;
    }

    final account = _accountsByEmail.values.where((a) => a.user.id == userId).firstOrNull;
    if (account == null) {
      // Session pointed at an account that no longer exists in this
      // in-memory run (e.g. after a cold restart) — seed a fallback so the
      // UI can still be exercised without forcing a re-login every time.
      _currentUser = _fallbackUserFor(userId);
    } else {
      _currentUser = account.user;
    }

    _authStateController.add(_currentUser);
    return true;
  }

  Future<AppUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));

    final normalizedEmail = email.trim().toLowerCase();
    final account = _accountsByEmail[normalizedEmail];
    if (account == null || account.password != password) {
      throw const AuthException('invalid-credential', 'Invalid email or password.');
    }

    _currentUser = account.user;
    await _persistSession(account.user.id);
    _authStateController.add(_currentUser);
    return account.user;
  }

  Future<AppUser> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
    required String role,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));

    final normalizedEmail = email.trim().toLowerCase();
    if (_accountsByEmail.containsKey(normalizedEmail)) {
      throw const AuthException('email-already-in-use', 'An account already exists for this email address.');
    }

    if (role != AppConstants.roleResident && role != AppConstants.roleAdmin) {
      throw const AuthException('invalid-role', 'Please select either Resident or Admin.');
    }

    final user = AppUser(
      id: 'user-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      email: normalizedEmail,
      role: role,
      householdId: MockDataService.defaultHouseholdId,
    );

    _accountsByEmail[normalizedEmail] = _MockAccount(user: user, password: password);
    _currentUser = user;
    await _persistSession(user.id);
    _authStateController.add(_currentUser);
    return user;
  }

  Future<void> signOut() async {
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionUserIdKey);
    _authStateController.add(null);
  }

  Future<void> _persistSession(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionUserIdKey, userId);
  }

  AppUser _fallbackUserFor(String userId) {
    return AppUser(
      id: userId,
      name: 'Resident',
      email: 'resident@tuberya.app',
      role: AppConstants.roleResident,
      householdId: MockDataService.defaultHouseholdId,
    );
  }

  static String getLoginErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'invalid-credential':
        return 'Invalid email or password.';
      default:
        return 'Sign in failed. Please try again.';
    }
  }

  static String getRegisterErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'email-already-in-use':
        return 'An account already exists for this email address.';
      case 'invalid-role':
        return 'Please select either Resident or Admin.';
      default:
        return 'Registration failed. Please try again.';
    }
  }
}

class _MockAccount {
  final AppUser user;
  final String password;

  const _MockAccount({required this.user, required this.password});
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
