import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'auth_mode_switcher.dart';
import 'create_account_form.dart';
import 'sign_in_form.dart';

/// The primary foreground translucent authentication panel matching Reference 2.
/// Features warm champagne glassmorphism, circular ThreadStock logo, Title Case branding,
/// segmented mode switcher, warm translucent input fields, espresso primary CTA, and bottom account link.
class AuthGlassPanel extends StatefulWidget {
  const AuthGlassPanel({
    super.key,
    required this.entranceProgress,
    this.initialMode = AuthMode.signIn,
  });

  /// 0.0 -> 1.0 entrance progress from page animation controller.
  final double entranceProgress;

  /// Default starting auth mode (Sign In or Create Account).
  final AuthMode initialMode;

  @override
  State<AuthGlassPanel> createState() => _AuthGlassPanelState();
}

class _AuthGlassPanelState extends State<AuthGlassPanel> {
  late AuthMode _currentMode;

  @override
  void initState() {
    super.initState();
    _currentMode = widget.initialMode;
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.maybeOf(context);
    final isReducedMotion = mediaQuery?.disableAnimations ?? false;
    final isAccessibleNav = mediaQuery?.accessibleNavigation ?? false;

    // Requirement 4: If animation fails, is stalled, or reduced motion is enabled,
    // fall back to opacity = 1, offset = zero. Never leave the form permanently invisible.
    final rawProgress = (isReducedMotion || isAccessibleNav)
        ? 1.0
        : widget.entranceProgress;
    final effectiveProgress = (rawProgress <= 0.0)
        ? 1.0
        : rawProgress.clamp(0.0, 1.0);
    final entranceTranslation = (1.0 - effectiveProgress) * 12.0;
    final opacity = effectiveProgress;

    final screenWidth = mediaQuery?.size.width ?? 1200;
    final isCompact = screenWidth < 480;
    final horizontalPadding = isCompact ? 22.0 : 36.0;

    return Transform.translate(
      offset: Offset(0, entranceTranslation),
      child: Opacity(
        opacity: opacity,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(38),
              boxShadow: [
                // Soft ambient shadow matching reference
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 40,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(38),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 38,
                  ),
                  decoration: BoxDecoration(
                    // Frosted ultra-subtle porcelain glass
                    color: const Color(0xFFFFFDF9).withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(38),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.90),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Large centered ThreadStock Logo mark (no text wordmark)
                      Center(
                        child: Image.asset(
                          'Assets/logo_mark.png',
                          width: 68,
                          height: 68,
                          fit: BoxFit.contain,
                          errorBuilder: (ctx, err, stack) => Image.asset(
                            'Assets/Logo_No text.png',
                            width: 68,
                            height: 68,
                            fit: BoxFit.contain,
                            errorBuilder: (c, e, s) => Image.asset(
                              'Assets/logo.png',
                              width: 68,
                              height: 68,
                              fit: BoxFit.contain,
                              errorBuilder: (c2, e2, s2) => const Icon(
                                Icons.diamond_outlined,
                                color: Color(0xFFC7A76B),
                                size: 44,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2. Subtitle
                      Text(
                        _currentMode == AuthMode.signIn
                            ? 'Sign in to your business'
                            : 'Create your business account',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF6B655B),
                        ),
                      ),
                      const SizedBox(height: 22),

                      // 4. Segmented Mode Switcher: [ Sign In ] [ Create Account ]
                      AuthModeSwitcher(
                        currentMode: _currentMode,
                        onModeChanged: (mode) {
                          if (_currentMode != mode) {
                            setState(() => _currentMode = mode);
                          }
                        },
                      ),
                      const SizedBox(height: 24),

                      // 5. Form Body (Switch between Sign In and Create Account)
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) {
                          return Stack(
                            alignment: Alignment.topCenter,
                            children: <Widget>[
                              ...previousChildren,
                              ?currentChild,
                            ],
                          );
                        },
                        child: _currentMode == AuthMode.signIn
                            ? SignInForm(
                                key: const ValueKey('sign_in_form_container'),
                                onSwitchToSignUp: () {
                                  setState(
                                    () => _currentMode = AuthMode.createAccount,
                                  );
                                },
                              )
                            : CreateAccountForm(
                                key: const ValueKey(
                                  'create_account_form_container',
                                ),
                                onSwitchToSignIn: () {
                                  setState(
                                    () => _currentMode = AuthMode.signIn,
                                  );
                                },
                              ),
                      ),

                      // 6. Bottom Account CTA (Sign In mode only; Create Account has its own footer link below button)
                      if (_currentMode == AuthMode.signIn) ...[
                        const SizedBox(height: 22),
                        Center(
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _currentMode = AuthMode.createAccount;
                              });
                            },
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: "Don't have an account?  ",
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF6B655B),
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'Create your account',
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF9E783A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
