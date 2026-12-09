import 'package:flutter/material.dart';

/// Provides smooth pointer-based parallax coordinates across the authentication layers.
class ParallaxScope extends InheritedWidget {
  const ParallaxScope({
    super.key,
    required this.normalizedOffset,
    required this.isMotionEnabled,
    required super.child,
  });

  /// Current interpolated pointer position: x and y in [-1.0, 1.0].
  final Offset normalizedOffset;
  final bool isMotionEnabled;

  static ParallaxScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ParallaxScope>();
  }

  static ParallaxScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No ParallaxScope found in context');
    return scope!;
  }

  /// Background translation: completely static (0, 0)
  Offset get backgroundOffset => Offset.zero;

  /// Lady translation: completely static (0, 0)
  Offset get ladyOffset => Offset.zero;

  /// Left marketing content translation: completely static (0, 0)
  Offset get leftContentOffset => Offset.zero;

  /// Right login panel translation: completely static (0, 0)
  Offset get loginPanelOffset => Offset.zero;

  @override
  bool updateShouldNotify(ParallaxScope oldWidget) {
    return normalizedOffset != oldWidget.normalizedOffset ||
        isMotionEnabled != oldWidget.isMotionEnabled;
  }
}

/// Static container that supplies neutral parallax coordinates (no pointer tracking).
class AuthParallaxController extends StatelessWidget {
  const AuthParallaxController({super.key, required this.builder});

  final Widget Function(BuildContext context) builder;

  @override
  Widget build(BuildContext context) {
    return ParallaxScope(
      normalizedOffset: Offset.zero,
      isMotionEnabled: false,
      child: builder(context),
    );
  }
}
