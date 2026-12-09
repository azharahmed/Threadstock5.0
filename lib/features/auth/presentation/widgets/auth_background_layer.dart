import 'package:flutter/material.dart';

/// Full-screen cinematic background layer with warm walnut/amber gradient overlay
/// and subtle mouse parallax translation.
class AuthBackgroundLayer extends StatelessWidget {
  const AuthBackgroundLayer({super.key});

  static const String assetPath = 'Assets/loginBG/BG.png';

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Full cinematic background image at natural vibrancy
          Image.asset(
            assetPath,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stackTrace) {
              // Elegant fallback background if asset loading has an issue
              return Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF261D16),
                      Color(0xFF19130F),
                      Color(0xFF0F0B08),
                    ],
                  ),
                ),
              );
            },
          ),

          // 2. Ultra-subtle vignette on the left to ensure crisp white text contrast
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.black.withValues(alpha: 0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
