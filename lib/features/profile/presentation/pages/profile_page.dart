// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../data/user_profile_service.dart';
import '../../data/user_session_service.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_session.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.onConfigureNotifications});

  final VoidCallback? onConfigureNotifications;

  // Testing overrides
  @visibleForTesting
  static Future<void> Function(String currentPassword, String newPassword)?
      testPasswordUpdater;

  @visibleForTesting
  static bool skipSignOutConfirmation = false;

  /// Global hooks allowing the AppShell sidebar and navigation orchestrator
  /// to inspect dirty state and trigger discard confirmation dialogs.
  static bool Function()? checkUnsavedChanges;

  static Future<bool?> Function(BuildContext context)? confirmDiscardChanges;

  @visibleForTesting
  static void resetForTesting() {
    testPasswordUpdater = null;
    skipSignOutConfirmation = false;
    checkUnsavedChanges = null;
    confirmDiscardChanges = null;
  }

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  // Personal Info Form Controllers (strictly initialize EMPTY - never hardcode demo values)
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();

  // Password Form Controllers (strictly initialize EMPTY)
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscureCurrentPassword = true;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;

  bool _isLoadingProfile = true;
  bool _isSavingProfile = false;
  String? _profileError;
  String? _lastLoadedUserId;

  bool _isUpdatingPassword = false;

  List<UserSession> _activeSessions = [];
  bool _isLoadingSessions = true;
  String? _sessionsError;
  bool _isSigningOutOtherSessions = false;
  final Set<String> _revokingSessionIds = <String>{};

  @override
  void initState() {
    super.initState();
    ProfilePage.checkUnsavedChanges = () => _hasUnsavedProfileChanges;
    ProfilePage.confirmDiscardChanges = (ctx) => _showDiscardChangesDialog(dialogContext: ctx);

    _firstNameController.addListener(_onFieldChanged);
    _lastNameController.addListener(_onFieldChanged);
    _phoneController.addListener(_onFieldChanged);
    _newPasswordController.addListener(_onPasswordChanged);
    _confirmPasswordController.addListener(_onPasswordChanged);
    _currentPasswordController.addListener(_onPasswordChanged);

    UserProfileService.instance.addListener(_onUserProfileServiceChanged);
    AuthService.instance.addListener(_onAuthServiceChanged);

    _loadUserProfile();
    _loadActiveSessions();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  void _onPasswordChanged() {
    if (mounted) setState(() {});
  }

  void _onUserProfileServiceChanged() {
    if (!mounted) return;
    final profile = UserProfileService.instance.currentProfile;
    if (profile != null) {
      _syncProfileToControllers(profile);
    }
  }

  void _onAuthServiceChanged() {
    if (!mounted) return;
    final currentUserId = AuthService.instance.currentUser?.id;
    if (currentUserId == null) {
      _lastLoadedUserId = null;
      _firstNameController.clear();
      _lastNameController.clear();
      _emailController.clear();
      _phoneController.clear();
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      setState(() {
        _isLoadingProfile = false;
        _isSavingProfile = false;
        _isUpdatingPassword = false;
        _isSigningOutOtherSessions = false;
        _revokingSessionIds.clear();
        _profileError = null;
        _activeSessions = [];
        _isLoadingSessions = false;
        _sessionsError = null;
      });
    } else if (currentUserId != _lastLoadedUserId) {
      _lastLoadedUserId = currentUserId;
      _loadUserProfile();
      _loadActiveSessions();
    }
  }

  bool get _hasUnsavedProfileChanges {
    final current = UserProfileService.instance.currentProfile;
    final newFirst = _firstNameController.text.trim();
    final newLast = _lastNameController.text.trim();
    final newPhone = _phoneController.text.trim();
    if (current == null) {
      return newFirst.isNotEmpty || newLast.isNotEmpty || newPhone.isNotEmpty;
    }
    return (current.firstName ?? '').trim() != newFirst ||
        (current.lastName ?? '').trim() != newLast ||
        (current.phone ?? '').trim() != newPhone;
  }

  bool get _isFirstNameValid => _firstNameController.text.trim().isNotEmpty;
  bool get _isLastNameValid => _lastNameController.text.trim().isNotEmpty;

  bool get _isPhoneValid {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty) return true;
    final phoneRegex = RegExp(r'^\+?[0-9\s\-\(\)\.]{7,20}$');
    return phoneRegex.hasMatch(phone);
  }

  bool get _isSaveDetailsEnabled {
    return AuthService.instance.currentUser != null &&
        !_isLoadingProfile &&
        !_isSavingProfile &&
        _isFirstNameValid &&
        _isLastNameValid &&
        _hasUnsavedProfileChanges &&
        _isPhoneValid;
  }

  String get _saveDetailsTooltip {
    if (AuthService.instance.currentUser == null) {
      return 'Sign in to update your profile.';
    }
    if (_isLoadingProfile) {
      return 'Loading profile data...';
    }
    if (_isSavingProfile) {
      return 'Saving profile changes...';
    }
    if (!_isFirstNameValid) {
      return 'Please enter your first name.';
    }
    if (!_isLastNameValid) {
      return 'Please enter your last name.';
    }
    if (!_isPhoneValid) {
      return 'Please enter a valid phone number (e.g. +1 555-0199).';
    }
    if (!_hasUnsavedProfileChanges) {
      return 'No changes detected to update.';
    }
    return 'Save profile changes';
  }

  String get _updatePasswordTooltip {
    if (AuthService.instance.currentUser == null) {
      return 'Sign in to update your password.';
    }
    if (_isUpdatingPassword) {
      return 'Updating password...';
    }
    if (_currentPasswordController.text.isEmpty) {
      return 'Please enter your current password.';
    }
    if (_newPasswordController.text.length < 8) {
      return 'New password must be at least 8 characters.';
    }
    if (_newPasswordController.text != _confirmPasswordController.text) {
      return 'Password confirmation does not match.';
    }
    return 'Update account password';
  }

  Future<void> _loadUserProfile() async {
    _lastLoadedUserId = AuthService.instance.currentUser?.id;
    setState(() {
      _isLoadingProfile = true;
      _profileError = null;
    });

    try {
      final profile = await UserProfileService.instance.loadProfile();
      if (!mounted) return;
      if (profile != null) {
        _syncProfileToControllers(profile);
      } else {
        final authUser = AuthService.instance.currentUser;
        if (authUser != null) {
          _emailController.text = authUser.email ?? '';
        }
      }
      setState(() {
        _isLoadingProfile = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _profileError = e.toString().replaceAll('Exception: ', '');
        _isLoadingProfile = false;
      });
    }
  }

  void _syncProfileToControllers(UserProfile profile) {
    _firstNameController.text = profile.firstName ?? '';
    _lastNameController.text = profile.lastName ?? '';
    _emailController.text =
        profile.email ?? AuthService.instance.currentUser?.email ?? '';
    _phoneController.text = profile.phone ?? '';
  }

  Future<void> _handleSavePersonalDetails() async {
    if (_isSavingProfile) return;

    final authUser = AuthService.instance.currentUser;
    if (authUser == null) {
      _showErrorSnackbar('You must be signed in to update your profile.');
      return;
    }

    final current = UserProfileService.instance.currentProfile;
    final newFirst = _firstNameController.text.trim();
    final newLast = _lastNameController.text.trim();
    final newPhone = _phoneController.text.trim();

    AppLogger.debug('SAVE_TRACE', '_handleSavePersonalDetails: newFirst="$newFirst", current="${current?.firstName}", newPhone="$newPhone", currentPhone="${current?.phone}"');

    if (newFirst.isEmpty) {
      _showErrorSnackbar('Please enter your first name.');
      return;
    }

    if (newLast.isEmpty) {
      _showErrorSnackbar('Please enter your last name.');
      return;
    }

    if (newPhone.isNotEmpty && !_isPhoneValid) {
      _showErrorSnackbar('Please enter a valid phone number (e.g. +1 555-0199).');
      return;
    }

    if (!_hasUnsavedProfileChanges) {
      AppLogger.debug('SAVE_TRACE', 'Unchanged detected. Showing info snackbar.');
      _showInfoSnackbar('No changes detected to update.');
      return;
    }

    final phoneChanged =
        current == null || (current.phone ?? '').trim() != newPhone;

    setState(() => _isSavingProfile = true);

    try {
      final updated = await UserProfileService.instance.updateProfileDetails(
        firstName: newFirst,
        lastName: newLast,
        phone: phoneChanged ? newPhone : null,
      );

      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != authUser.id) return;
      _syncProfileToControllers(updated);

      if (updated.syncWarning != null) {
        AppLogger.warn('SAVE_TRACE', 'updateProfileDetails succeeded with partial sync warning: ${updated.syncWarning}');
        _showInfoSnackbar('Profile saved in database (Warning: ${updated.syncWarning})');
      } else {
        AppLogger.debug('SAVE_TRACE', 'updateProfileDetails succeeded! Showing success snackbar.');
        _showSuccessSnackbar('Profile details updated successfully.');
      }
    } catch (e) {
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != authUser.id) return;
      AppLogger.warn('SAVE_TRACE', 'updateProfileDetails caught error: $e');
      final errorMsg = e is PostgrestException
          ? e.message
          : (e is AuthException ? e.message : e.toString().replaceAll('Exception: ', ''));
      _showErrorSnackbar(
        'Failed to save profile: $errorMsg',
      );
    } finally {
      if (mounted) {
        setState(() => _isSavingProfile = false);
      }
    }
  }

  Future<void> _handleUpdatePassword() async {
    if (_isUpdatingPassword) return;

    final authUser = AuthService.instance.currentUser;
    if (authUser == null) {
      _showErrorSnackbar('You must be signed in to change your password.');
      return;
    }

    final currentPassword = _currentPasswordController.text;
    final newPassword = _newPasswordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (currentPassword.isEmpty) {
      _showErrorSnackbar('Please enter your current password.');
      return;
    }
    if (newPassword.length < 8) {
      _showErrorSnackbar('New password must be at least 8 characters long.');
      return;
    }
    if (newPassword != confirmPassword) {
      _showErrorSnackbar('New password and confirmation do not match.');
      return;
    }

    setState(() => _isUpdatingPassword = true);

    try {
      if (ProfilePage.testPasswordUpdater != null) {
        await ProfilePage.testPasswordUpdater!(currentPassword, newPassword);
      } else {
        final email = authUser.email;

        // Verify current password by attempting re-authentication if email is present
        if (email != null && email.isNotEmpty) {
          try {
            await AuthService.instance.signInWithPassword(
              email: email,
              password: currentPassword,
            );
          } catch (e) {
            throw Exception(
              'Current password is incorrect. Please verify your credentials.',
            );
          }
        }

        try {
          final client = Supabase.instance.client;
          await client.auth.updateUser(
            UserAttributes(password: newPassword),
          );
        } catch (e) {
          throw Exception('Failed to update password: $e');
        }
      }

      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != authUser.id) return;
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      _showSuccessSnackbar('Password updated successfully.');
    } catch (e) {
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != authUser.id) return;
      _showErrorSnackbar(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _isUpdatingPassword = false);
      }
    }
  }

  UserSessionService get _sessionService => readProviderOrFallback(
    context,
    userSessionServiceProvider,
    () => UserSessionService.instance,
  );

  Future<void> _loadActiveSessions() async {
    setState(() {
      _isLoadingSessions = true;
      _sessionsError = null;
    });
    try {
      final sessions = await _sessionService.getActiveSessions();
      if (!mounted) return;
      setState(() {
        _activeSessions = sessions;
        _isLoadingSessions = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sessionsError = e.toString();
        _isLoadingSessions = false;
      });
    }
  }

  Future<void> _handleSignOutSession(UserSession session) async {
    if (_revokingSessionIds.contains(session.sessionId) ||
        _isSigningOutOtherSessions) {
      return;
    }

    if (!ProfilePage.skipSignOutConfirmation) {
      final confirmed = await _showSingleSessionSignOutConfirmationDialog(
        session,
      );
      if (confirmed != true) return;
    }

    final currentUserId = AuthService.instance.currentUser?.id;
    setState(() => _revokingSessionIds.add(session.sessionId));

    try {
      await _sessionService.signOutSession(session.sessionId);
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != currentUserId) return;
      _showSuccessSnackbar('Signed out ${session.safeDeviceLabel}.');
      await _loadActiveSessions();
    } on UnsupportedError catch (_) {
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != currentUserId) return;
      _showErrorSnackbar(
        'Individual device sign-out is unavailable on this server. Use "Sign out of all other sessions" instead.',
      );
    } catch (error, stackTrace) {
      AppLogger.warn(
        'ProfilePage',
        'Failed to sign out individual session',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != currentUserId) return;
      _showErrorSnackbar('Failed to sign out ${session.safeDeviceLabel}.');
    } finally {
      if (mounted) {
        setState(() => _revokingSessionIds.remove(session.sessionId));
      }
    }
  }

  Future<bool?> _showSingleSessionSignOutConfirmationDialog(
    UserSession session,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Sign out ${session.safeDeviceLabel}?',
          style: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'This will immediately revoke the active session on ${session.safeDeviceLabel}. Your current session will remain active.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF5E574E),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w500,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB33A2B),
            ),
            child: Text(
              'Sign out',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSignOutAllOtherSessions() async {
    if (_isSigningOutOtherSessions) return;

    if (!_sessionService.canExecuteBulkSignOut) {
      _showErrorSnackbar('You must be signed in to manage sessions.');
      return;
    }

    if (!ProfilePage.skipSignOutConfirmation) {
      final confirmed = await _showSignOutConfirmationDialog();
      if (confirmed != true) return;
    }

    final currentUserId = AuthService.instance.currentUser?.id;
    setState(() => _isSigningOutOtherSessions = true);

    try {
      await _sessionService.signOutAllOtherSessions();
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != currentUserId) return;
      _showSuccessSnackbar('Signed out of all other sessions.');
      await _loadActiveSessions();
    } catch (e) {
      if (!mounted) return;
      if (AuthService.instance.currentUser?.id != currentUserId) return;
      _showErrorSnackbar('Failed to sign out of other sessions.');
    } finally {
      if (mounted) {
        setState(() => _isSigningOutOtherSessions = false);
      }
    }
  }

  Future<bool?> _showSignOutConfirmationDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Sign out of all other sessions?',
          style: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'This will revoke active logins on your other devices. Your current session will remain active.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF5E574E),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w500,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF235DB8),
            ),
            child: Text(
              'Sign Out Others',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showDiscardChangesDialog({BuildContext? dialogContext}) {
    final targetContext = dialogContext ?? context;
    return showDialog<bool>(
      context: targetContext,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Discard unsaved profile changes?',
          style: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'You have unsaved changes in your profile details. Leaving now will discard your modifications.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF5E574E),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Keep Editing',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w500,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
            ),
            child: Text(
              'Discard Changes',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (ProfilePage.checkUnsavedChanges != null) {
      ProfilePage.checkUnsavedChanges = null;
      ProfilePage.confirmDiscardChanges = null;
    }

    _firstNameController.removeListener(_onFieldChanged);
    _lastNameController.removeListener(_onFieldChanged);
    _phoneController.removeListener(_onFieldChanged);
    _newPasswordController.removeListener(_onPasswordChanged);
    _confirmPasswordController.removeListener(_onPasswordChanged);
    _currentPasswordController.removeListener(_onPasswordChanged);

    UserProfileService.instance.removeListener(_onUserProfileServiceChanged);
    AuthService.instance.removeListener(_onAuthServiceChanged);

    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _showSuccessSnackbar(String message) {
    final sm = ScaffoldMessenger.of(context);
    sm.clearSnackBars();
    sm.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showInfoSnackbar(String message) {
    final sm = ScaffoldMessenger.of(context);
    sm.clearSnackBars();
    sm.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.info_outline_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showErrorSnackbar(String message) {
    final sm = ScaffoldMessenger.of(context);
    sm.clearSnackBars();
    sm.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFFCA5A5),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF7F1D1D),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  int _calculatePasswordStrength(String password) {
    if (password.isEmpty) return 0;
    int score = 0;
    if (password.length >= 8) score++;
    if (password.length >= 10 && RegExp(r'[A-Z]').hasMatch(password)) score++;
    if (RegExp(r'[0-9]').hasMatch(password)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;
    return score;
  }

  String _passwordStrengthLabel(int score) {
    switch (score) {
      case 0:
        return 'Empty';
      case 1:
        return 'Weak';
      case 2:
        return 'Fair';
      case 3:
        return 'Good';
      case 4:
        return 'Strong';
      default:
        return 'Weak';
    }
  }

  Color _passwordStrengthColor(int score) {
    switch (score) {
      case 0:
        return const Color(0xFFE5E7EB);
      case 1:
        return const Color(0xFFDC2626);
      case 2:
        return const Color(0xFFD97706);
      case 3:
        return const Color(0xFF2563EB);
      case 4:
        return const Color(0xFF1F7A46);
      default:
        return const Color(0xFFE5E7EB);
    }
  }

  bool get _isPasswordFormValid {
    final cur = _currentPasswordController.text;
    final pwd = _newPasswordController.text;
    final conf = _confirmPasswordController.text;
    return cur.isNotEmpty && pwd.length >= 8 && pwd == conf && !_isUpdatingPassword;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_hasUnsavedProfileChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldDiscard = await _showDiscardChangesDialog();
        if (shouldDiscard == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 16,
          child: SingleChildScrollView(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isStacked = constraints.maxWidth < 980;

                if (isStacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPersonalInfoCard(),
                      const SizedBox(height: 22),
                      _buildActiveSessionsCard(),
                      const SizedBox(height: 22),
                      _buildChangePasswordCard(),
                      const SizedBox(height: 22),
                      _buildNotificationSettingsCard(),
                      const SizedBox(height: 22),
                      _buildDangerZoneCard(),
                      const SizedBox(height: 32),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Personal Information & Active Sessions
                    Expanded(
                      flex: 11,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildPersonalInfoCard(),
                          const SizedBox(height: 22),
                          _buildActiveSessionsCard(),
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                    const SizedBox(width: 22),

                    // Right Column: Change Password, Notifications & Danger Zone
                    Expanded(
                      flex: 7,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildChangePasswordCard(),
                          const SizedBox(height: 22),
                          _buildNotificationSettingsCard(),
                          const SizedBox(height: 22),
                          _buildDangerZoneCard(),
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // ========================================================
  // 1. PERSONAL INFORMATION CARD
  // ========================================================
  Widget _buildPersonalInfoCard() {
    final currentProfile = UserProfileService.instance.currentProfile;
    final authUser = AuthService.instance.currentUser;
    final initials = currentProfile?.initials ?? 'TS';
    final avatarUrl = currentProfile?.avatarUrl;

    final isEmailVerified = authUser?.emailConfirmedAt != null ||
        authUser?.confirmedAt != null ||
        authUser?.userMetadata?['email_verified'] == true;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Personal Information',
                        style: GoogleFonts.inter(
                          fontSize: 24,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (_hasUnsavedProfileChanges)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.edit_note_rounded,
                              size: 14,
                              color: Color(0xFFD97706),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Unsaved changes',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF92400E),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3ECE1),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE8DFD3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.check_rounded,
                              size: 13,
                              color: Color(0xFF8A8275),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'All changes saved',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF8A8275),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (_isLoadingProfile)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF8A6034),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),

          if (_profileError != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFB91C1C),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Could not load profile: $_profileError',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFFB91C1C),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadUserProfile,
                    child: Text(
                      'Retry',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFB91C1C),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Avatar Photo & Action Buttons
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(34),
                child: Container(
                  width: 68,
                  height: 68,
                  color: const Color(0xFF1E1C1A),
                  child: (avatarUrl != null && avatarUrl.isNotEmpty)
                      ? Image.network(
                          avatarUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Center(
                            child: Text(
                              initials,
                              style: GoogleFonts.inter(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        )
                      : Center(
                          child: Text(
                            initials,
                            style: GoogleFonts.inter(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        // Upload Photo Button (Disabled per Phase 4: no dedicated avatar storage bucket exists)
                        Tooltip(
                          message:
                              'Profile photo upload requires a dedicated avatar storage bucket and policies to be configured on the server.',
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3ECE1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE8DFD3)),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.file_upload_outlined,
                                  size: 16,
                                  color: Color(0xFF8A8275),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Upload photo',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFF8A8275),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Remove Button (Disabled per Phase 4)
                        Tooltip(
                          message:
                              'Profile photo removal is currently unavailable.',
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE8DFD3)),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Text(
                              'Remove',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFFB5ADA0),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Dedicated avatar bucket is not configured. Profile photo storage is disabled.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF8A8275),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // First Name & Last Name (Row)
          Row(
            children: [
              Expanded(
                child: _buildFormField(
                  label: 'First Name',
                  controller: _firstNameController,
                  hintText: 'Enter first name',
                  readOnly: _isSavingProfile,
                  errorText:
                      (_firstNameController.text.trim().isEmpty && _hasUnsavedProfileChanges)
                          ? 'First name cannot be blank.'
                          : null,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildFormField(
                  label: 'Last Name',
                  controller: _lastNameController,
                  hintText: 'Enter last name',
                  readOnly: _isSavingProfile,
                  errorText:
                      (_lastNameController.text.trim().isEmpty && _hasUnsavedProfileChanges)
                          ? 'Last name cannot be blank.'
                          : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Email Address with verified badge from Supabase Auth
          _buildFormField(
            label: 'Email Address',
            controller: _emailController,
            readOnly: true,
            hintText: 'user@threadstock.app',
            helperText: 'Managed by authentication provider.',
            suffixWidget: _buildEmailVerifiedBadge(isEmailVerified),
          ),
          const SizedBox(height: 18),

          // Phone Number
          _buildFormField(
            label: 'Phone Number',
            controller: _phoneController,
            hintText: '+1 555-0199',
            readOnly: _isSavingProfile,
            errorText:
                (_phoneController.text.trim().isNotEmpty && !_isPhoneValid)
                    ? 'Invalid phone number format.'
                    : null,
          ),
          const SizedBox(height: 24),

          // Save Details Button
          Align(
            alignment: Alignment.centerRight,
            child: Tooltip(
              message: _saveDetailsTooltip,
              child: Container(
                decoration: BoxDecoration(
                  color: _isSaveDetailsEnabled
                      ? const Color(0xFF1E1C1A)
                      : const Color(0xFF9CA3AF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _isSavingProfile ? null : _handleSavePersonalDetails,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                      child: _isSavingProfile
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Save Details',
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailVerifiedBadge(bool isVerified) {
    if (isVerified) {
      return Container(
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFEBF6EE),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFC8E6D0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_outline_rounded,
              size: 14,
              color: Color(0xFF1F7A46),
            ),
            const SizedBox(width: 5),
            Text(
              'Verified',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1F7A46),
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 14,
              color: Color(0xFFD97706),
            ),
            const SizedBox(width: 5),
            Text(
              'Unverified',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFD97706),
              ),
            ),
          ],
        ),
      );
    }
  }

  // ========================================================
  // 2. ACTIVE SESSIONS CARD
  // ========================================================
  Widget _buildActiveSessionsCard() {
    final hasOtherSessions = _activeSessions.any((s) => !s.isCurrentSession);

    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header + Sign out all
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Active Sessions',
                  style: GoogleFonts.inter(
                    fontSize: 24,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
              if (hasOtherSessions) ...[
                const SizedBox(width: 8),
                if (_isSigningOutOtherSessions)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF235DB8),
                    ),
                  )
                else
                  InkWell(
                    onTap: (_isLoadingSessions ||
                            !_sessionService.canExecuteBulkSignOut)
                        ? null
                        : _handleSignOutAllOtherSessions,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'Sign out of all other sessions',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF235DB8),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Active sessions are verified via Supabase Auth and server session RPCs. You can sign out an individual remote device below or revoke all other sessions at once.',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 18),

          if (_isLoadingSessions)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF8A6034),
                  ),
                ),
              ),
            )
          else if (_sessionsError != null)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFDF4F4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF5C6CB)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFB33A2B),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Unable to load active sessions. Please try again.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF721C24),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadActiveSessions,
                    child: Text(
                      'Retry',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFB33A2B),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (_activeSessions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No active sessions found.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF7E766B),
                ),
              ),
            )
          else
            ..._activeSessions.asMap().entries.map((entry) {
              final index = entry.key;
              final session = entry.value;
              return Padding(
                padding: EdgeInsets.only(
                  bottom: index < _activeSessions.length - 1 ? 12 : 0,
                ),
                child: _buildSessionRow(session),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildSessionRow(UserSession session) {
    final isCurrent = session.isCurrentSession;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isCurrent
            ? const Color(0xFFFAF5ED).withOpacity(0.85)
            : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isCurrent
              ? const Color(0xFFEADBCA)
              : const Color(0xFFE8DFD3),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: isCurrent
                  ? const Color(0xFFF3ECE1)
                  : const Color(0xFFF7EFE4),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isCurrent
                    ? const Color(0xFFE4D7C8)
                    : const Color(0xFFE8DFD3),
              ),
            ),
            child: Center(
              child: Icon(
                session.deviceIcon,
                size: 20,
                color: const Color(0xFF8A6034),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        session.safeDeviceLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF3E6),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: const Color(0xFFDCCFBD),
                          ),
                        ),
                        child: Text(
                          'This device',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF8A6034),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${session.browserLabel} • ${session.formattedIp} • Last active: ${session.formattedLastActive()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isCurrent)
            Text(
              'Current',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF7E766B),
              ),
            )
          else
            Builder(
              builder: (context) {
                final isRevoking = _revokingSessionIds.contains(
                  session.sessionId,
                );
                return Tooltip(
                  message: 'Sign out ${session.safeDeviceLabel}',
                  child: OutlinedButton(
                    key: ValueKey('sign_out_session_${session.sessionId}'),
                    onPressed: (isRevoking || _isSigningOutOtherSessions)
                        ? null
                        : () => _handleSignOutSession(session),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB33A2B),
                      side: const BorderSide(color: Color(0xFFE8DFD3)),
                      backgroundColor: const Color(0xFFFDF8F2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    child: isRevoking
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFFB33A2B),
                            ),
                          )
                        : Text(
                            'Sign out',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ========================================================
  // 3. CHANGE PASSWORD CARD
  // ========================================================
  Widget _buildChangePasswordCard() {
    final strength = _calculatePasswordStrength(_newPasswordController.text);
    final strengthLabel = _passwordStrengthLabel(strength);
    final strengthColor = _passwordStrengthColor(strength);

    final showNewPassShortHint = _newPasswordController.text.isNotEmpty &&
        _newPasswordController.text.length < 8;
    final showMismatchError = _confirmPasswordController.text.isNotEmpty &&
        _newPasswordController.text != _confirmPasswordController.text;

    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Change Password',
            style: GoogleFonts.inter(
              fontSize: 24,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 20),

          // Current Password
          _buildPasswordField(
            label: 'Current Password',
            controller: _currentPasswordController,
            hintText: 'Enter current password',
            obscure: _obscureCurrentPassword,
            readOnly: _isUpdatingPassword,
            onToggleObscure: () {
              setState(
                () => _obscureCurrentPassword = !_obscureCurrentPassword,
              );
            },
          ),
          const SizedBox(height: 18),

          // New Password
          _buildPasswordField(
            label: 'New Password',
            controller: _newPasswordController,
            hintText: 'Minimum 8 characters',
            obscure: _obscureNewPassword,
            readOnly: _isUpdatingPassword,
            errorText: showNewPassShortHint
                ? 'Password must be at least 8 characters long.'
                : null,
            onToggleObscure: () {
              setState(() => _obscureNewPassword = !_obscureNewPassword);
            },
          ),
          const SizedBox(height: 10),

          // Dynamic Password Strength Bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Password strength:',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF7A7267),
                ),
              ),
              Text(
                strengthLabel,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: strengthColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: List.generate(4, (index) {
              final isFilled = index < strength;
              return Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: index < 3 ? 6 : 0),
                  decoration: BoxDecoration(
                    color: isFilled ? strengthColor : const Color(0xFFE5E7EB),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 18),

          // Confirm New Password
          _buildPasswordField(
            label: 'Confirm New Password',
            controller: _confirmPasswordController,
            hintText: 'Re-enter new password',
            obscure: _obscureConfirmPassword,
            readOnly: _isUpdatingPassword,
            errorText: showMismatchError ? 'Passwords do not match.' : null,
            onToggleObscure: () {
              setState(
                () => _obscureConfirmPassword = !_obscureConfirmPassword,
              );
            },
          ),
          const SizedBox(height: 24),

          // Update Password Button
          Align(
            alignment: Alignment.centerRight,
            child: Tooltip(
              message: _updatePasswordTooltip,
              child: Container(
                decoration: BoxDecoration(
                  color: _isPasswordFormValid
                      ? const Color(0xFF1E1C1A)
                      : const Color(0xFF9CA3AF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _isPasswordFormValid ? _handleUpdatePassword : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      child: _isUpdatingPassword
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Update Password',
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 4. NOTIFICATION SETTINGS CARD
  // ========================================================
  Widget _buildNotificationSettingsCard() {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Notification Settings',
            style: GoogleFonts.inter(
              fontSize: 24,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Operational push notifications and email alerting delivery infrastructure are under development. Notification preferences are not active in V1.',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF6B6358),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),

          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF5ED),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE8DFD3)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.notifications_off_outlined,
                  size: 20,
                  color: Color(0xFF8A6034),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Notification channels unavailable in V1',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF5E574E),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEADBCA),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Unavailable in V1',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF634620),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 5. DANGER ZONE CARD
  // ========================================================
  Widget _buildDangerZoneCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFCA5A5), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFDC2626).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.delete_forever_outlined,
                  color: Color(0xFFDC2626),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Danger Zone',
                      style: GoogleFonts.inter(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                    Text(
                      'Account closure & ownership protection',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF7F1D1D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Self-service account deletion is currently restricted to safeguard tenant ownership, '
            'membership handling, and immutable inventory ledger audit history. '
            'To transfer ownership or close your account, contact your organization administrator or ThreadStock support.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B7280),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.lock_outline_rounded, size: 16),
            label: const Text('Delete Account (Restricted)'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF9CA3AF),
              disabledForegroundColor: const Color(0xFF9CA3AF),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // FORM FIELD HELPERS
  // ========================================================
  Widget _buildFormField({
    required String label,
    required TextEditingController controller,
    String? hintText,
    String? helperText,
    String? errorText,
    bool readOnly = false,
    Widget? suffixWidget,
  }) {
    final hasError = errorText != null && errorText.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF5E574E),
              ),
            ),
            if (helperText != null)
              Text(
                helperText,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF8A8275),
                ),
              ),
          ],
        ),
        const SizedBox(height: 7),
        Container(
          decoration: BoxDecoration(
            color: readOnly ? const Color(0xFFF9FAFB) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hasError
                  ? const Color(0xFFFCA5A5)
                  : (readOnly
                      ? const Color(0xFFE5E7EB)
                      : const Color(0xFFDFD4C5)),
              width: hasError ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  readOnly: readOnly,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: readOnly
                        ? const Color(0xFF6B7280)
                        : const Color(0xFF1E1C1A),
                  ),
                  decoration: InputDecoration(
                    hintText: hintText,
                    hintStyle: GoogleFonts.inter(
                      fontSize: 14,
                      color: const Color(0xFF9CA3AF),
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              ?suffixWidget,
            ],
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 5),
          Text(
            errorText,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFFB91C1C),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPasswordField({
    required String label,
    required TextEditingController controller,
    required bool obscure,
    required VoidCallback onToggleObscure,
    String? hintText,
    String? errorText,
    bool readOnly = false,
  }) {
    final hasError = errorText != null && errorText.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF5E574E),
          ),
        ),
        const SizedBox(height: 7),
        Container(
          decoration: BoxDecoration(
            color: readOnly ? const Color(0xFFF9FAFB) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hasError
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFDFD4C5),
              width: hasError ? 1.3 : 1.0,
            ),
          ),
          child: TextField(
            controller: controller,
            obscureText: obscure,
            readOnly: readOnly,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              letterSpacing: obscure && controller.text.isNotEmpty ? 2.0 : 0.0,
              color: const Color(0xFF1E1C1A),
            ),
            decoration: InputDecoration(
              hintText: hintText,
              hintStyle: GoogleFonts.inter(
                fontSize: 14,
                letterSpacing: 0.0,
                color: const Color(0xFF9CA3AF),
              ),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              suffixIcon: IconButton(
                icon: Icon(
                  obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                  color: const Color(0xFF8A8275),
                ),
                onPressed: onToggleObscure,
                splashRadius: 18,
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 5),
          Text(
            errorText,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFFB91C1C),
            ),
          ),
        ],
      ],
    );
  }
}
