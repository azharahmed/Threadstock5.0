import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/auth/auth_service.dart';
import '../../../core/auth/terminal_session_lock_service.dart';

/// Full-workspace re-authentication overlay displayed when a shared POS
/// terminal is locked manually or after inactivity (SEC-9).
class TerminalLockOverlay extends StatefulWidget {
  const TerminalLockOverlay({super.key});

  @override
  State<TerminalLockOverlay> createState() => _TerminalLockOverlayState();
}

class _TerminalLockOverlayState extends State<TerminalLockOverlay> {
  final TextEditingController _passwordController = TextEditingController();
  bool _isSubmitting = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitUnlock() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final result = await TerminalSessionLockService.instance.unlockWithPassword(
      _passwordController.text,
    );
    if (!mounted) return;
    if (result.unlocked || result.forcedSignOut) {
      _passwordController.clear();
      setState(() {
        _isSubmitting = false;
        _errorMessage = null;
      });
      return;
    }

    _passwordController.clear();
    setState(() {
      _isSubmitting = false;
      _errorMessage = result.errorMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final operatorEmail = user?.email ?? 'Active operator';
    final reason =
        TerminalSessionLockService.instance.lockReason ?? 'Terminal locked';

    return Material(
      color: const Color(0xEB181513),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFEADBCA)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 32,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6EFE6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE5D4BE)),
                        ),
                        child: const Icon(
                          Icons.lock_outline_rounded,
                          color: Color(0xFF8D6433),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Terminal Locked',
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              reason,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: const Color(0xFF6E665B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF6F0),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEBE2D5)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          size: 16,
                          color: Color(0xFF6E665B),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            operatorEmail,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('terminal_lock_password_field'),
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofocus: true,
                    enabled: !_isSubmitting,
                    onSubmitted: (_) => _submitUnlock(),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF181513),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Account Password',
                      hintText: 'Re-enter password to resume session',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        onPressed: () {
                          setState(() => _obscurePassword = !_obscurePassword);
                        },
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF991B1B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 42,
                    child: FilledButton(
                      key: const Key('terminal_lock_unlock_button'),
                      onPressed: _isSubmitting ? null : _submitUnlock,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Unlock Terminal',
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 40,
                    child: OutlinedButton.icon(
                      key: const Key('terminal_lock_sign_out_button'),
                      onPressed: _isSubmitting
                          ? null
                          : () => TerminalSessionLockService.instance
                              .switchCashierAndSignOut(),
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: Text(
                        'Switch Cashier / Sign Out',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF9E4738),
                        side: const BorderSide(color: Color(0xFFE5C8C2)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
