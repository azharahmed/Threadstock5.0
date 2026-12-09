import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reusable banner rendered when presenting a qualified, durable offline snapshot.
class InsightsCacheSnapshotBanner extends StatelessWidget {
  final DateTime cachedAt;
  final String? scopeLabel;
  final bool isCoverageQualified;

  const InsightsCacheSnapshotBanner({
    super.key,
    required this.cachedAt,
    this.scopeLabel,
    this.isCoverageQualified = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5F0),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.history_rounded, size: 16, color: Color(0xFF8C5E33)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Offline Cache Snapshot · Cached ${DateFormat.yMMMd().add_jm().format(cachedAt)} · Scope: ${scopeLabel ?? 'Scoped'} · Coverage: ${isCoverageQualified ? 'Qualified' : 'Unverified'}',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF6B6358),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Distinct categories of insights state conditions.
enum InsightsErrorKind {
  missingBusiness,
  authRequired,
  permissionDenied,
  transientError,
}

/// Authoritative error classifier distinguishing authentication failures,
/// role permission denials (403/42501), missing tenant context, and transient network errors.
InsightsErrorKind classifyInsightsError(Object error) {
  if (error is AuthException) {
    return InsightsErrorKind.authRequired;
  }
  final msg = error.toString().toLowerCase();
  if (msg.contains('401') ||
      msg.contains('unauthenticated') ||
      msg.contains('jwt expired') ||
      msg.contains('invalid refresh token') ||
      msg.contains('session expired') ||
      msg.contains('authentication required')) {
    return InsightsErrorKind.authRequired;
  }
  if (msg.contains('403') ||
      msg.contains('42501') ||
      msg.contains('permission denied') ||
      msg.contains('forbidden') ||
      msg.contains('insufficient_permissions') ||
      msg.contains('unauthorized permission')) {
    return InsightsErrorKind.permissionDenied;
  }
  return InsightsErrorKind.transientError;
}

/// Standardized card displayed when no active business tenant is selected.
class InsightsMissingBusinessCard extends StatelessWidget {
  final String featureName;

  const InsightsMissingBusinessCard({
    super.key,
    required this.featureName,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFF3ECE1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.business_center_outlined,
              size: 44,
              color: Color(0xFF8C5E33),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No Business Selected',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Please select or register an active business tenant to load $featureName.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B6358),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Standardized card displayed when authentication is required or session expired.
class InsightsAuthRequiredCard extends StatelessWidget {
  final VoidCallback? onSignIn;

  const InsightsAuthRequiredCard({
    super.key,
    this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFFEF3C7),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.vpn_key_outlined,
              size: 44,
              color: Color(0xFFB45309),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Authentication Required',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your session has expired or requires authentication. Please sign in again to continue.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B6358),
              height: 1.4,
            ),
          ),
          if (onSignIn != null) ...[
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: onSignIn,
              icon: const Icon(Icons.login, size: 16),
              label: Text('Sign In', style: GoogleFonts.inter(fontSize: 13)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181512),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Standardized card displayed when user role lacks authorization to access this insight.
class InsightsPermissionDeniedCard extends StatelessWidget {
  final String? featureName;

  const InsightsPermissionDeniedCard({
    super.key,
    this.featureName,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFFEE2E2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.lock_outline_rounded,
              size: 44,
              color: Color(0xFFDC2626),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Access Restricted: Insufficient Role Permissions',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your role does not have authorization to view ${featureName ?? 'this intelligence report'}. '
            'Please contact a store manager or administrator to request access.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B6358),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Standardized card displayed for transient network / execution errors with retry capability.
class InsightsTransientErrorCard extends StatelessWidget {
  final String title;
  final String errorMessage;
  final VoidCallback onRetry;

  const InsightsTransientErrorCard({
    super.key,
    required this.title,
    required this.errorMessage,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        children: [
          const Icon(Icons.error_outline_rounded, size: 40, color: Color(0xFFEF4444)),
          const SizedBox(height: 12),
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            errorMessage,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B6358)),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: Text('Retry', style: GoogleFonts.inter(fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181512),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
