// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

extension _SettingsSupportStatus on _SettingsPageState {
  // Single Resource Metric Usage Card
  Widget _buildResourceMetricCard({
    required IconData icon,
    required String label,
    required String value,
    required double fraction,
    required String percentText,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.90),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF6F0),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE8DFD3)),
                ),
                child: Center(
                  child: Icon(icon, size: 15, color: const Color(0xFFBA8A55)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                value,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: const Color(0xFFEDE5DA),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFBA8A55),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                percentText,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF7A7268),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ========================================================
  // HELP & SUPPORT PANEL (Exact visual match to screenshot)
  // ========================================================
  Widget _buildHelpPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tier 1: Top 4 Quick Resource Cards
        Row(
          children: [
            Expanded(
              child: _buildTopQuickCard(
                icon: Icons.menu_book_outlined,
                title: 'Documentation',
                subtitle: 'Comprehensive step-by-step feature guides',
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTopQuickCard(
                icon: Icons.smart_display_outlined,
                title: 'Video Tutorials',
                subtitle:
                    'Screencasts detailing ThreadStock setup and workflows',
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTopQuickCard(
                icon: Icons.people_outline_rounded,
                title: 'Community Forum',
                subtitle: 'Discuss best stock strategies with global admins',
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTopQuickCard(
                icon: Icons.code_rounded,
                title: 'API Reference',
                subtitle: 'Guides for webhooks, custom nodes and imports',
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Tier 2: Middle Split Row (Contact Technical Support & Recent Support Tickets)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left: Contact Technical Support Card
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
                    // Header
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAF2E6),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFDECDB9)),
                          ),
                          child: Text(
                            'PRIORITY ASSISTANCE',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                              color: const Color(0xFF9E7744),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Send us a message and our team will get back to you shortly.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF6B6358),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Field 1: Subject
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFDCCFBE)),
                      ),
                      child: TextField(
                        controller: _supportSubjectController,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF1E1C1A),
                        ),
                        decoration: InputDecoration(
                          hintText: 'Subject of query',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: const Color(0xFF9E958A),
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Field 2: Category Dropdown
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFDCCFBE)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedSupportCategory,
                          isExpanded: true,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: Color(0xFF7A7268),
                          ),
                          dropdownColor: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF1E1C1A),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Inventory Reconciliation & Auditing',
                              child: Text(
                                'Inventory Reconciliation & Auditing',
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'Barcode Scanner & POS Hardware',
                              child: Text('Barcode Scanner & POS Hardware'),
                            ),
                            DropdownMenuItem(
                              value: 'Shopify & Multi-channel Sync',
                              child: Text('Shopify & Multi-channel Sync'),
                            ),
                            DropdownMenuItem(
                              value: 'Billing & Subscription Inquiries',
                              child: Text('Billing & Subscription Inquiries'),
                            ),
                            DropdownMenuItem(
                              value: 'User Roles & Location Permissions',
                              child: Text('User Roles & Location Permissions'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              _updateState(() => _selectedSupportCategory = val);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Field 3: Multiline Details
                    Container(
                      height: 110,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFDCCFBE)),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _supportDescController,
                              maxLines: null,
                              onChanged: (_) => _updateState(() {}),
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: const Color(0xFF1E1C1A),
                              ),
                              decoration: InputDecoration(
                                hintText:
                                    'Explain details of your operational issue...',
                                hintStyle: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: const Color(0xFF9E958A),
                                ),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.bottomRight,
                            child: Text(
                              '${_supportDescController.text.length}/1000',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: const Color(0xFF8C8478),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Bottom Action Row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(
                                Icons.attach_file_rounded,
                                size: 18,
                                color: Color(0xFF7A7268),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Attach stock logs or reports',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF5E574E),
                                      ),
                                    ),
                                    Text(
                                      'PDF, CSV, XLS, or images (max 10 MB)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        color: const Color(0xFF8C8478),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF171717),
                                Color(0xFF1D1B19),
                                Color(0xFF30271F),
                                Color(0xFF423225),
                              ],
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x2814100C),
                                blurRadius: 10,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'In-app support ticketing is not yet connected. Please contact your workspace administrator.',
                                    ),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 11,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Submit Request',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFFFAF7F2),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 15,
                                      color: Color(0xFFD3A75F),
                                    ),
                                  ],
                                ),
                              ),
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
                    // Header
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
                        ),
                        const SizedBox(width: 8),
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

        // Tier 3: Bottom Additional Support Resources Card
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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Additional Support Resources',
                        style: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF161412),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Explore more ways to get help and learn.',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF6B6358),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 4 Bottom Quick Resource Sub-Cards
              Row(
                children: [
                  Expanded(
                    child: _buildBottomResourceCard(
                      icon: Icons.menu_book_outlined,
                      title: 'Knowledge Base',
                      subtitle: 'Search articles and guides',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildBottomResourceCard(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: 'Live Chat',
                      subtitle: 'Chat with our support team',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildBottomResourceCard(
                      icon: Icons.file_download_outlined,
                      title: 'Download Diagnostics',
                      subtitle: 'Help us troubleshoot faster',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildBottomResourceCard(
                      icon: Icons.mail_outline_rounded,
                      title: 'Email Support',
                      subtitle: 'support@threadstock.ai',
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

  // Helper: Bottom Quick Resource Card
  Widget _buildBottomResourceCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.90),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: 18, color: const Color(0xFFBA8A55)),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: Color(0xFFBA8A55),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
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
  }

  // ========================================================
  // SYSTEM STATUS PANEL (Exact visual match to mockup)
  // ========================================================
  Widget _buildStatusPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tier 1: Overall Status Banner
        _buildOverallStatusBanner(),
        const SizedBox(height: 20),

        // Tier 2: Active Core Services Card
        _buildActiveCoreServicesCard(),
        const SizedBox(height: 20),

        // Tier 3: Bottom Split Row (Recent Incidents & Scheduled Maintenance)
        _buildBottomStatusRow(),
      ],
    );
  }

  // Tier 1: Top Status Banner
  Widget _buildOverallStatusBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F8F4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD0E6D8), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2E7D32).withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          // Left checkmark circle
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFF2E7D32),
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: Icon(Icons.check_rounded, size: 22, color: Colors.white),
            ),
          ),
          const SizedBox(width: 16),

          // Title & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'All Systems Operational',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1B4D2E),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'ThreadStock cloud platform is operating normally. No global incidents reported in past 24 hours.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF4A6B56),
                  ),
                ),
              ],
            ),
          ),

          // Right timestamp with status dot
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF2E7D32),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Last updated',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Oct 15, 2024, 10:24 AM',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF1F2937),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: () {
                  _updateState(() => _currentSection = 'sync_queue');
                  widget.onSubNavChanged?.call(
                    'Sync Queue > System Status > Sync',
                    'Monitor real-time data flows between ThreadStock and connected external integrations.',
                  );
                },
                icon: const Icon(
                  Icons.sync_rounded,
                  size: 15,
                  color: Color(0xFF1B4D2E),
                ),
                label: Text(
                  'Live Sync Queue',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1B4D2E),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFFB0D5BE)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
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
    );
  }

  // Tier 2: Active Core Services Card
  Widget _buildActiveCoreServicesCard() {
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
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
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
                            'Active Core Services',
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
                            'Real-time status of all critical system components.',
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

              // Overall Uptime metrics
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Overall Uptime',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF8C8478),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.bar_chart_rounded,
                        size: 16,
                        color: Color(0xFFBA8A55),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '99.92%',
                        style: GoogleFonts.inter(
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF161412),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Last 30 days',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF8C8478),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(color: Color(0xFFEDE5DA), height: 1),
          const SizedBox(height: 6),

          // 6 Core Service Rows
          _buildServiceRow(
            icon: Icons.dns_rounded,
            title: 'Core Retail Database Platform',
            uptime: '99.98% uptime',
            description:
                'Primary database, authentication and core data services.',
            status: 'Operational',
            isDegraded: false,
          ),
          _buildServiceDivider(),
          _buildServiceRow(
            icon: Icons.cloud_outlined,
            title: 'Real-time Inventory Sync Engine',
            uptime: '99.92% uptime',
            description:
                'Synchronizes inventory across all locations in real-time.',
            status: 'Operational',
            isDegraded: false,
          ),
          _buildServiceDivider(),
          _buildServiceRow(
            icon: Icons.credit_card_outlined,
            title: 'POS and Payment Gateways Processing',
            uptime: '100% uptime',
            description:
                'Payment processing, card terminals and transaction services.',
            status: 'Operational',
            isDegraded: false,
          ),
          _buildServiceDivider(),
          _buildServiceRow(
            icon: Icons.psychology_outlined,
            title: 'ThreadStock AI Prediction Engines',
            uptime: '94.20% uptime',
            description: 'AI forecasting, recommendation and analytics models.',
            status: 'Degraded Performance',
            isDegraded: true,
          ),
          _buildServiceDivider(),
          _buildServiceRow(
            icon: Icons.alt_route_rounded,
            title: 'Global Warehousing API Integrations',
            uptime: '99.95% uptime',
            description:
                'Third-party integrations and warehouse sync services.',
            status: 'Operational',
            isDegraded: false,
          ),
          _buildServiceDivider(),
          _buildServiceRow(
            icon: Icons.bar_chart_rounded,
            title: 'Executive Report & Analytics Engine',
            uptime: '99.90% uptime',
            description: 'Business intelligence and reporting services.',
            status: 'Operational',
            isDegraded: false,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildServiceDivider() {
    return const Divider(color: Color(0xFFF0E8DD), height: 1);
  }

  Widget _buildServiceRow({
    required IconData icon,
    required String title,
    required String uptime,
    required String description,
    required String status,
    required bool isDegraded,
    bool isLast = false,
  }) {
    final statusColor = isDegraded
        ? const Color(0xFFC26100)
        : const Color(0xFF2E7D32);
    final statusBg = isDegraded
        ? const Color(0xFFFFF3E0)
        : const Color(0xFFE8F5E9);
    final statusBorder = isDegraded
        ? const Color(0xFFFFE0B2)
        : const Color(0xFFC8E6C9);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Service Icon inside circular badge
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

          // Title & Uptime column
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
                  uptime,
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

          // Description column (Middle)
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

          // Status Pill with dot
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
          const SizedBox(width: 16),

          // Right Chevron
          const Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: Color(0xFF9E958A),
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
        // Left: Recent Incidents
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
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAF6F0),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFDECDB9),
                              ),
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
                    ),
                    const SizedBox(width: 8),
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

        // Right: Scheduled Maintenance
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
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAF6F0),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFDECDB9),
                              ),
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
                    ),
                    const SizedBox(width: 8),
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
