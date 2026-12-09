import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/auth/auth_service.dart';
import '../../core/business/app_bootstrap_service.dart';
import '../../core/navigation/navigation_guard.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';

/// Luxury Connection Error & Retry Page displayed when network or DNS is unavailable.
/// Never forces a logout or routes to onboarding on network failure.
class ConnectionErrorPage extends StatefulWidget {
  const ConnectionErrorPage({super.key});

  @override
  State<ConnectionErrorPage> createState() => _ConnectionErrorPageState();
}

class _ConnectionErrorPageState extends State<ConnectionErrorPage> {
  bool _isRetrying = false;
  String? _feedbackMessage;

  Future<void> _handleRetry() async {
    if (_isRetrying) return;
    setState(() {
      _isRetrying = true;
      _feedbackMessage = null;
    });

    try {
      final result = await AppBootstrapService.bootstrap();
      if (!mounted) return;

      if (result.initialRoute != AppRoutes.connectionError) {
        await NavigationGuard.safePushReplacementNamed(
          context,
          result.initialRoute,
          source: 'ConnectionErrorPage._handleRetry',
        );
      } else {
        setState(() {
          _isRetrying = false;
          _feedbackMessage =
              'Connection still unavailable. Please check your network and try again.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRetrying = false;
          _feedbackMessage =
              'Connection still unavailable. Please check your network and try again.';
        });
      }
    }
  }

  Future<void> _handleSignOut() async {
    setState(() {
      _isRetrying = true;
    });
    try {
      await AuthService.instance.signOut();
      if (!mounted) return;
      await NavigationGuard.safePushReplacementNamed(
        context,
        AppRoutes.login,
        source: 'ConnectionErrorPage._handleSignOut',
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _isRetrying = false;
        });
      }
    }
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: ThreadStockTheme.champagne.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: ThreadStockTheme.champagne.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  Icons.wifi_off_outlined,
                  color: ThreadStockTheme.champagne,
                  size: 30,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'THREADSTOCK',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 4,
                  color: primaryTextColor,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                "We couldn't connect to ThreadStock.",
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 24,
                  fontWeight: FontWeight.w500,
                  color: primaryTextColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Check your internet connection and try again.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: secondaryTextColor,
                ),
              ),
              if (_feedbackMessage != null) ...[
                const SizedBox(height: 16),
                Text(
                  _feedbackMessage!,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFFB42318),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 32),
              SizedBox(
                width: 220,
                height: 44,
                child: ElevatedButton(
                  onPressed: _isRetrying ? null : _handleRetry,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ThreadStockTheme.champagne,
                    foregroundColor: ThreadStockTheme.graphite,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _isRetrying
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              ThreadStockTheme.graphite,
                            ),
                          ),
                        )
                      : Text(
                          'Retry',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _isRetrying ? null : _handleSignOut,
                style: TextButton.styleFrom(
                  foregroundColor: secondaryTextColor,
                ),
                child: Text(
                  'Sign out and return to login',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
