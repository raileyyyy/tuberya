import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../../core/constants/app_constants.dart';
import '../../models/app_user.dart';
import '../../routes/app_routes.dart';

class AuthException implements Exception {
  final String code;
  final String message;

  const AuthException(this.code, this.message);
}

/// Authentication backed by Supabase Auth, with account role/profile data
/// held in the `profiles` table (see supabase/migrations).
///
/// Supabase persists the session itself (SharedPreferences-backed under the
/// hood), so this class only needs to track which [AppUser] that session
/// resolves to, not the session mechanics.
class AuthService {
  AuthService._internal();

  static final AuthService instance = AuthService._internal();

  factory AuthService() => instance;

  supa.SupabaseClient get _client => supa.Supabase.instance.client;

  final StreamController<AppUser?> _authStateController = StreamController<AppUser?>.broadcast();

  AppUser? _currentUser;
  AppUser? get currentUser => _currentUser;

  Stream<AppUser?> authStateChanges() => _authStateController.stream;

  String routeForRole(String role) {
    return role == AppConstants.roleAdmin ? AppRoutes.adminDashboard : AppRoutes.residentHome;
  }

  Future<bool> restoreSession() async {
    final session = _client.auth.currentSession;
    if (session == null) return false;

    try {
      final user = await _fetchProfile(session.user);
      if (user == null) return false;

      _currentUser = user;
      _authStateController.add(_currentUser);
      return true;
    } catch (_) {
      // Fall back to the login screen rather than hanging the splash
      // screen indefinitely on a transient/backend error.
      return false;
    }
  }

  Future<AppUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );

      final user = await _fetchProfile(response.user!);
      if (user == null) {
        throw const AuthException('profile-missing', 'Account profile could not be loaded.');
      }

      _currentUser = user;
      _authStateController.add(_currentUser);
      return user;
    } on supa.AuthException catch (error) {
      throw AuthException(error.code ?? 'sign-in-failed', error.message);
    } on supa.PostgrestException catch (error) {
      throw AuthException('profile-fetch-failed', error.message);
    }
  }

  Future<AppUser> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
    required String role,
  }) async {
    if (role != AppConstants.roleResident && role != AppConstants.roleAdmin) {
      throw const AuthException('invalid-role', 'Please select either Resident or Admin.');
    }

    try {
      final response = await _client.auth.signUp(
        email: email.trim().toLowerCase(),
        password: password,
        data: {'name': name.trim(), 'role': role},
      );

      if (response.user == null) {
        throw const AuthException('registration-failed', 'Registration failed. Please try again.');
      }

      final user = await _fetchProfile(response.user!);
      if (user == null) {
        throw const AuthException('profile-missing', 'Account profile could not be loaded.');
      }

      _currentUser = user;
      _authStateController.add(_currentUser);
      return user;
    } on supa.AuthException catch (error) {
      throw AuthException(error.code ?? 'registration-failed', error.message);
    } on supa.PostgrestException catch (error) {
      throw AuthException('profile-fetch-failed', error.message);
    }
  }

  Future<void> signOut() async {
    await _client.auth.signOut();
    _currentUser = null;
    _authStateController.add(null);
  }

  Future<AppUser?> _fetchProfile(supa.User authUser) async {
    final row = await _client.from('profiles').select().eq('id', authUser.id).maybeSingle();
    if (row == null) return null;

    return AppUser(
      id: authUser.id,
      name: row['name'] as String,
      email: row['email'] as String,
      role: row['role'] as String,
      householdId: row['household_id'] as String?,
    );
  }

  static String getLoginErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'invalid_credentials':
        return 'Invalid email or password.';
      case 'email_not_confirmed':
        return 'Please confirm your email before signing in.';
      default:
        return exception.message.toLowerCase().contains('invalid login credentials')
            ? 'Invalid email or password.'
            : exception.message;
    }
  }

  static String getRegisterErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'user_already_exists':
      case 'email_exists':
        return 'An account already exists for this email address.';
      case 'invalid-role':
        return 'Please select either Resident or Admin.';
      case 'weak_password':
        return 'Password is too weak. Please choose a stronger password.';
      default:
        return exception.message;
    }
  }
}
