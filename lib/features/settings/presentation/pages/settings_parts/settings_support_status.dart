// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

extension _SettingsSupportStatus on _SettingsPageState {
  String _formatLocalTimestamp(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  // ========================================================
  // HELP & SUPPORT PANEL (Honest actions + zero dead cards)
  // ========================================================
  Widget _buildHelpPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tier 1: Middle Split Row (Technical Support & Recent Support Tickets)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left: Contact Technical Support Card (Honest read-only notice + real actions)
            Expanded(
              flex: 12,
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF7F2).withOpacity(0.92),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFE8DFD3),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF2A231A).withOpacity(0.04),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFAF6F0),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFFDECDB9),
                                  ),
                                ),
                                child: const Center(
                                  child: Icon(
                                    Icons.mail_outline_rounded,
                                    size: 19,
                                    color: Color(0xFFBA8A55),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Contact Technical Support',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF161412),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildReadOnlyPill('NOT CONNECTED'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildSettingsInfoNotice(
                      'In-app ticket submission is not yet connected to a live support backend. Copy the redacted diagnostics snapshot below and email support@threadstock.ai or contact your workspace administrator.',
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _copyRedactedDiagnostics,
                          icon: const Icon(
                            Icons.file_download_outlined,
                            size: 16,
                          ),
                          label: Text(
                            'Copy Redacted Diagnostics',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1E1C1A),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _copyTextWithFeedback(
                            'support@threadstock.ai',
                            'Copied support@threadstock.ai to clipboard.',
                          ),
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 15,
                            color: Color(0xFFBA8A55),
                          ),
                          label: Text(
                            'Copy Support Email',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white.withOpacity(0.85),
                            foregroundColor: const Color(0xFF1E1C1A),
                            side: const BorderSide(color: Color(0xFFDECDB9)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 18),

            // Right: Recent Support Tickets Card
            Expanded(
              flex: 11,
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF7F2).withOpacity(0.92),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFE8DFD3),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF2A231A).withOpacity(0.04),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAF6F0),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFDECDB9),
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.description_outlined,
                              size: 19,
                              color: Color(0xFFBA8A55),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'Recent Support Tickets',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF161412),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Track the status of your recent support requests.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF6B6358),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFEADBCA)),
                      ),
                      child: Text(
                        'Support ticketing is not yet connected to a live backend. No support tickets are recorded.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF6B6358),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Tier 2: Support Resources & Diagnostics (All interactive cards genuinely wired)
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.92),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withOpacity(0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF6F0),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFFDECDB9)),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 20,
                        color: Color(0xFFBA8A55),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Support Resources & Diagnostics',
                          style: GoogleFonts.inter(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF161412),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Available in-app troubleshooting tools and support channels.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF6B6358),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _buildSupportResourceCard(
                      icon: Icons.file_download_outlined,
                      title: 'Download Diagnostics',
                      subtitle: 'Copy redacted runtime logs',
                      onTap: _copyRedactedDiagnostics,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildSupportResourceCard(
                      icon: Icons.keyboard_outlined,
                      title: 'Keyboard Shortcuts',
                      subtitle: 'View desktop shortcut guide',
                      onTap: () => KeyboardShortcutsDialog.show(context),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildSupportResourceCard(
                      icon: Icons.mail_outline_rounded,
                      title: 'Email Support',
                      subtitle: 'Copy support@threadstock.ai',
                      onTap: () => _copyTextWithFeedback(
                        'support@threadstock.ai',
                        'Copied support@threadstock.ai to clipboard.',
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildSupportResourceCard(
                      icon: Icons.menu_book_outlined,
                      title: 'Docs & Live Chat',
                      subtitle: 'Not yet published',
                      onTap: null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Helper: Support Resource Card (interactive only when onTap != null)
  Widget _buildSupportResourceCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    final content = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: onTap != null
            ? Colors.white.withOpacity(0.92)
            : const Color(0xFFF6F1EA),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(
                icon,
                size: 18,
                color: onTap != null
                    ? const Color(0xFFBA8A55)
                    : const Color(0xFF9E958A),
              ),
              if (onTap != null)
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: Color(0xFFBA8A55),
                )
              else
                Text(
                  'Soon',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF8C8478),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: onTap != null
                  ? const Color(0xFF1E1C1A)
                  : const Color(0xFF6B6358),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF6B6358),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return content;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: content,
      ),
    );
  }

  // ========================================================
  // SYSTEM STATUS PANEL (Live local client diagnostics only)
  // ========================================================
  Widget _buildStatusPanel() {
    return ValueListenableBuilder<bool>(
      valueListenable: RealtimeSyncService.instance.isConnected,
      builder: (context, realtimeConnected, _) {
        final backendUri = AppEnvironment.validatedSupabaseUrl;
        final isSignedIn = AuthService.instance.currentUser != null;
        final activeBiz = CurrentBusinessService.instance.currentBusinessId;
        final eventCount = RealtimeSyncService.instance.totalEventsReceived;
        final logCount = AppLogger.recentRecords.length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tier 1: Honest Client Diagnostics Banner
            _buildDiagnosticsStatusBanner(
              realtimeConnected: realtimeConnected,
              backendConfigured: backendUri != null,
              isSignedIn: isSignedIn,
            ),
            const SizedBox(height: 20),

            // Tier 2: Client Runtime Diagnostics Card
            _buildClientDiagnosticsCard(
              backendHost: backendUri?.host,
              isSignedIn: isSignedIn,
              activeBusinessId: activeBiz,
              realtimeConnected: realtimeConnected,
              eventCount: eventCount,
              logCount: logCount,
            ),
            const SizedBox(height: 20),

            // Tier 3: Bottom Split Row (Recent Incidents & Scheduled Maintenance)
            _buildBottomStatusRow(),
          ],
        );
      },
    );
  }

  Widget _buildDiagnosticsStatusBanner({
    required bool realtimeConnected,
    required bool backendConfigured,
    required bool isSignedIn,
  }) {
    final isLive = realtimeConnected && backendConfigured && isSignedIn;
    final bgColor = isLive ? const Color(0xFFF1F8F4) : const Color(0xFFFAF6F0);
    final borderColor =
        isLive ? const Color(0xFFD0E6D8) : const Color(0xFFE5D8C6);
    final accentColor =
        isLive ? const Color(0xFF2E7D32) : const Color(0xFF9E7744);
    final titleColor =
        isLive ? const Color(0xFF1B4D2E) : const Color(0xFF1E1C1A);

    final bannerTitle = isLive
        ? 'Workspace Sync Connected'
        : 'Client Runtime Diagnostics';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accentColor,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Icon(
                isLive ? Icons.check_rounded : Icons.monitor_heart_outlined,
                size: 20,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bannerTitle,
                  style: GoogleFonts.inter(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Showing local client diagnostics observed by this app. A global cloud status feed is not yet connected.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF5A4E42),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Snapshot captured',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _formatLocalTimestamp(_diagnosticsCheckedAt),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1F2937),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () {
              _updateState(() => _diagnosticsCheckedAt = DateTime.now());
            },
            icon: const Icon(
              Icons.refresh_rounded,
              size: 15,
              color: Color(0xFF1E1C1A),
            ),
            label: Text(
              'Refresh',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E1C1A),
              ),
            ),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFDECDB9)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () {
              _updateState(() => _currentSection = 'sync_queue');
              widget.onSubNavChanged?.call(
                'Sync Queue > System Status > Sync',
                'External integration sync status.',
              );
            },
            icon: const Icon(
              Icons.sync_rounded,
              size: 15,
              color: Color(0xFF1E1C1A),
            ),
            label: Text(
              'Integration Sync',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E1C1A),
              ),
            ),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFDECDB9)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClientDiagnosticsCard({
    required String? backendHost,
    required bool isSignedIn,
    required String? activeBusinessId,
    required bool realtimeConnected,
    required int eventCount,
    required int logCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF7F2).withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF6F0),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFDECDB9)),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.dns_outlined,
                          size: 20,
                          color: Color(0xFFBA8A55),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Client Runtime Diagnostics',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF161412),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Verified runtime state reported directly by this application instance.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: const Color(0xFF6B6358),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _buildReadOnlyPill('LOCAL TELEMETRY'),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(color: Color(0xFFEDE5DA), height: 1),
          const SizedBox(height: 6),
          _buildDiagnosticRow(
            icon: Icons.dns_rounded,
            title: 'Supabase Backend Target',
            subtitle: backendHost ?? 'Backend URL not initialized',
            description:
                'Configured remote database, authentication, and storage endpoint.',
            status: backendHost != null ? 'Configured' : 'Not Initialized',
            tone: backendHost != null
                ? _DiagnosticTone.positive
                : _DiagnosticTone.neutral,
          ),
          _buildServiceDivider(),
          _buildDiagnosticRow(
            icon: Icons.verified_user_outlined,
            title: 'Workspace Session',
            subtitle: activeBusinessId != null && activeBusinessId.isNotEmpty
                ? 'Active workspace selected'
                : 'No workspace selected',
            description: isSignedIn
                ? 'Authenticated user session active in this client.'
                : 'No signed-in user session detected.',
            status: isSignedIn ? 'Signed In' : 'Signed Out',
            tone: isSignedIn
                ? _DiagnosticTone.positive
                : _DiagnosticTone.neutral,
          ),
          _buildServiceDivider(),
          _buildDiagnosticRow(
            icon: Icons.cloud_sync_outlined,
            title: 'Real-time Inventory & Sales Sync',
            subtitle: realtimeConnected
                ? 'Subscribed ($eventCount live events received)'
                : 'Realtime disconnected — polling fallback active',
            description:
                'Subscribes to tenant-scoped inventory, sales, and transfer updates.',
            status: realtimeConnected ? 'Connected' : 'Standby',
            tone: realtimeConnected
                ? _DiagnosticTone.positive
                : _DiagnosticTone.warning,
          ),
          _buildServiceDivider(),
          _buildDiagnosticRow(
            icon: Icons.receipt_long_outlined,
            title: 'Redacted Diagnostic Log Buffer',
            subtitle: '$logCount recent entries in memory',
            description:
                'Tokens, JWTs, and API keys are automatically redacted before export.',
            status: 'Ready',
            tone: _DiagnosticTone.neutral,
            trailingAction: OutlinedButton(
              onPressed: _copyRedactedDiagnostics,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1E1C1A),
                side: const BorderSide(color: Color(0xFFDECDB9)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Copy Logs'),
            ),
          ),
          _buildServiceDivider(),
          _buildDiagnosticRow(
            icon: Icons.public_off_outlined,
            title: 'Global Platform SLA & AI Uptime',
            subtitle: 'External status feed not connected',
            description:
                'Historical 30-day cloud uptime metrics require a connected status page API.',
            status: 'Unavailable',
            tone: _DiagnosticTone.neutral,
          ),
        ],
      ),
    );
  }

  Widget _buildServiceDivider() {
    return const Divider(color: Color(0xFFF0E8DD), height: 1);
  }

  Widget _buildDiagnosticRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required String description,
    required String status,
    required _DiagnosticTone tone,
    Widget? trailingAction,
  }) {
    final (statusColor, statusBg, statusBorder) = switch (tone) {
      _DiagnosticTone.positive => (
        const Color(0xFF2E7D32),
        const Color(0xFFE8F5E9),
        const Color(0xFFC8E6C9),
      ),
      _DiagnosticTone.warning => (
        const Color(0xFFC26100),
        const Color(0xFFFFF3E0),
        const Color(0xFFFFE0B2),
      ),
      _DiagnosticTone.neutral => (
        const Color(0xFF5E574E),
        const Color(0xFFF5EFE6),
        const Color(0xFFE5D8C6),
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: statusBg,
              shape: BoxShape.circle,
              border: Border.all(color: statusBorder),
            ),
            child: Center(child: Icon(icon, size: 18, color: statusColor)),
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF7A7268),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 4,
            child: Text(
              description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),
          const SizedBox(width: 16),
          trailingAction ??
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      status,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  // Tier 3: Bottom Split Row (Recent Incidents & Scheduled Maintenance)
  Widget _buildBottomStatusRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2).withOpacity(0.92),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2A231A).withOpacity(0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF6F0),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFDECDB9)),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: Color(0xFFBA8A55),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Recent Incidents (Past 7 Days)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF161412),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'A summary of recent incidents and their resolution status.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B6358),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.90),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFEADBCA)),
                  ),
                  child: Text(
                    'Live incident feed is not yet connected. No recent incidents are reported.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF5E574E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2).withOpacity(0.92),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2A231A).withOpacity(0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF6F0),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFDECDB9)),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.build_outlined,
                          size: 18,
                          color: Color(0xFFBA8A55),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Scheduled Maintenance',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF161412),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Upcoming maintenance windows and system updates.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B6358),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.90),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFEADBCA)),
                  ),
                  child: Text(
                    'No scheduled maintenance windows are currently announced.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF5E574E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

enum _DiagnosticTone { positive, warning, neutral }
