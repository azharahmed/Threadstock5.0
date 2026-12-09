import 'package:flutter/material.dart';

import '../widgets/auth_background_layer.dart';
import '../widgets/auth_glass_panel.dart';
import '../widgets/auth_marketing_panel.dart';
import '../widgets/auth_mode_switcher.dart';
import '../widgets/auth_parallax.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Redesigned ThreadStock Authentication Page featuring:
/// 1. Cinematic Background image layer with warm walnut/amber tones and mouse parallax.
/// 2. Transparent Lady PNG layer positioned bottom-center-left with responsive scaling and depth parallax.
/// 3. Real Flutter UI foreground containing brand marketing on the left and a glassmorphic login panel on the right.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.initialMode = AuthMode.signIn});

  final AuthMode initialMode;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _entranceAnimation;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );

    _entranceAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutCubic,
    );

    _entranceController.forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLogger.debug('AuthPage', 'build');
    final mediaQuery = MediaQuery.maybeOf(context);
    final isReducedMotion = mediaQuery?.disableAnimations ?? false;
    final isAccessibleNav = mediaQuery?.accessibleNavigation ?? false;

    return Scaffold(
      backgroundColor: const Color(0xFF19130F),
      body: AuthParallaxController(
        builder: (context) {
          return AnimatedBuilder(
            animation: _entranceAnimation,
            builder: (context, _) {
              // Evaluate progress dynamically on every animation frame
              final effectiveProgress = (isReducedMotion || isAccessibleNav)
                  ? 1.0
                  : _entranceAnimation.value;

              return LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final isDesktop = width >= 980;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // Layer 1: Cinematic Background Image with warm tone & subtle overlay
                      const AuthBackgroundLayer(),

                      // Layer 2: Real Flutter UI Foreground (Desktop two-column vs Mobile stacked)
                      if (isDesktop)
                        Align(
                          alignment: Alignment.center,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1580),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: (width >= 1500)
                                    ? 48.0
                                    : (width >= 1200)
                                    ? 36.0
                                    : 24.0,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Left Marketing Panel (~58%)
                                  Expanded(
                                    flex: 58,
                                    child: Center(
                                      child: SingleChildScrollView(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 24,
                                        ),
                                        child: AuthMarketingPanel(
                                          entranceProgress: effectiveProgress,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: (width >= 1500)
                                        ? 48.0
                                        : (width >= 1200)
                                        ? 36.0
                                        : 24.0,
                                  ),
                                  // Right Glass Auth Panel (~42%)
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: (width >= 1500)
                                          ? 485.0
                                          : (width >= 1200)
                                          ? 450.0
                                          : 420.0,
                                    ),
                                    child: Center(
                                      child: SingleChildScrollView(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 24,
                                        ),
                                        child: AuthGlassPanel(
                                          entranceProgress: effectiveProgress,
                                          initialMode: widget.initialMode,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        // Compact / Narrow viewports (< 980 px): full centered responsive form
                        SafeArea(
                          child: Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 24,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 460,
                                ),
                                child: AuthGlassPanel(
                                  entranceProgress: effectiveProgress,
                                  initialMode: widget.initialMode,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
