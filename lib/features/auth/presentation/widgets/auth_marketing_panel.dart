import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/threadstock_typography.dart';
import 'auth_feature_cards.dart';

/// Left-hand marketing panel containing brand identity, hero typography,
/// large translucent cream feature cards, and desktop value propositions matching Reference 2.
class AuthMarketingPanel extends StatelessWidget {
  const AuthMarketingPanel({super.key, required this.entranceProgress});

  /// 0.0 -> 1.0 initial page load entrance animation factor.
  final double entranceProgress;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isCompactDesktop = size.width < 1400;
    final isWideDesktop = size.width >= 1550;
    final headlineSize = isCompactDesktop ? 44.0 : 54.0;
    final panelMaxWidth = isWideDesktop
        ? 710.0
        : isCompactDesktop
        ? 550.0
        : 640.0;

    final mediaQuery = MediaQuery.maybeOf(context);
    final isReducedMotion = mediaQuery?.disableAnimations ?? false;
    final isAccessibleNav = mediaQuery?.accessibleNavigation ?? false;

    // Requirement 4: Guaranteed visibility fallback if animation is stalled
    final rawProgress = (isReducedMotion || isAccessibleNav)
        ? 1.0
        : entranceProgress;
    final effectiveProgress = (rawProgress <= 0.0)
        ? 1.0
        : rawProgress.clamp(0.0, 1.0);
    final entranceTranslation = (1.0 - effectiveProgress) * 10.0;
    final opacity = effectiveProgress;

    return Transform.translate(
      offset: Offset(0, entranceTranslation),
      child: Opacity(
        opacity: opacity,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: panelMaxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Top Brand identity: Large standalone logo mark (no text wordmark)
              Image.asset(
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
                      color: Color(0xFFD4AF37),
                      size: 48,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 2. Pillar Sub-bar
              Text(
                'INVENTORY  ·  INTELLIGENCE  ·  GROWTH',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.8,
                  color: const Color(0xFFD4AF37).withValues(alpha: 0.92),
                ),
              ),
              const SizedBox(height: 18),

              // 3. Hero Heading with rich golden accent
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Run your retail\nbusiness with ',
                      style: ThreadStockTypography.editorialDisplay(
                        fontSize: headlineSize,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFF6F1EA),
                        height: 1.05,
                        letterSpacing: -0.5,
                      ),
                    ),
                    TextSpan(
                      text: 'clarity.',
                      style: ThreadStockTypography.editorialDisplay(
                        fontSize: headlineSize,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFD4AF37),
                        fontStyle: FontStyle.italic,
                        height: 1.05,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Subtitle / Supporting copy (17-20px desktop target, warm cream)
              Text(
                'Inventory, sales, purchasing, transfers and insights —\nall in one beautiful system.',
                style: GoogleFonts.inter(
                  fontSize: isCompactDesktop ? 16.0 : 18.0,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFFEADBCE),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 28),

              // 5. Three Large Translucent Cream Feature Cards
              const AuthFeatureCards(),
            ],
          ),
        ),
      ),
    );
  }
}
