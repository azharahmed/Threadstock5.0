import 'package:flutter/material.dart';

/// A robust image rendering widget for ThreadStock that handles:
/// - Supabase Storage / remote URLs (`https://...` or `http://...`)
/// - Local Flutter assets (`Assets/...`)
/// - DPR-aware memory decode capping (`cacheWidth` / `cacheHeight`) so large
///   product photos never decode full 4K bitmaps into small POS thumbnails
/// - `gaplessPlayback` so signed-URL refreshes never flicker
/// - Graceful empty and error fallbacks
class SafeImage extends StatelessWidget {
  const SafeImage({
    super.key,
    required this.source,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.fallbackIcon = Icons.image_outlined,
    this.fallbackColor = const Color(0xFFF1F5F9),
    this.iconColor = const Color(0xFF94A3B8),
    this.fallback,
    this.cacheWidth,
    this.cacheHeight,
    this.filterQuality = FilterQuality.medium,
    this.gaplessPlayback = true,
  });

  final String? source;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final IconData fallbackIcon;
  final Color fallbackColor;
  final Color iconColor;
  final Widget? fallback;
  final int? cacheWidth;
  final int? cacheHeight;
  final FilterQuality filterQuality;
  final bool gaplessPlayback;

  static const int _maxAutoDecodeDimension = 2048;

  /// Computes aspect-ratio-preserving DPR-aware decode dimensions so small
  /// thumbnails do not allocate multi-megabyte full-resolution RGBA textures.
  static ({int? cacheWidth, int? cacheHeight}) resolveDecodeDimensions({
    required double? width,
    required double? height,
    required double devicePixelRatio,
    int? explicitCacheWidth,
    int? explicitCacheHeight,
  }) {
    if (explicitCacheWidth != null || explicitCacheHeight != null) {
      return (
        cacheWidth: explicitCacheWidth,
        cacheHeight: explicitCacheHeight,
      );
    }

    final dpr = (devicePixelRatio.isFinite && devicePixelRatio > 0)
        ? devicePixelRatio
        : 1.0;
    final hasWidth = width != null && width.isFinite && width > 0;
    final hasHeight = height != null && height.isFinite && height > 0;

    int clampPx(double logicalPx) =>
        (logicalPx * dpr).round().clamp(1, _maxAutoDecodeDimension);

    if (hasWidth && hasHeight) {
      // Cap only the larger axis to preserve natural aspect ratio while
      // bounding decoded memory for both BoxFit.cover and BoxFit.contain.
      return width >= height
          ? (cacheWidth: clampPx(width), cacheHeight: null)
          : (cacheWidth: null, cacheHeight: clampPx(height));
    }
    if (hasWidth) {
      return (cacheWidth: clampPx(width), cacheHeight: null);
    }
    if (hasHeight) {
      return (cacheWidth: null, cacheHeight: clampPx(height));
    }
    return (cacheWidth: null, cacheHeight: null);
  }

  @override
  Widget build(BuildContext context) {
    final src = source?.trim();

    Widget placeholder() {
      if (fallback != null) return fallback!;
      return Container(
        width: width,
        height: height,
        color: fallbackColor,
        alignment: Alignment.center,
        child: Icon(
          fallbackIcon,
          size: (width != null && height != null)
              ? (width! < height! ? width! * 0.45 : height! * 0.45).clamp(
                  16.0,
                  48.0,
                )
              : 24,
          color: iconColor,
        ),
      );
    }

    if (src == null || src.isEmpty) {
      return borderRadius != null
          ? ClipRRect(borderRadius: borderRadius!, child: placeholder())
          : placeholder();
    }

    final decode = resolveDecodeDimensions(
      width: width,
      height: height,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
      explicitCacheWidth: cacheWidth,
      explicitCacheHeight: cacheHeight,
    );

    Widget imageWidget;
    if (src.startsWith('http://') || src.startsWith('https://')) {
      imageWidget = Image.network(
        src,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: decode.cacheWidth,
        cacheHeight: decode.cacheHeight,
        filterQuality: filterQuality,
        gaplessPlayback: gaplessPlayback,
        errorBuilder: (context, error, stackTrace) => placeholder(),
      );
    } else {
      imageWidget = Image.asset(
        src,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: decode.cacheWidth,
        cacheHeight: decode.cacheHeight,
        filterQuality: filterQuality,
        gaplessPlayback: gaplessPlayback,
        errorBuilder: (context, error, stackTrace) => placeholder(),
      );
    }

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: imageWidget);
    }
    return imageWidget;
  }
}
