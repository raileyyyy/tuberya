import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/config/env.dart';
import '../../core/constants/app_constants.dart';
import '../../models/app_user.dart';
import '../../core/utils/auth_validation.dart';
import '../../routes/app_routes.dart';

class AuthException implements Exception {
  final String code;
  final String message;

  const AuthException(this.code, this.message);

  @override
  String toString() => 'AuthException($code): $message';
}

class AuthService {
  AuthService._internal();

  static final AuthService instance = AuthService._internal();

  factory AuthService() => instance;

  fb.FirebaseAuth get _auth => fb.FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _profiles =>
      FirebaseFirestore.instance.collection('profiles');

  final StreamController<AppUser?> _authStateController =
      StreamController<AppUser?>.broadcast();

  AppUser? _currentUser;
  AppUser? get currentUser => _currentUser;

  Stream<AppUser?> authStateChanges() => _authStateController.stream;

  bool _googleInitialized = false;
  Future<void> Function()? beforeSignOut;
  final Map<String, fb.ConfirmationResult> _webPhoneChallenges = {};
  final Map<String, DateTime> _lastSms = {};

  void requireAdmin() {
    if (currentUser?.isApproved != true ||
        currentUser?.isAdmin != true ||
        needsEmailVerification) {
      throw const AuthException(
        'not-allowed',
        'An approved administrator is required.',
      );
    }
  }

  String routeForRole(String role) {
    return role == AppConstants.roleAdmin
        ? AppRoutes.adminDashboard
        : AppRoutes.residentHome;
  }

  Future<bool> restoreSession() async {
    final authUser = _auth.currentUser;
    if (authUser == null) return false;

    try {
      final snapshot = await _profiles.doc(authUser.uid).get();
      final row = snapshot.data();
      if (row == null) return false;

      _publish(AppUser.fromProfile(authUser.uid, row));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> signOut() async {
    await beforeSignOut?.call();
    _webPhoneChallenges.clear();
    if (!kIsWeb && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    await _auth.signOut();
    _publish(null);
  }

  bool get needsEmailVerification {
    final fb.User? authUser;
    try {
      authUser = _auth.currentUser;
    } catch (_) {
      // No Firebase app (widget tests): there is no unverified email.
      return false;
    }
    if (authUser == null || authUser.email == null) return false;
    return !authUser.emailVerified;
  }

  /// Sets the signed-in profile without Firebase, for widget and service
  /// tests only.
  @visibleForTesting
  void debugSetCurrentUser(AppUser? user) => _publish(user);

  /// Changes the signed-in user's own display name. Residents and admins
  /// may do this; the Firestore rules allow an owner to change `name` only.
  /// Phone numbers change only through verification, and roles only
  /// through an administrator.
  Future<AppUser> updateDisplayName(String name) async {
    final user = currentUser;
    if (user == null) {
      throw const AuthException('no-session', 'Sign in again to continue.');
    }
    final problem = AuthValidation.name(name);
    if (problem != null) throw AuthException('invalid-name', problem);
    final trimmed = name.trim();
    if (trimmed == user.name) return user;
    try {
      await _profiles.doc(user.id).update({'name': trimmed});
    } on FirebaseException catch (error) {
      throw AuthException(
        'update-failed',
        error.message ?? 'Could not update your name.',
      );
    }
    // Only publish if the same account is still signed in.
    if (currentUser?.id != user.id) return user;
    final updated = user.copyWith(name: trimmed);
    _publish(updated);
    return updated;
  }

  Future<void> sendEmailVerification() async {
    final authUser = _auth.currentUser;
    if (authUser == null || authUser.emailVerified) return;
    try {
      await authUser.sendEmailVerification();
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(
        error.code,
        error.message ?? 'Could not send the verification email.',
      );
    }
  }

  Future<bool> refreshEmailVerification() async {
    final authUser = _auth.currentUser;
    if (authUser == null) return false;
    await authUser.reload();
    return _auth.currentUser?.emailVerified ?? false;
  }

  Future<AppUser?> refreshProfile() async {
    final authUser = _auth.currentUser;
    if (authUser == null) return null;

    final snapshot = await _profiles.doc(authUser.uid).get();
    final row = snapshot.data();
    if (row == null) return null;

    final user = AppUser.fromProfile(authUser.uid, row);
    _publish(user);
    return user;
  }

  String landingRouteFor(AppUser user) {
    if (needsEmailVerification) return AppRoutes.verifyEmail;
    if (!user.isApproved) return AppRoutes.pendingApproval;
    return routeForRole(user.role);
  }

  Stream<List<AppUser>> watchPendingRegistrations() {
    return _profiles
        .where('status', isEqualTo: AppConstants.statusPending)
        .snapshots()
        .map((snapshot) {
          final users = snapshot.docs
              .map((doc) => AppUser.fromProfile(doc.id, doc.data()))
              .toList();
          users.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
          return users;
        });
  }

  Future<void> approveRegistration(
    AppUser applicant, {
    required bool grantAdmin,
  }) async {
    requireAdmin();
    if (!applicant.isPending || applicant.id == currentUser?.id) {
      throw const AuthException(
        'not-allowed',
        'Only pending registrations can be approved.',
      );
    }
    try {
      await _profiles.doc(applicant.id).update({
        'status': AppConstants.statusApproved,
        'household_id':
            applicant.householdId ?? AppConstants.defaultHouseholdId,
        'role': grantAdmin ? AppConstants.roleAdmin : AppConstants.roleResident,
      });
    } on FirebaseException catch (error) {
      throw AuthException(
        'approval-failed',
        error.message ?? 'Could not approve this registration.',
      );
    }
  }

  Future<void> rejectRegistration(AppUser applicant) async {
    requireAdmin();
    try {
      await _profiles.doc(applicant.id).update({
        'status': AppConstants.statusRejected,
      });
    } on FirebaseException catch (error) {
      throw AuthException(
        'rejection-failed',
        error.message ?? 'Could not reject this registration.',
      );
    }
  }

  Stream<List<AppUser>> watchAllProfiles() {
    return _profiles.snapshots().map((snapshot) {
      final users = snapshot.docs
          .map((doc) => AppUser.fromProfile(doc.id, doc.data()))
          .toList();
      users.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return users;
    });
  }

  Future<void> updateUserProfile(
    AppUser target, {
    required String name,
    required String? phone,
    required String role,
  }) async {
    requireAdmin();
    final nameProblem = AuthValidation.name(name);
    if (nameProblem != null) throw AuthException('invalid-name', nameProblem);
    if (phone != target.phone) {
      throw const AuthException(
        'not-allowed',
        'Phone numbers must be changed by their owner through verification.',
      );
    }
    if (role != AppConstants.roleAdmin && role != AppConstants.roleResident) {
      throw const AuthException('invalid-role', 'Choose a valid account role.');
    }
    if (target.role != AppConstants.roleResident) {
      throw const AuthException(
        'not-allowed',
        'Only resident accounts can be edited.',
      );
    }
    if (target.id == currentUser?.id) {
      throw const AuthException(
        'not-allowed',
        'You cannot edit your own account here.',
      );
    }
    try {
      await _profiles.doc(target.id).update({
        'name': name.trim(),
        'role': role,
      });
    } on FirebaseException catch (error) {
      throw AuthException(
        'update-failed',
        error.message ?? 'Could not update this profile.',
      );
    }
  }

  Future<void> setUserDisabled(AppUser target, {required bool disabled}) async {
    requireAdmin();
    if (target.role != AppConstants.roleResident) {
      throw const AuthException(
        'not-allowed',
        'Only resident accounts can be disabled.',
      );
    }
    if (target.id == currentUser?.id) {
      throw const AuthException(
        'not-allowed',
        'You cannot disable your own account.',
      );
    }
    try {
      await _profiles.doc(target.id).update({
        'status': disabled
            ? AppConstants.statusDisabled
            : AppConstants.statusApproved,
      });
    } on FirebaseException catch (error) {
      throw AuthException(
        'disable-failed',
        error.message ?? 'Could not update this account.',
      );
    }
  }

  Future<AppUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      return await _resolveProfile(credential.user!);
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(error.code, error.message ?? 'Sign in failed.');
    } on FirebaseException catch (error) {
      throw AuthException(
        'profile-fetch-failed',
        error.message ?? 'Could not load profile.',
      );
    }
  }

  Future<AppUser> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
    String requestedRole = AppConstants.roleResident,
  }) async {
    final trimmedName = name.trim();
    for (final problem in [
      AuthValidation.name(name),
      AuthValidation.email(email),
      AuthValidation.password(password),
    ]) {
      if (problem != null) throw AuthException('invalid-registration', problem);
    }
    if (requestedRole != AppConstants.roleAdmin &&
        requestedRole != AppConstants.roleResident) {
      throw const AuthException('invalid-role', 'Choose a valid account role.');
    }

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );

      final authUser = credential.user;
      if (authUser == null) {
        throw const AuthException(
          'registration-failed',
          'Registration failed. Please try again.',
        );
      }

      await authUser.updateDisplayName(trimmedName);
      final user = await _resolveProfile(
        authUser,
        nameHint: trimmedName,
        requestedRole: requestedRole,
      );
      await sendEmailVerification();
      return user;
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(error.code, error.message ?? 'Registration failed.');
    } on FirebaseException catch (error) {
      throw AuthException(
        'profile-write-failed',
        error.message ?? 'Could not save profile.',
      );
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(
        error.code,
        error.message ?? 'Could not send the reset email.',
      );
    }
  }

  Future<String> verifyPasswordResetCode(String code) async {
    try {
      final email = await _auth.verifyPasswordResetCode(code.trim());
      return email;
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(
        error.code,
        error.message ?? 'Invalid or expired code.',
      );
    }
  }

  Future<void> confirmPasswordReset(String code, String newPassword) async {
    try {
      await _auth.confirmPasswordReset(
        code: code.trim(),
        newPassword: newPassword,
      );
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(
        error.code,
        error.message ?? 'Password reset failed.',
      );
    }
  }

  Future<void> _ensureGoogleInitialized() async {
    if (kIsWeb || _googleInitialized) return;

    await GoogleSignIn.instance.initialize(
      serverClientId: Env.googleServerClientId,
    );
    _googleInitialized = true;
  }

  Future<AppUser> signInWithGoogle() async {
    try {
      final fb.UserCredential credential;

      if (kIsWeb) {
        credential = await _auth.signInWithPopup(fb.GoogleAuthProvider());
      } else {
        await _ensureGoogleInitialized();
        final googleUser = await GoogleSignIn.instance.authenticate();
        final googleAuth = googleUser.authentication;
        final idToken = googleAuth.idToken;

        if (idToken == null) {
          throw const AuthException(
            'google-missing-id-token',
            'Google did not return an identity token. Please try again.',
          );
        }

        credential = await _auth.signInWithCredential(
          fb.GoogleAuthProvider.credential(idToken: idToken),
        );
      }

      return await _resolveProfile(credential.user!);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthException('cancelled', 'Sign in was cancelled.');
      }
      throw AuthException(
        'google-sign-in-failed',
        error.description ?? 'Google sign-in failed.',
      );
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(
        error.code,
        error.message ?? 'Google sign-in failed.',
      );
    } on FirebaseException catch (error) {
      throw AuthException(
        'profile-write-failed',
        error.message ?? 'Could not save profile.',
      );
    }
  }

  Future<void> _verifyPhoneNumber({
    required String phoneNumber,
    required Future<AppUser> Function(fb.PhoneAuthCredential credential)
    onCredential,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(AuthException error) onFailed,
    void Function(AppUser user)? onAutoVerified,
    int? resendToken,
    Duration timeout = const Duration(seconds: 60),
    bool link = false,
  }) async {
    final number = phoneNumber.trim();
    final problem = AuthValidation.phone(number);
    if (problem != null) throw AuthException('invalid-phone-number', problem);
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      throw const AuthException(
        'unsupported-platform',
        'Phone verification is available on Android, iOS, or the web.',
      );
    }
    final lastSent = _lastSms[number];
    if (lastSent != null &&
        DateTime.now().difference(lastSent).inSeconds < 60) {
      throw const AuthException(
        'sms-cooldown',
        'Wait 60 seconds before requesting another code.',
      );
    }
    _lastSms[number] = DateTime.now();
    try {
      if (kIsWeb) {
        if (link && _auth.currentUser == null) {
          throw const AuthException(
            'no-session',
            'Sign in again before linking a phone number.',
          );
        }
        final confirmation = link
            ? await _auth.currentUser!.linkWithPhoneNumber(number)
            : await _auth.signInWithPhoneNumber(number);
        _webPhoneChallenges.clear();
        _webPhoneChallenges[confirmation.verificationId] = confirmation;
        onCodeSent(confirmation.verificationId, null);
        return;
      }
      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber.trim(),
        timeout: timeout,
        forceResendingToken: resendToken,
        verificationCompleted: (fb.PhoneAuthCredential credential) async {
          if (onAutoVerified == null) return;
          try {
            onAutoVerified(await onCredential(credential));
          } on AuthException catch (error) {
            onFailed(error);
          } on fb.FirebaseAuthException catch (error) {
            onFailed(
              AuthException(
                error.code,
                error.message ?? 'Phone sign-in failed.',
              ),
            );
          } on FirebaseException catch (error) {
            onFailed(
              AuthException(
                'profile-write-failed',
                error.message ?? 'Could not save profile.',
              ),
            );
          }
        },
        verificationFailed: (fb.FirebaseAuthException error) {
          _lastSms.remove(number);
          onFailed(
            AuthException(
              error.code,
              error.message ?? 'Phone verification failed.',
            ),
          );
        },
        codeSent: (String verificationId, int? token) =>
            onCodeSent(verificationId, token),
        codeAutoRetrievalTimeout: (String verificationId) {},
      );
    } on fb.FirebaseAuthException catch (error) {
      _lastSms.remove(number);
      throw AuthException(
        error.code,
        error.message ?? 'Phone verification failed.',
      );
    }
  }

  Future<void> startPhoneVerification({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(AuthException error) onFailed,
    void Function(AppUser user)? onAutoVerified,
    String? name,
    int? resendToken,
    Duration timeout = const Duration(seconds: 60),
  }) {
    return _verifyPhoneNumber(
      phoneNumber: phoneNumber,
      onCredential: (credential) async {
        final result = await _auth.signInWithCredential(credential);
        return _resolveProfile(result.user!, nameHint: name);
      },
      onCodeSent: onCodeSent,
      onFailed: onFailed,
      onAutoVerified: onAutoVerified,
      resendToken: resendToken,
      timeout: timeout,
    );
  }

  Future<void> startPhoneLinkVerification({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(AuthException error) onFailed,
    void Function(AppUser user)? onAutoVerified,
    int? resendToken,
    Duration timeout = const Duration(seconds: 60),
  }) {
    return _verifyPhoneNumber(
      phoneNumber: phoneNumber,
      link: true,
      onCredential: _linkPhoneCredential,
      onCodeSent: onCodeSent,
      onFailed: onFailed,
      onAutoVerified: onAutoVerified,
      resendToken: resendToken,
      timeout: timeout,
    );
  }

  Future<AppUser> confirmSmsCode({
    required String verificationId,
    required String smsCode,
    String? name,
  }) async {
    final problem = AuthValidation.smsCode(smsCode);
    if (problem != null) {
      throw AuthException('invalid-verification-code', problem);
    }
    try {
      final result = kIsWeb
          ? await _confirmWebCode(verificationId, smsCode)
          : await _auth.signInWithCredential(
              _smsCredential(verificationId, smsCode),
            );
      return await _resolveProfile(result.user!, nameHint: name);
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(error.code, error.message ?? 'Phone sign-in failed.');
    } on FirebaseException catch (error) {
      throw AuthException(
        'profile-write-failed',
        error.message ?? 'Could not save profile.',
      );
    }
  }

  Future<AppUser> confirmPhoneLinkSmsCode({
    required String verificationId,
    required String smsCode,
  }) async {
    final problem = AuthValidation.smsCode(smsCode);
    if (problem != null) {
      throw AuthException('invalid-verification-code', problem);
    }
    try {
      if (kIsWeb) {
        final linked = (await _confirmWebCode(verificationId, smsCode)).user!;
        return await _saveLinkedPhone(linked);
      }
      return await _linkPhoneCredential(
        _smsCredential(verificationId, smsCode),
      );
    } on fb.FirebaseAuthException catch (error) {
      throw AuthException(
        error.code,
        error.message ?? 'Could not link that phone number.',
      );
    } on FirebaseException catch (error) {
      throw AuthException(
        'profile-write-failed',
        error.message ?? 'Could not save profile.',
      );
    }
  }

  Future<fb.UserCredential> _confirmWebCode(
    String verificationId,
    String smsCode,
  ) async {
    final challenge = _webPhoneChallenges[verificationId];
    if (challenge == null) {
      throw const AuthException(
        'session-expired',
        'Request a new verification code.',
      );
    }
    final result = await challenge.confirm(smsCode.trim());
    _webPhoneChallenges.remove(verificationId);
    return result;
  }

  fb.PhoneAuthCredential _smsCredential(String verificationId, String smsCode) {
    return fb.PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode.trim(),
    );
  }

  Future<AppUser> _linkPhoneCredential(
    fb.PhoneAuthCredential credential,
  ) async {
    final authUser = _auth.currentUser;
    if (authUser == null) {
      throw const AuthException(
        'no-session',
        'Your session expired. Please sign in again.',
      );
    }

    await authUser.linkWithCredential(credential);
    return _saveLinkedPhone(authUser);
  }

  Future<AppUser> _saveLinkedPhone(fb.User authUser) async {
    await authUser.reload();
    final linked = _auth.currentUser ?? authUser;
    await linked.getIdToken(true);

    final doc = _profiles.doc(linked.uid);
    final snapshot = await doc.get();
    if (snapshot.exists) {
      await doc.update({'phone': linked.phoneNumber});
    }

    return _resolveProfile(linked);
  }

  Future<AppUser> _resolveProfile(
    fb.User authUser, {
    String? nameHint,
    String requestedRole = AppConstants.roleResident,
  }) async {
    final doc = _profiles.doc(authUser.uid);
    final snapshot = await doc.get();
    final row = snapshot.data();

    if (row != null) {
      final user = AppUser.fromProfile(authUser.uid, row);
      if (user.isDisabled || user.isRejected) {
        await signOut();
        throw AuthException(
          user.isDisabled ? 'user-disabled' : 'registration-rejected',
          user.isDisabled
              ? 'This account has been disabled.'
              : 'This registration was rejected. Contact an administrator.',
        );
      }
      _publish(user);
      return user;
    }

    final name = _resolveName(authUser, nameHint);

    final normalisedRequest = requestedRole == AppConstants.roleAdmin
        ? AppConstants.roleAdmin
        : AppConstants.roleResident;

    await doc.set({
      'name': name,
      'email': authUser.email,
      'phone': authUser.phoneNumber,
      'role': AppConstants.roleResident,
      'requested_role': normalisedRequest,
      'status': AppConstants.statusPending,
      'household_id': null,
      'created_at': FieldValue.serverTimestamp(),
    });

    final user = AppUser(
      id: authUser.uid,
      name: name,
      email: authUser.email,
      phone: authUser.phoneNumber,
      role: AppConstants.roleResident,
      requestedRole: normalisedRequest,
      status: AppConstants.statusPending,
      householdId: null,
      createdAt: DateTime.now(),
    );
    _publish(user);
    return user;
  }

  String _resolveName(fb.User authUser, String? nameHint) {
    final candidates = <String?>[
      nameHint,
      authUser.displayName,
      authUser.email?.split('@').first,
      authUser.phoneNumber,
    ];

    for (final candidate in candidates) {
      final trimmed = candidate?.trim() ?? '';
      if (AuthValidation.name(
            trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed,
          ) ==
          null) {
        return trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed;
      }
    }
    return 'TuBerya User';
  }

  void _publish(AppUser? user) {
    _currentUser = user;
    _authStateController.add(user);
  }

  static String getLoginErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'invalid-credential':
      case 'invalid-email':
      case 'user-not-found':
      case 'wrong-password':
        return 'Invalid email or password.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'operation-not-allowed':
        return 'Email sign-in is not enabled for this project.';
      case 'network-request-failed':
        return 'Network error. Please check your connection.';
      default:
        return exception.message;
    }
  }

  static String getRegisterErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'email-already-in-use':
        return 'An account already exists for this email address.';
      case 'weak-password':
        return 'Password is too weak. Please choose a stronger password.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'operation-not-allowed':
        return 'Email sign-up is not enabled for this project.';
      case 'permission-denied':
        return 'Your account could not be created. Please contact an administrator.';
      case 'network-request-failed':
        return 'Network error. Please check your connection.';
      default:
        return exception.message;
    }
  }

  static String getGoogleErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'cancelled':
        return 'Sign in was cancelled.';
      case 'account-exists-with-different-credential':
        return 'An account already exists with this email. Sign in with your password instead.';
      case 'unauthorized-domain':
        return 'This domain is not authorised for Google sign-in.';
      case 'network-request-failed':
        return 'Network error. Please check your connection.';
      default:
        return exception.message;
    }
  }

  static String getPhoneErrorMessage(AuthException exception) {
    switch (exception.code) {
      case 'sms-cooldown':
      case 'unsupported-platform':
        return exception.message;
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'registration-rejected':
        return exception.message;
      case 'invalid-phone-number':
        return 'Enter a valid phone number, including the country code.';
      case 'credential-already-in-use':
      case 'account-exists-with-different-credential':
        return 'That phone number is already linked to another account.';
      case 'provider-already-linked':
        return 'This account already has a phone number linked.';
      case 'no-session':
        return 'Your session expired. Please sign in again.';
      case 'invalid-verification-id':
      case 'missing-verification-id':
        return 'Your verification session is no longer valid. Request a new code.';
      case 'captcha-check-failed':
        return 'The browser verification failed. Please try again.';
      case 'app-not-authorized':
      case 'invalid-app-credential':
        return 'Phone verification is not configured for this app. Contact an administrator.';
      case 'invalid-verification-code':
        return 'That code is incorrect. Please check and try again.';
      case 'session-expired':
      case 'code-expired':
        return 'That code has expired. Request a new one.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'quota-exceeded':
        return 'SMS quota exceeded. Please try again later.';
      case 'operation-not-allowed':
        return 'Phone sign-in is not enabled for this project.';
      case 'missing-client-identifier':
        return 'This device could not be verified. Check your Firebase app configuration.';
      case 'network-request-failed':
        return 'Network error. Please check your connection.';
      default:
        return exception.message;
    }
  }
}
