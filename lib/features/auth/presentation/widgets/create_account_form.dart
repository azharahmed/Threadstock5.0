import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/business/app_bootstrap_service.dart';
import '../../../../core/navigation/navigation_guard.dart';
import '../../../onboarding/data/onboarding_repository.dart';
import 'auth_error_formatter.dart';

/// Account registration form preserving real Supabase authentication,
/// validation constraints, and post-signup onboarding navigation.
class CreateAccountForm extends StatefulWidget {
  const CreateAccountForm({super.key, required this.onSwitchToSignIn});

  final VoidCallback onSwitchToSignIn;

  @override
  State<CreateAccountForm> createState() => _CreateAccountFormState();
}

class _CreateAccountFormState extends State<CreateAccountForm> {
  final _formKey = GlobalKey<FormState>();
  final _businessNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _businessNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleSignup() async {
    if (_isLoading) return;
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      final email = _emailController.text.trim();
      final password = _passwordController.text;
      final businessName = _businessNameController.text.trim();

      // Capture as part of signup state and pass/prefill into existing onboarding step
      OnboardingRepository.instance.setPendingBusinessName(businessName);

      final response = await AuthService.instance.signUp(
        email: email,
        password: password,
        fullName: businessName,
        businessName: businessName,
      );

      if (!mounted) return;

      if (response.session == null) {
        // Confirmation email required
        await NavigationGuard.safePushReplacementNamed(
          context,
          AppRoutes.checkEmail,
          arguments: email,
          source: 'CreateAccountForm._handleSignup.checkEmail',
        );
      } else {
        // Active session established -> bootstrap and route to onboarding / dashboard
        final bootstrap = await AppBootstrapService.bootstrap();
        if (!mounted) return;
        await NavigationGuard.safePushReplacementNamed(
          context,
          bootstrap.initialRoute,
          source: 'CreateAccountForm._handleSignup.sessionActive',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = AuthErrorFormatter.format(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryTextColor = ThreadStockTheme.graphite;
    const secondaryTextColor = Color(0xFF6B655B);
    const borderColor = Color(0xFFE5DDD0);
    const inputFillColor = Color(0xFFFBF8F3);

    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          key: const ValueKey('create_account_form_view'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_errorMessage != null) ...[
              _buildErrorBanner(_errorMessage!),
              const SizedBox(height: 14),
            ],

            // 1. Business Name
            _fieldLabel('Business Name', primaryTextColor),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('signup_business_name_input'),
              controller: _businessNameController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              style: GoogleFonts.inter(fontSize: 14, color: primaryTextColor),
              decoration: _inputDecoration(
                hint: 'e.g. Azhar Retail',
                prefixIcon: Icons.storefront_outlined,
                borderColor: borderColor,
                fillColor: inputFillColor,
                secondaryColor: secondaryTextColor,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Enter your business name.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),

            // 2. Email Address
            _fieldLabel('Email Address', primaryTextColor),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('signup_email_input'),
              controller: _emailController,
              autofillHints: const [AutofillHints.email],
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              style: GoogleFonts.inter(fontSize: 14, color: primaryTextColor),
              decoration: _inputDecoration(
                hint: 'merchant@domain.com',
                prefixIcon: Icons.mail_outline_rounded,
                borderColor: borderColor,
                fillColor: inputFillColor,
                secondaryColor: secondaryTextColor,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Enter your email address.';
                }
                if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(val.trim())) {
                  return 'Enter a valid email address.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),

            // 3. Password
            _fieldLabel('Password', primaryTextColor),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('signup_password_input'),
              controller: _passwordController,
              autofillHints: const [AutofillHints.newPassword],
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.next,
              style: GoogleFonts.inter(fontSize: 14, color: primaryTextColor),
              decoration: _inputDecoration(
                hint: 'At least 8 characters',
                prefixIcon: Icons.lock_outline_rounded,
                borderColor: borderColor,
                fillColor: inputFillColor,
                secondaryColor: secondaryTextColor,
                suffix: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                    color: secondaryTextColor,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (val) {
                if (val == null || val.isEmpty) {
                  return 'Enter a password.';
                }
                if (val.length < 8) {
                  return 'Password must be at least 8 characters.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),

            // 4. Confirm Password
            _fieldLabel('Confirm Password', primaryTextColor),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('signup_confirm_password_input'),
              controller: _confirmPasswordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _handleSignup(),
              style: GoogleFonts.inter(fontSize: 14, color: primaryTextColor),
              decoration: _inputDecoration(
                hint: 'Re-enter your password',
                prefixIcon: Icons.lock_reset_rounded,
                borderColor: borderColor,
                fillColor: inputFillColor,
                secondaryColor: secondaryTextColor,
              ),
              validator: (val) {
                if (val != _passwordController.text) {
                  return 'Passwords do not match.';
                }
                return null;
              },
            ),
            const SizedBox(height: 24),

            // Primary CTA: Create Account →
            SizedBox(
              height: 52,
              child: ElevatedButton(
                key: const Key('signup_submit_button'),
                onPressed: _isLoading ? null : _handleSignup,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B1917),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFF282522),
                  elevation: 2,
                  shadowColor: Colors.black.withValues(alpha: 0.18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Text(
                        'Create Account   →',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 18),

            // Link back to Sign In (Single instance)
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Already have an account? ',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: secondaryTextColor,
                    ),
                  ),
                  GestureDetector(
                    key: const Key('signup_login_link'),
                    onTap: widget.onSwitchToSignIn,
                    child: Text(
                      'Sign in',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF9E783A),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldLabel(String label, Color color) {
    return Text(
      label,
      style: GoogleFonts.inter(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData prefixIcon,
    required Color borderColor,
    required Color fillColor,
    required Color secondaryColor,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(
        fontSize: 13.5,
        color: const Color(0xFFA39B8F),
      ),
      prefixIcon: Icon(prefixIcon, size: 18, color: const Color(0xFF7D756A)),
      suffixIcon: suffix,
      filled: true,
      fillColor: const Color(0xFFFAF7F2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE5DDD0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE5DDD0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFC7A76B), width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFF05252)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFF05252), width: 1.4),
      ),
    );
  }

  Widget _buildErrorBanner(String msg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFDE8E8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF8B4B4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.error_outline_rounded,
              color: Color(0xFF9B1C1C),
              size: 16,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              msg,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF9B1C1C),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
