import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/auth/auth_service.dart';
import '../../core/business/app_bootstrap_service.dart';
import '../../core/navigation/navigation_guard.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';

/// Luxury splash / loading shell displayed while authoritative bootstrap is in progress.
///
/// Prevents premature rendering of onboarding steps (e.g. Step 1 or Step 4)
/// before the authoritative database status of the user's business is resolved.
class AppLoadingShell extends StatefulWidget {
  const AppLoadingShell({this.targetRoute, super.key});

  final String? targetRoute;

  @override
  State<AppLoadingShell> createState() => _AppLoadingShellState();
}

class _AppLoadingShellState extends State<AppLoadingShell> {
  bool _isResolving = false;
  bool _redirectScheduled = false;
  String? _errorMessage;
  Timer? _timeoutTimer;

  @override
  void initState() {
    super.initState();
    _resolveBootstrap();
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _resolveBootstrap() async {
    if (_isResolving || _redirectScheduled) return;
    setState(() {
      _isResolving = true;
      _errorMessage = null;
    });

    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && _isResolving && !_redirectScheduled) {
        setState(() {
          _isResolving = false;
          _errorMessage = "We couldn't finish loading your workspace.";
        });
      }
    });

    try {
      final String destination;
      final result = await AppBootstrapService.bootstrap();
      if (!mounted) return;

      if (result.initialRoute == AppRoutes.connectionError) {
        destination = AppRoutes.connectionError;
      } else if (!AuthService.instance.isAuthenticated) {
        destination = AppRoutes.login;
      } else if (result.isOnboardingComplete) {
        destination =
            widget.targetRoute != null &&
                !_isOnboardingRoute(widget.targetRoute!)
            ? widget.targetRoute!
            : AppRoutes.overview;
      } else {
        destination = result.initialRoute;
      }

      _timeoutTimer?.cancel();
      if (_redirectScheduled || !mounted) return;
      _redirectScheduled = true;
      try {
        await NavigationGuard.safePushReplacementNamed(
          context,
          destination,
          source: 'AppLoadingShell._resolveBootstrap',
        );
      } catch (_) {
        if (mounted) {
          setState(() {
            _isResolving = false;
            _redirectScheduled = false;
            _errorMessage = "We couldn't finish loading your workspace.";
          });
        }
      }
    } catch (e) {
      _timeoutTimer?.cancel();
      if (mounted) {
        setState(() {
          _isResolving = false;
          _errorMessage = "We couldn't finish loading your workspace.";
        });
      }
    }
  }

  bool _isOnboardingRoute(String route) {
    return route.startsWith('/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF141312) : ThreadStockTheme.ivory;
    final primaryTextColor = isDark
        ? const Color(0xFFF6F1EA)
        : ThreadStockTheme.graphite;
    final secondaryTextColor = isDark
        ? const Color(0xFFA69F94)
        : const Color(0xFF6B655B);

    return Scaffold(
      backgroundColor: bgColor,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: ThreadStockTheme.champagne.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: ThreadStockTheme.champagne.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  Icons.diamond_outlined,
                  color: ThreadStockTheme.champagne,
                  size: 28,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'THREADSTOCK',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 4,
                  color: primaryTextColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Preparing luxury workspace…',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: secondaryTextColor,
                ),
              ),
              const SizedBox(height: 32),
              if (_errorMessage != null) ...[
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFFB42318),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () {
                    _resolveBootstrap();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryTextColor,
                    side: const BorderSide(color: Color(0xFFDCCFBD)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Retry'),
                ),
              ] else ...[
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      ThreadStockTheme.champagne,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
