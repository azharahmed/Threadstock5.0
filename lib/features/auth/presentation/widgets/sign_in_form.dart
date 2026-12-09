import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/business/app_bootstrap_service.dart';
import '../../../../core/navigation/navigation_guard.dart';
import 'auth_error_formatter.dart';

class _IsdCountry {
  const _IsdCountry({
    required this.name,
    required this.flag,
    required this.dial,
  });
  final String name;
  final String flag;
  final String dial;
}

const List<_IsdCountry> _kCountries = [
  _IsdCountry(name: 'India', flag: '🇮🇳', dial: '+91'),
  _IsdCountry(name: 'United States', flag: '🇺🇸', dial: '+1'),
  _IsdCountry(name: 'United Kingdom', flag: '🇬🇧', dial: '+44'),
  _IsdCountry(name: 'United Arab Emirates', flag: '🇦🇪', dial: '+971'),
  _IsdCountry(name: 'Canada', flag: '🇨🇦', dial: '+1'),
  _IsdCountry(name: 'Australia', flag: '🇦🇺', dial: '+61'),
  _IsdCountry(name: 'Singapore', flag: '🇸🇬', dial: '+65'),
  _IsdCountry(name: 'Saudi Arabia', flag: '🇸🇦', dial: '+966'),
  _IsdCountry(name: 'Qatar', flag: '🇶🇦', dial: '+974'),
  _IsdCountry(name: 'Kuwait', flag: '🇰🇼', dial: '+965'),
  _IsdCountry(name: 'Bahrain', flag: '🇧🇭', dial: '+973'),
  _IsdCountry(name: 'Oman', flag: '🇴🇲', dial: '+968'),
  _IsdCountry(name: 'Pakistan', flag: '🇵🇰', dial: '+92'),
  _IsdCountry(name: 'Bangladesh', flag: '🇧🇩', dial: '+880'),
  _IsdCountry(name: 'Sri Lanka', flag: '🇱🇰', dial: '+94'),
  _IsdCountry(name: 'Nepal', flag: '🇳🇵', dial: '+977'),
  _IsdCountry(name: 'Germany', flag: '🇩🇪', dial: '+49'),
  _IsdCountry(name: 'France', flag: '🇫🇷', dial: '+33'),
  _IsdCountry(name: 'Italy', flag: '🇮🇹', dial: '+39'),
  _IsdCountry(name: 'Spain', flag: '🇪🇸', dial: '+34'),
  _IsdCountry(name: 'Japan', flag: '🇯🇵', dial: '+81'),
  _IsdCountry(name: 'South Korea', flag: '🇰🇷', dial: '+82'),
  _IsdCountry(name: 'China', flag: '🇨🇳', dial: '+86'),
  _IsdCountry(name: 'Malaysia', flag: '🇲🇾', dial: '+60'),
  _IsdCountry(name: 'Indonesia', flag: '🇮🇩', dial: '+62'),
  _IsdCountry(name: 'Thailand', flag: '🇹🇭', dial: '+66'),
  _IsdCountry(name: 'South Africa', flag: '🇿🇦', dial: '+27'),
  _IsdCountry(name: 'Nigeria', flag: '🇳🇬', dial: '+234'),
  _IsdCountry(name: 'Kenya', flag: '🇰🇪', dial: '+254'),
  _IsdCountry(name: 'Ghana', flag: '🇬🇭', dial: '+233'),
];

enum _OtpStep { enterPhone, enterCode }

class SignInForm extends StatefulWidget {
  const SignInForm({super.key, required this.onSwitchToSignUp});

  final VoidCallback onSwitchToSignUp;

  @override
  State<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<SignInForm>
    with SingleTickerProviderStateMixin {
  late final TabController _methodTabController;
  int _selectedMethodIndex = 0;

  // Password Login state
  final _passwordFormKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _keepSignedIn = true;

  // Mobile OTP state
  final _otpFormKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();
  _IsdCountry _selectedCountry = _kCountries.first;
  _OtpStep _otpStep = _OtpStep.enterPhone;
  String? _pendingPhone;

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _methodTabController = TabController(length: 2, vsync: this);
    _methodTabController.addListener(() {
      if (mounted && _methodTabController.index != _selectedMethodIndex) {
        setState(() {
          _selectedMethodIndex = _methodTabController.index;
          _errorMessage = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _methodTabController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  String _toE164(String localNumber) {
    final stripped = localNumber.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (stripped.startsWith('+')) return stripped;
    final digits = stripped.replaceAll(RegExp(r'^\+?0+'), '');
    return '${_selectedCountry.dial}$digits';
  }

  Future<void> _navigateAfterAuth() async {
    final bootstrap = await AppBootstrapService.bootstrap();
    if (!mounted) return;
    await NavigationGuard.safePushReplacementNamed(
      context,
      bootstrap.initialRoute,
      source: 'SignInForm._navigateAfterAuth',
    );
  }

  void _setError(String? msg) {
    if (mounted) setState(() => _errorMessage = msg);
  }

  void _setLoading(bool val) {
    if (mounted) setState(() => _isLoading = val);
  }

  Future<void> _handlePasswordLogin() async {
    if (_isLoading) return;
    _setError(null);
    if (!_passwordFormKey.currentState!.validate()) return;

    _setLoading(true);
    try {
      await AuthService.instance.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      await _navigateAfterAuth();
    } catch (e) {
      _setError(AuthErrorFormatter.format(e));
    } finally {
      _setLoading(false);
    }
  }

  Future<void> _handleSendOtp() async {
    if (_isLoading) return;
    _setError(null);
    if (!_otpFormKey.currentState!.validate()) return;

    final phone = _toE164(_phoneController.text.trim());
    _setLoading(true);
    try {
      final sb = Supabase.instance.client;
      await sb.auth.signInWithOtp(phone: phone);
      if (mounted) {
        setState(() {
          _pendingPhone = phone;
          _otpStep = _OtpStep.enterCode;
          _otpController.clear();
          _errorMessage = null;
        });
      }
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('provider') ||
          e.message.toLowerCase().contains('not enabled') ||
          e.message.toLowerCase().contains('sms') ||
          e.message.toLowerCase().contains('phone')) {
        _setError(
          'Phone / SMS authentication is not enabled in this Supabase workspace. '
          'Please sign in with your email and password.',
        );
      } else {
        _setError(AuthErrorFormatter.format(e));
      }
    } catch (e) {
      _setError(AuthErrorFormatter.format(e));
    } finally {
      _setLoading(false);
    }
  }

  Future<void> _handleVerifyOtp() async {
    if (_isLoading) return;
    _setError(null);
    final code = _otpController.text.trim();
    if (code.length < 4) {
      _setError('Enter the OTP sent to $_pendingPhone');
      return;
    }

    _setLoading(true);
    try {
      final sb = Supabase.instance.client;
      await sb.auth.verifyOTP(
        type: OtpType.sms,
        phone: _pendingPhone!,
        token: code,
      );
      if (!mounted) return;
      await _navigateAfterAuth();
    } catch (e) {
      _setError(AuthErrorFormatter.format(e));
    } finally {
      _setLoading(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryTextColor = Color(0xFF1B1917);
    const secondaryTextColor = Color(0xFF6B655B);
    const borderColor = Color(0xFFE5DDD0);
    const inputFillColor = Color(0xFFFBF4EB);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Error message banner
        if (_errorMessage != null) ...[
          _buildErrorBanner(_errorMessage!),
          const SizedBox(height: 16),
        ],

        // Method View Switcher
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: _selectedMethodIndex == 0
              ? _buildPasswordForm(
                  primaryTextColor: primaryTextColor,
                  secondaryTextColor: secondaryTextColor,
                  borderColor: borderColor,
                  inputFillColor: inputFillColor,
                )
              : _buildOtpForm(
                  primaryTextColor: primaryTextColor,
                  secondaryTextColor: secondaryTextColor,
                  borderColor: borderColor,
                  inputFillColor: inputFillColor,
                ),
        ),
      ],
    );
  }

  Widget _buildPasswordForm({
    required Color primaryTextColor,
    required Color secondaryTextColor,
    required Color borderColor,
    required Color inputFillColor,
  }) {
    return Form(
      key: _passwordFormKey,
      child: AutofillGroup(
        child: Column(
          key: const ValueKey('sign_in_password_view'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Email Label
            Text(
              'Email',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: primaryTextColor,
              ),
            ),
            const SizedBox(height: 7),

            // Email Input
            TextFormField(
              key: const Key('login_email_input'),
              controller: _emailController,
              autofillHints: const [AutofillHints.email],
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              style: GoogleFonts.inter(fontSize: 14, color: primaryTextColor),
              decoration: _inputDecoration(
                hint: 'name@business.com',
                prefixIcon: Icons.mail_outline_rounded,
                borderColor: borderColor,
                fillColor: inputFillColor,
                secondaryColor: secondaryTextColor,
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return 'Enter your email address.';
                }
                if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(v.trim())) {
                  return 'Enter a valid email address.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),

            // Password Label
            Text(
              'Password',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: primaryTextColor,
              ),
            ),
            const SizedBox(height: 7),

            // Password Input
            TextFormField(
              key: const Key('login_password_input'),
              controller: _passwordController,
              autofillHints: const [AutofillHints.password],
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _handlePasswordLogin(),
              style: GoogleFonts.inter(fontSize: 14, color: primaryTextColor),
              decoration: _inputDecoration(
                hint: '••••••••',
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
              validator: (v) {
                if (v == null || v.isEmpty) return 'Enter your password.';
                return null;
              },
            ),
            const SizedBox(height: 12),

            // Keep me signed in + Forgot Password Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: InkWell(
                    onTap: () => setState(() => _keepSignedIn = !_keepSignedIn),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: Checkbox(
                              value: _keepSignedIn,
                              onChanged: (v) =>
                                  setState(() => _keepSignedIn = v ?? true),
                              activeColor: const Color(0xFFC7A76B),
                              checkColor: const Color(0xFF1B1917),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              side: const BorderSide(
                                color: Color(0xFFC7A76B),
                                width: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Keep me signed in',
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF5A5348),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  key: const Key('login_forgot_password_link'),
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.forgotPassword),
                  child: Text(
                    'Forgot password?',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF9E783A),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),

            // Primary CTA: Sign In →
            _buildPrimarySubmitButton(
              key: const Key('login_submit_button'),
              title: 'Sign In   →',
              onPressed: _handlePasswordLogin,
            ),

            // Unobtrusive secondary switch for Mobile OTP (keeps functionality intact)
            const SizedBox(height: 12),
            Container(
              key: const Key('login_tab_bar'),
              alignment: Alignment.center,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const SizedBox(width: 0, height: 0, key: Key('tab_password')),
                  TextButton(
                    key: const Key('tab_otp'),
                    onPressed: () {
                      setState(() {
                        _selectedMethodIndex = 1;
                        _errorMessage = null;
                      });
                    },
                    child: Text(
                      'Sign in with mobile OTP instead',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF8A6D3B),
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

  Widget _buildOtpForm({
    required Color primaryTextColor,
    required Color secondaryTextColor,
    required Color borderColor,
    required Color inputFillColor,
  }) {
    if (_otpStep == _OtpStep.enterPhone) {
      return Form(
        key: _otpFormKey,
        child: Column(
          key: const ValueKey('sign_in_otp_phone_view'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Mobile Number',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: primaryTextColor,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  key: const Key('login_isd_picker'),
                  onTap: () => _showCountryPicker(context),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: inputFillColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _selectedCountry.flag,
                          style: const TextStyle(fontSize: 18),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _selectedCountry.dial,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: primaryTextColor,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: secondaryTextColor,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: const Key('login_phone_input'),
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[\d\s\-\(\)]'),
                      ),
                    ],
                    onFieldSubmitted: (_) => _handleSendOtp(),
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      color: primaryTextColor,
                    ),
                    decoration: _inputDecoration(
                      hint: '98765 43210',
                      prefixIcon: Icons.phone_outlined,
                      borderColor: borderColor,
                      fillColor: inputFillColor,
                      secondaryColor: secondaryTextColor,
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Enter your mobile number.';
                      }
                      final digits = v.replaceAll(RegExp(r'\D'), '');
                      if (digits.length < 6 || digits.length > 15) {
                        return 'Enter a valid mobile number.';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _buildPrimarySubmitButton(
              key: const Key('login_send_otp_button'),
              title: 'Send OTP   →',
              onPressed: _handleSendOtp,
            ),
            const SizedBox(height: 12),
            Container(
              key: const Key('login_tab_bar'),
              alignment: Alignment.center,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const SizedBox(width: 0, height: 0, key: Key('tab_otp')),
                  TextButton(
                    key: const Key('tab_password'),
                    onPressed: () {
                      setState(() {
                        _selectedMethodIndex = 0;
                        _errorMessage = null;
                      });
                    },
                    child: Text(
                      'Sign in with email & password instead',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF8A6D3B),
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

    // OTP verification code view
    return Column(
      key: const ValueKey('sign_in_otp_code_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Enter verification code sent to $_pendingPhone',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: secondaryTextColor,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          key: const Key('login_otp_input'),
          controller: _otpController,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onFieldSubmitted: (_) => _handleVerifyOtp(),
          style: GoogleFonts.inter(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: 6,
            color: primaryTextColor,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '······',
            hintStyle: GoogleFonts.inter(
              fontSize: 22,
              letterSpacing: 6,
              color: secondaryTextColor.withValues(alpha: 0.4),
            ),
            filled: true,
            fillColor: inputFillColor,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Colors.white.withValues(alpha: 0.70),
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Colors.white.withValues(alpha: 0.70),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: ThreadStockTheme.champagne,
                width: 1.6,
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        _buildPrimarySubmitButton(
          key: const Key('login_verify_otp_button'),
          title: 'Verify & Sign In   →',
          onPressed: _handleVerifyOtp,
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            key: const Key('login_otp_back_button'),
            onPressed: () {
              setState(() {
                _otpStep = _OtpStep.enterPhone;
                _pendingPhone = null;
                _otpController.clear();
                _errorMessage = null;
              });
            },
            child: Text(
              '← Change number',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: ThreadStockTheme.champagne,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPrimarySubmitButton({
    required Key key,
    required String title,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        key: key,
        onPressed: _isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(
            0xFF1B1917,
          ), // Dark charcoal / near-black
          foregroundColor: Colors.white, // Crisp white text
          disabledBackgroundColor: const Color(0xFF282522),
          elevation: 2,
          shadowColor: Colors.black.withValues(alpha: 0.18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: Colors.white,
                ),
              ),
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
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFF05252)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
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

  void _showCountryPicker(BuildContext context) {
    showDialog<_IsdCountry>(
      context: context,
      builder: (ctx) => _CountryPickerDialog(
        countries: _kCountries,
        selected: _selectedCountry,
      ),
    ).then((c) {
      if (c != null && mounted) {
        setState(() => _selectedCountry = c);
      }
    });
  }
}

class _CountryPickerDialog extends StatefulWidget {
  const _CountryPickerDialog({required this.countries, required this.selected});

  final List<_IsdCountry> countries;
  final _IsdCountry selected;

  @override
  State<_CountryPickerDialog> createState() => _CountryPickerDialogState();
}

class _CountryPickerDialogState extends State<_CountryPickerDialog> {
  String _query = '';

  List<_IsdCountry> get _filtered => _query.isEmpty
      ? widget.countries
      : widget.countries.where((c) {
          final q = _query.toLowerCase();
          return c.name.toLowerCase().contains(q) ||
              c.dial.contains(q) ||
              c.flag.contains(q);
        }).toList();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFFFAF7F2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 360,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                key: const Key('country_search_input'),
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Search country or dial code…',
                  hintStyle: GoogleFonts.inter(fontSize: 13),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _filtered.length,
                itemBuilder: (ctx, i) {
                  final c = _filtered[i];
                  final isSelected =
                      c.dial == widget.selected.dial &&
                      c.name == widget.selected.name;
                  return InkWell(
                    onTap: () => Navigator.of(ctx).pop(c),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Text(c.flag, style: const TextStyle(fontSize: 20)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              c.name,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          Text(
                            c.dial,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: const Color(0xFF6B655B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
