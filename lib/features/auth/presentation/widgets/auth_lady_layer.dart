import 'package:flutter/material.dart';
import 'auth_parallax.dart';

/// Middle depth layer displaying the transparent lady PNG with smooth mouse parallax.
/// Positioned at the bottom between marketing copy and login panel with responsive scaling.
class AuthLadyLayer extends StatelessWidget {
  const AuthLadyLayer({super.key});

  static const String assetPath = 'Assets/loginBG/Lady.png';

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final height = size.height;

    // Responsive visibility: hide or scale on compact viewports to avoid any overlap
    if (width < 960 || height < 520) {
      return const SizedBox.shrink();
    }

    final scope = ParallaxScope.maybeOf(context);
    final parallaxOffset = scope?.ladyOffset ?? Offset.zero;

    // Height clamped to 75% - 84% of viewport (larger than feature cards)
    final ladyHeight = (height * 0.82).clamp(400.0, 820.0);

    // Responsive horizontal positioning:
    // Place her comfortably in the center-left space between marketing text and the glass card.
    final horizontalLeft = width >= 1500
        ? width * 0.44
        : width >= 1300
        ? width * 0.41
        : width * 0.38;

    return IgnorePointer(
      child: RepaintBoundary(
        child: Transform.translate(
          offset: parallaxOffset,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: horizontalLeft,
                bottom: 0,
                height: ladyHeight,
                child: Image.asset(
                  assetPath,
                  height: ladyHeight,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
