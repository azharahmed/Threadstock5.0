// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../onboarding_page.dart';

extension _OnboardingStepsCatalogReview on _OnboardingPageState {
  void _redirectToOverview({required String source}) {
    if (_redirectScheduled) return;
    _redirectScheduled = true;
    if (!mounted) return;
    NavigationGuard.safePushReplacementNamed(
      context,
      AppRoutes.overview,
      source: source,
    );
  }

  String? _normalizeCountryCode(String? rawValue) {
    if (rawValue == null || rawValue.trim().isEmpty) {
      return null;
    }
    final value = rawValue.trim();
    if (value.length == 2) {
      return value.toUpperCase();
    }
    final match = RegExp(r'\(([A-Z]{2})\)$').firstMatch(value);
    if (match != null) {
      return match.group(1);
    }
    final country = CountryCurrencyReference.supportedCountries.firstWhere(
      (entry) => entry.countryName.toLowerCase() == value.toLowerCase(),
      orElse: () => const CountryCurrencyProfile(
        countryCode: '',
        countryName: '',
        primaryCurrencyCode: '',
      ),
    );
    return country.countryCode.isEmpty ? null : country.countryCode;
  }

  String? _normalizeCurrencyCode(String? rawValue) {
    if (rawValue == null || rawValue.trim().isEmpty) {
      return null;
    }
    final value = rawValue.trim();
    final normalized = value.toUpperCase();
    if (CountryCurrencyReference.supportedCurrencies.contains(normalized)) {
      return normalized;
    }
    final match = RegExp(r'([A-Z]{3})').firstMatch(value);
    return match?.group(1);
  }

  void _handleCountryChanged(String? countryCode) {
    final normalizedCountryCode = _normalizeCountryCode(countryCode);
    final defaultCurrency = CountryCurrencyReference.primaryCurrencyForCountry(
      normalizedCountryCode,
    );

    _updateState(() {
      _selectedCountryCode = normalizedCountryCode;
      _countryError = null;

      if (normalizedCountryCode == null) {
        _selectedCurrencyCode = null;
        _currencySelectionMode = CurrencySelectionMode.none;
        _currencySuggestion = null;
        return;
      }

      if (_selectedCurrencyCode == null) {
        _selectedCurrencyCode = defaultCurrency;
        _currencySelectionMode = CurrencySelectionMode.automatic;
        _currencySuggestion = null;
        return;
      }

      if (_currencySelectionMode == CurrencySelectionMode.automatic) {
        _selectedCurrencyCode = defaultCurrency;
        _currencySelectionMode = CurrencySelectionMode.automatic;
        _currencySuggestion = null;
        return;
      }

      if (defaultCurrency != null && _selectedCurrencyCode != defaultCurrency) {
        _currencySuggestion =
            'Suggested: ${CountryCurrencyReference.currencyLabel(defaultCurrency)} is the standard currency for ${CountryCurrencyReference.countryNameFor(normalizedCountryCode)}.';
      } else {
        _currencySuggestion = null;
      }
    });
  }

  void _handleCurrencyChanged(String? currencyCode) {
    final normalizedCurrencyCode = _normalizeCurrencyCode(currencyCode);

    _updateState(() {
      _selectedCurrencyCode = normalizedCurrencyCode;
      _currencySelectionMode = CurrencySelectionMode.userSelected;
      _currencySuggestion = null;
      _currencyError = null;
    });
  }

  String get _resolvedTaxSystemLabel {
    return CountryCurrencyReference.taxSystemLabelForCountry(
      _selectedCountryCode,
    );
  }

  bool _validateCommerceStep() {
    final hasSalesChannels = _selectedSalesChannels.isNotEmpty;
    final hasPaymentTerms =
        _paymentTerms != null && _paymentTerms!.trim().isNotEmpty;

    _updateState(() {
      _salesChannelsError = hasSalesChannels
          ? null
          : 'Select at least one sales channel.';
      _paymentTermsError = hasPaymentTerms
          ? null
          : 'Select your preferred payment terms.';
    });

    return hasSalesChannels && hasPaymentTerms;
  }

  String _inventoryMethodToString(InventoryStartMethod method) {
    switch (method) {
      case InventoryStartMethod.manual:
        return 'manual';
      case InventoryStartMethod.fileImport:
        return 'file_import';
      case InventoryStartMethod.shopify:
        return 'shopify';
    }
  }

  bool _validateInventoryStep() {
    final hasSelection = _inventoryStartMethod != null;
    _updateState(() {
      _inventorySelectionError = hasSelection
          ? null
          : 'Select how you would like to start your inventory.';
    });
    return hasSelection;
  }

  void _goToStep(int step) {
    if (step == 0) {
      _updateState(() {
        _currentStep = 0;
      });
      return;
    }

    if (step >= 1 && step <= 6) {
      if (!_repository.currentProgress.isStepAccessible(step)) {
        // Locked step: do nothing, do not navigate
        return;
      }
      _updateState(() {
        _currentStep = step;
      });
    }
  }

  void _nextStep() {
    if (_currentStep < 6) {
      final next = _currentStep + 1;
      if (_repository.currentProgress.isStepAccessible(next)) {
        _updateState(() {
          _currentStep = next;
        });
      }
    } else {
      _finishOnboarding();
    }
  }

  void _previousStep() {
    if (_currentStep > 0) {
      _updateState(() {
        _currentStep--;
      });
    }
  }

  Future<void> _finishOnboarding({String teamSetupStatus = 'completed'}) async {
    final completeProgress = await _repository.markStepComplete(
      6,
      data: {'teamSetupStatus': teamSetupStatus},
    );
    if (!mounted) return;
    final bizId =
        completeProgress.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    if (bizId != null && bizId.isNotEmpty) {
      await AppPreferencesService.instance.setCurrentBusinessId(bizId);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId);
      await CurrentBusinessService.instance.resolveCurrentBusinessId(
        forceRefresh: true,
      );
      await _repository.loadProgressForBusiness(bizId);
      try {
        await AuthorizationService.instance.refreshAuthorization(
          businessId: bizId,
        );
      } catch (e) {
        AppLogger.warn('OnboardingPage', 'Notice refreshing authorization: $e');
      }
    }
    if (!mounted) return;
    // Navigate to the explicit overview route so the router knows it is a
    // post-onboarding destination. Navigating to '/' can ambiguously resolve
    // via the default case before the router has a chance to read the updated
    // progress. Using AppRoutes.overview is unambiguous.
    await NavigationGuard.safePushNamedAndRemoveUntil(
      context,
      AppRoutes.overview,
      (route) => false,
      source: 'OnboardingPage._finishOnboarding',
    );
  }

  /// Prompts for confirmation if unsaved edits exist, then purges local session and routes to Login.
  Future<void> _handleSignOut() async {
    if (_hasUnsavedEdits) {
      final shouldSignOut = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          backgroundColor: const Color(0xFFFAF7F2),
          title: Text(
            'Sign out?',
            style: GoogleFonts.cormorantGaramond(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          content: Text(
            'Unsaved changes on this page will be lost.',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: const Color(0xFF5E574E),
              height: 1.4,
            ),
          ),
          actionsPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF7A7268),
                ),
              ),
            ),
            ElevatedButton(
              key: const ValueKey('confirm_sign_out_button'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E1C1A),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                elevation: 0,
              ),
              child: Text(
                'Sign out',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

      if (shouldSignOut != true) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    try {
      await AuthService.instance.signOut();
    } catch (e) {
      AppLogger.warn('OnboardingPage', 'Error signing out: $e');
    }

    if (mounted && NavigationGuard.navigatorKey.currentState == null) {
      unawaited(NavigationGuard.safePushNamedAndRemoveUntil(
        context,
        AppRoutes.login,
        (route) => false,
        source: 'OnboardingPage._handleSignOut.fallback',
      ));
    }
  }

  // Active view router
  Widget _buildCurrentView() {
    switch (_currentStep) {
      case 0:
        return _buildStep0Welcome();
      case 1:
        return _buildStep1Business();
      case 2:
        return _buildStep2Location();
      case 3:
        return _buildStep3Commerce();
      case 4:
        return _buildStep4Inventory();
      case 5:
        return _buildStep5Team();
      case 6:
      default:
        return _buildStep6Ready();
    }
  }

  // ==========================================
  // STEP 0: WELCOME / BUSINESS (Exact matching design)
  // ==========================================
  Widget _buildStep0Welcome() {
    final progress = _repository.currentProgress;
    final activeBizId =
        CurrentBusinessService.instance.currentBusinessId ??
        progress.businessId;
    final hasBusiness = activeBizId != null && activeBizId.isNotEmpty;
    final hasIncompleteBusiness =
        hasBusiness && !progress.isOnboardingCompleted;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    final percentage = progress.progressPercentage;
    final completedCount = progress.completedMilestoneCount;

    return Column(
      key: const ValueKey('step_0_welcome'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Pill: ThreadStock OS V2.0
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFF4ECE1).withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFD6C5B0), width: 1.0),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.bubble_chart_outlined,
                size: 14,
                color: Color(0xFFB58B55),
              ),
              SizedBox(width: 6),
              Text(
                'THREADSTOCK OS V2.0',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                  color: Color(0xFFB58B55),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: isMobile ? 18 : 24),

        // Welcome to ThreadStock (Main editorial serif — Cormorant Garamond)
        Text(
          'Welcome to ThreadStock',
          textAlign: TextAlign.center,
          style: GoogleFonts.cormorantGaramond(
            fontSize: isMobile ? 40 : 60,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF161412),
            letterSpacing: -0.5,
            height: 1.05,
          ),
        ),
        SizedBox(height: isMobile ? 10 : 14),

        // AI Inventory & Commerce OS for Fashion (Gold subtitle — Inter SemiBold)
        Text(
          'AI Inventory & Commerce OS for Fashion',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: isMobile ? 17 : 22,
            fontWeight: FontWeight.w600,
            color: const Color(0xFFBA8A55),
          ),
        ),
        SizedBox(height: isMobile ? 14 : 18),

        // Subtext description (UI / body sans-serif — Inter)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Text(
            'You’re in! Let’s set up your workspace.\n'
            'ThreadStock will help you configure your business,\n'
            'set up locations, commerce, inventory and team settings\n'
            'in a few simple steps.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: isMobile ? 14 : 15.5,
              height: 1.6,
              color: const Color(0xFF5E574E),
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
        SizedBox(height: isMobile ? 18 : 24),

        // Compact Progress Line
        _buildCompactProgressBar(
          percentage,
          completedCount,
          isMobile: isMobile,
        ),
        SizedBox(height: isMobile ? 24 : 32),

        // Conditional CTA Button: Set Up My Business OR Continue Setup
        SizedBox(
          height: 48,
          child: ElevatedButton(
            key: ValueKey(
              hasIncompleteBusiness
                  ? 'btn_continue_setup'
                  : 'btn_setup_business',
            ),
            onPressed: () {
              if (hasIncompleteBusiness) {
                final targetViewStep = (progress.firstIncompleteStep - 1).clamp(
                  0,
                  5,
                );
                _goToStep(targetViewStep);
              } else {
                _nextStep();
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: EdgeInsets.symmetric(horizontal: isMobile ? 18 : 28),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    hasIncompleteBusiness
                        ? 'Continue Setup'
                        : 'Set Up My Business',
                    style: GoogleFonts.inter(
                      fontSize: isMobile ? 13.5 : 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_rounded, size: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // STEP 3: COMMERCE (Channel Architecture)
  // ==========================================
  Widget _buildStep3Commerce() {
    final progress = _repository.currentProgress;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return ConstrainedBox(
      key: const ValueKey('step_3_commerce'),
      constraints: const BoxConstraints(maxWidth: 760),
      child: Container(
        padding: EdgeInsets.all(isMobile ? 20 : 40),
        decoration: _cardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'STEP 4 OF 6 — COMMERCE',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
                color: const Color(0xFFBA8A55),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Configure how you sell',
              style: GoogleFonts.cormorantGaramond(
                fontSize: isMobile ? 28 : 34,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF161412),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Select the primary sales and fulfillment channels for your operations.',
              style: GoogleFonts.inter(
                fontSize: 14,
                color: const Color(0xFF615B52),
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 12),
            _buildCompactProgressBar(
              progress.progressPercentage,
              progress.completedMilestoneCount,
              isMobile: isMobile,
            ),
            const SizedBox(height: 20),
            Text(
              'SELECT YOUR SALES CHANNELS',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: const Color(0xFF5E574E),
              ),
            ),
            const SizedBox(height: 14),

            // 2x2 Grid of Channels
            Row(
              children: [
                Expanded(
                  child: _buildChannelOption(
                    index: 0,
                    title: 'In-Store Retail & Showrooms',
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _buildChannelOption(
                    index: 1,
                    title: 'Wholesale & Brand Orders',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _buildChannelOption(
                    index: 2,
                    title: 'Online Store (Shopify/Custom)',
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _buildChannelOption(
                    index: 3,
                    title: 'Social Commerce (Instagram)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Sales channel validation message
            if (_salesChannelsError != null) ...[
              Text(
                _salesChannelsError!,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFB42318),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Payment Terms & Tax System
            Row(
              children: [
                Expanded(
                  child: _buildFormField(
                    label: 'PREFERRED PAYMENT TERMS',
                    errorText: _paymentTermsError,
                    child: DropdownButtonFormField<String>(
                      value: _paymentTerms,
                      isExpanded: true,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF1E1C1A),
                      ),
                      hint: Text(
                        'Select payment terms',
                        style: GoogleFonts.inter(
                          color: const Color(0xFF9E9589).withOpacity(0.5),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                      ),
                      decoration: _inputDecoration(
                        hint: 'Select payment terms',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Immediate / Paid (Standard Retail)',
                          child: Text('Immediate / Paid (Standard Retail)'),
                        ),
                        DropdownMenuItem(
                          value: 'Net 30 (Wholesale)',
                          child: Text('Net 30 (Wholesale)'),
                        ),
                      ],
                      onChanged: (val) {
                        _updateState(() {
                          _paymentTerms = val;
                          _paymentTermsError = null;
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildFormField(
                    label: 'TAX INTELLIGENCE',
                    child: TextFormField(
                      readOnly: true,
                      initialValue: _resolvedTaxSystemLabel,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                      ),
                      decoration: _inputDecoration(
                        hint: _resolvedTaxSystemLabel,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'ThreadStock keeps applicable tax rules updated using authoritative tax sources and product classifications.',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF5E574E),
              ),
            ),
            if (_commerceSaveError != null) ...[
              const SizedBox(height: 12),
              Text(
                _commerceSaveError!,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFC84030),
                ),
              ),
            ],
            const SizedBox(height: 28),

            // Action Row
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                height: 46,
                child: ElevatedButton.icon(
                  key: const ValueKey('commerce_continue_button'),
                  onPressed: _isSavingCommerce
                      ? null
                      : _saveCommerceAndContinue,
                  iconAlignment: IconAlignment.end,
                  icon: _isSavingCommerce
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.arrow_forward_rounded, size: 16),
                  label: Text(
                    _isSavingCommerce ? 'Saving...' : 'Continue to Inventory',
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E1C1A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChannelOption({required int index, required String title}) {
    final isSelected = _selectedSalesChannels.contains(index);
    return InkWell(
      onTap: () {
        _updateState(() {
          if (isSelected) {
            _selectedSalesChannels.remove(index);
          } else {
            _selectedSalesChannels.add(index);
          }
        });
      },
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFBA8A55)
                : const Color(0xFFE2D6C6),
            width: isSelected ? 1.6 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFFBA8A55)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFFBA8A55)
                      : const Color(0xFFBA8A55),
                  width: 1.5,
                ),
              ),
              child: isSelected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF24201C),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // STEP 4: INVENTORY INGESTION
  // ==========================================
  Widget _buildStep4Inventory() {
    final progress = _repository.currentProgress;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return ConstrainedBox(
      key: const ValueKey('step_4_inventory'),
      constraints: const BoxConstraints(maxWidth: 880),
      child: Container(
        padding: EdgeInsets.all(isMobile ? 20 : 40),
        decoration: _cardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'STEP 5 OF 6 — INVENTORY',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
                color: const Color(0xFFBA8A55),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'How would you like to start?',
              style: GoogleFonts.cormorantGaramond(
                fontSize: isMobile ? 28 : 34,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF161412),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Choose how your initial catalog and stock units are brought into ThreadStock.',
              style: GoogleFonts.inter(
                fontSize: 14,
                color: const Color(0xFF615B52),
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 12),
            _buildCompactProgressBar(
              progress.progressPercentage,
              progress.completedMilestoneCount,
              isMobile: isMobile,
            ),
            const SizedBox(height: 20),

            if (_inventorySelectionError != null) ...[
              Text(
                _inventorySelectionError!,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFB42318),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // 3 Option Cards
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildIngestionCard(
                    method: InventoryStartMethod.manual,
                    icon: Icons.article_outlined,
                    title: 'Create Manually',
                    desc:
                        'Perfect if you want to input products one by one, customize attributes, or setting up a bespoke lineup.',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildIngestionCard(
                    method: InventoryStartMethod.fileImport,
                    icon: Icons.cloud_upload_outlined,
                    title: 'Upload CSV / Excel',
                    desc:
                        'Import inventory logs from existing templates or wholesale sheets. ThreadStock handles size-matrix mapping.',
                    badge: 'MOST POPULAR',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildIngestionCard(
                    method: InventoryStartMethod.shopify,
                    icon: Icons.share_outlined,
                    title: 'Connect Shopify',
                    desc:
                        'Import directly from your existing Shopify, Wix, or custom commerce catalog instantly with safe sync.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ThreadStock AI Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFF9F3EA),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE8DCCF)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 20,
                    color: Color(0xFFBA8A55),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'ThreadStock AI: ',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                          TextSpan(
                            text:
                                'During manual or CSV uploads, ThreadStock AI suggests mappings for SKU, barcode, color, size, fabric, category, cost, retail price, and quantity. You review and confirm before import — uncertain values are never invented.',
                            style: GoogleFonts.inter(
                              color: const Color(0xFF5A534A),
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                      style: GoogleFonts.inter(fontSize: 13, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // Navigation buttons
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 14,
              children: [
                OutlinedButton(
                  onPressed: _previousStep,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1E1C1A),
                    side: const BorderSide(
                      color: Color(0xFFD5C7B5),
                      width: 1.2,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                  ),
                  child: Text(
                    'Previous Step',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                  ),
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed:
                          (_inventoryStartMethod != null &&
                              !_isInitializingCatalog &&
                              !_isSkippingToDashboard)
                          ? _handleInventoryContinue
                          : null,
                      iconAlignment: IconAlignment.end,
                      icon: _isInitializingCatalog
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text(
                        _isInitializingCatalog
                            ? 'Opening…'
                            : 'Initialize Catalog Setup',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF382F26),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFFE8E1D7),
                        disabledForegroundColor: const Color(0xFFA3998E),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed:
                          (!_isSkippingToDashboard && !_isInitializingCatalog)
                          ? _skipAndGoToDashboard
                          : null,
                      iconAlignment: IconAlignment.end,
                      icon: _isSkippingToDashboard
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text(
                        _isSkippingToDashboard
                            ? 'Completing…'
                            : 'Skip & Go to Dashboard',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E1C1A),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFFE8E1D7),
                        disabledForegroundColor: const Color(0xFFA3998E),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIngestionCard({
    required InventoryStartMethod method,
    required IconData icon,
    required String title,
    required String desc,
    String? badge,
  }) {
    final isSelected = _inventoryStartMethod == method;
    return Semantics(
      button: true,
      selected: isSelected,
      label: title,
      child: InkWell(
        onTap: () => _updateState(() {
          _inventoryStartMethod = method;
          _inventorySelectionError = null;
        }),
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.95),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFFBA8A55)
                  : const Color(0xFFE5DACD),
              width: isSelected ? 1.6 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFFBA8A55).withOpacity(0.12),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7EFE4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: const Color(0xFFBA8A55), size: 22),
                  ),
                  if (badge != null)
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFBA8A55),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            badge,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                desc,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  height: 1.45,
                  color: const Color(0xFF6B6358),
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // STEP 5: TEAM (Invite Team)
  // ==========================================
  Widget _buildStep5Team() {
    final progress = _repository.currentProgress;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return TeamOnboardingView(
      key: const ValueKey('step_5_team'),
      progressBar: _buildCompactProgressBar(
        progress.progressPercentage,
        progress.completedMilestoneCount,
        isMobile: isMobile,
      ),
      businessName: _currentBusinessDisplayName,
      coreNode: _configuredLocations.isNotEmpty
          ? _configuredLocations.first['name']
          : (_locationNameController.text.trim().isNotEmpty
                ? _locationNameController.text.trim()
                : null),
      currency: _selectedCurrencyCode != null
          ? CountryCurrencyReference.currencyLabel(_selectedCurrencyCode!)
          : null,
      taxMatrix: _resolvedTaxSystemLabel,
      availableLocations: _availableLocations,
      onBack: _previousStep,
      onSkip: () async {
        await _repository.markStepComplete(
          5,
          data: {'teamSetupStatus': 'skipped'},
        );
        if (mounted) {
          _updateState(() {
            _currentStep = 6;
          });
        }
      },
      onContinue: (members) async {
        _savedTeamInvites.clear();
        for (final m in members) {
          final email = m.emailController.text.trim();
          if (email.isNotEmpty) {
            _savedTeamInvites.add({
              'email': email,
              'role': m.role ?? 'Store Associate',
              'location':
                  m.location ??
                  (_availableLocations.length == 1
                      ? _availableLocations.first
                      : 'All Locations'),
            });
          }
        }
        await _repository.markStepComplete(
          5,
          data: {
            'savedTeamInvites': _savedTeamInvites,
            'teamSetupStatus': 'completed',
          },
        );
        if (mounted) {
          _updateState(() {
            _currentStep = 6;
          });
        }
      },
      onOpenDashboard: () => _finishOnboarding(teamSetupStatus: 'completed'),
    );
  }

  // ==========================================
  // STEP 6: WORKSPACE READY (Summary)
  // ==========================================
  Widget _buildStep6Ready() {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return ConstrainedBox(
      key: const ValueKey('step_6_ready'),
      constraints: const BoxConstraints(maxWidth: 620),
      child: Container(
        padding: EdgeInsets.all(isMobile ? 24 : 44),
        decoration: _cardDecoration(),
        child: Column(
          children: [
            // Pill: YOU'RE READY
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF9F1E5),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFDCCFBD)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_rounded,
                    size: 14,
                    color: Color(0xFFBA8A55),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'YOU\'RE READY',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                      color: const Color(0xFFBA8A55),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Title: Your workspace is ready (Editorial Serif: Cormorant Garamond)
            Text(
              'Your workspace is ready',
              textAlign: TextAlign.center,
              style: GoogleFonts.cormorantGaramond(
                fontSize: isMobile ? 30 : 38,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF161412),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Here is a summary of your setup.',
              style: GoogleFonts.inter(
                fontSize: 14,
                color: const Color(0xFF6B6358),
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 12),
            _buildCompactProgressBar(100, 6, isMobile: isMobile),
            const SizedBox(height: 22),

            // Checklist Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF8F3),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5DACD)),
              ),
              child: Column(
                children: [
                  _buildSummaryItem(
                    category: 'Business',
                    value: _businessNameController.text.trim().isNotEmpty
                        ? _businessNameController.text.trim()
                        : 'Not provided yet',
                  ),
                  const SizedBox(height: 14),
                  _buildSummaryItem(
                    category: 'Location',
                    value: _configuredLocations.isEmpty
                        ? (_locationNameController.text.trim().isNotEmpty
                              ? _locationNameController.text.trim()
                              : 'Not configured yet')
                        : (_configuredLocations.length == 1
                              ? _configuredLocations.first['name']!
                              : '${_configuredLocations.first['name']} (+${_configuredLocations.length - 1} more)'),
                  ),
                  const SizedBox(height: 14),
                  _buildSummaryItem(
                    category: 'Commerce',
                    value: 'In-store sales',
                  ),
                  const SizedBox(height: 14),
                  _buildSummaryItem(
                    category: 'Inventory',
                    value: 'Starting with import',
                  ),
                  const SizedBox(height: 14),
                  _buildSummaryItem(
                    category: 'Team',
                    value: _savedTeamInvites.isEmpty
                        ? 'Solo setup (no team invited)'
                        : '${_savedTeamInvites.length} ${_savedTeamInvites.length == 1 ? 'member' : 'members'} invited',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            // Open ThreadStock Button
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _finishOnboarding,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: Text(
                  'Open ThreadStock',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Review Setup link
            TextButton(
              onPressed: () => _goToStep(0),
              child: Text(
                'Review Setup',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF5E574E),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryItem({required String category, required String value}) {
    return Row(
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(
            color: Color(0xFF275E43),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
        ),
        const SizedBox(width: 14),
        Text(
          category,
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E1C1A),
          ),
        ),
        Text(
          ' — ',
          style: GoogleFonts.inter(
            color: const Color(0xFF8A8275),
            fontWeight: FontWeight.w400,
          ),
        ),
        Expanded(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: const Color(0xFF4A443C),
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // BOTTOM STEP BAR (Linked with lines & badges - no background box)
  // ==========================================
  Widget _buildBottomStepBar() {
    final progress = _repository.currentProgress;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(_OnboardingPageState._stepLabels.length * 2 - 1, (index) {
          // Milestone for current form step:
          // On Welcome screen (_currentStep == 0):
          // User has completed Login, but has NOT started Business setup yet.
          // No form step is active/current on the Welcome screen.
          // On Form steps (_currentStep >= 1):
          // Form step 1 is Business (milestone 2), form step 2 is Location (milestone 3), etc.
          final int? activeMilestone;
          if (_currentStep == 0) {
            activeMilestone = null;
          } else {
            activeMilestone = _currentStep + 1;
          }

          if (index.isOdd) {
            // Connector line between step (index ~/ 2) and step (index ~/ 2 + 1)
            final leftStepNumber = (index ~/ 2) + 1;
            final rightStepNumber = leftStepNumber + 1;

            final leftCompleted = progress.isMilestoneCompleted(leftStepNumber);
            final rightCompleted = progress.isMilestoneCompleted(
              rightStepNumber,
            );
            final rightActive =
                !rightCompleted &&
                activeMilestone != null &&
                rightStepNumber == activeMilestone;

            // Rules:
            // completed -> completed: gold
            // completed -> active: gold
            // active -> upcoming: muted/light
            // upcoming -> upcoming: muted/light
            final isConnectorActive =
                leftCompleted && (rightCompleted || rightActive);

            return Container(
              key: ValueKey(
                'stepper_connector_${leftStepNumber}_$rightStepNumber',
              ),
              margin: const EdgeInsets.symmetric(horizontal: 8),
              width: 22,
              height: 1.5,
              decoration: BoxDecoration(
                color: isConnectorActive
                    ? const Color(0xFFBA8A55)
                    : const Color(0xFFD6CABD),
                borderRadius: BorderRadius.circular(1),
              ),
            );
          }

          final stepIdx = index ~/ 2;
          final stepNumber = stepIdx + 1; // 1 to 6
          final isCompleted = progress.isMilestoneCompleted(stepNumber);

          final isActive =
              !isCompleted &&
              activeMilestone != null &&
              stepNumber == activeMilestone;
          final isLocked = stepNumber > (progress.completedMilestoneCount + 1);

          VoidCallback? onTap;
          if (!isLocked) {
            if (stepNumber == 1) {
              onTap = () => _goToStep(0);
            } else {
              onTap = () => _goToStep(stepNumber - 1);
            }
          }

          return _buildStepBadge(
            stepNumber: stepNumber,
            label: _OnboardingPageState._stepLabels[stepIdx],
            isActive: isActive,
            isCompleted: isCompleted,
            isLocked: isLocked,
            onTap: onTap,
          );
        }),
      ),
    );
  }

  Widget _buildStepBadge({
    required int stepNumber,
    required String label,
    required bool isActive,
    required bool isCompleted,
    required bool isLocked,
    required VoidCallback? onTap,
  }) {
    // Circle background and border
    Color circleBg = Colors.transparent;
    Color borderColor = isLocked
        ? const Color(0xFFE5DACD)
        : const Color(0xFFD6CABD);
    Widget circleContent;

    if (isCompleted) {
      // Completed step: champagne-gold filled circle with white check
      circleBg = const Color(0xFFBA8A55);
      borderColor = const Color(0xFFBA8A55);
      circleContent = const Icon(
        Icons.check_rounded,
        size: 12,
        color: Colors.white,
      );
    } else if (isActive) {
      // Current step: gold filled circle with white number, stronger label
      circleBg = const Color(0xFFBA8A55);
      borderColor = const Color(0xFFBA8A55);
      circleContent = Text(
        '$stepNumber',
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      );
    } else {
      // Upcoming steps: very light border, muted gray text
      circleBg = Colors.transparent;
      borderColor = isLocked
          ? const Color(0xFFE5DACD)
          : const Color(0xFFD6CABD);
      circleContent = Text(
        '$stepNumber',
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: isLocked ? const Color(0xFFA59B8E) : const Color(0xFF6E665C),
        ),
      );
    }

    final Color labelColor;
    final FontWeight labelWeight;
    if (isActive) {
      labelColor = const Color(0xFF1E1C1A);
      labelWeight = FontWeight.w600;
    } else if (isCompleted) {
      labelColor = const Color(0xFF2E2A25);
      labelWeight = FontWeight.w500;
    } else {
      labelColor = isLocked ? const Color(0xFFA59B8E) : const Color(0xFF6E665C);
      labelWeight = FontWeight.w400;
    }

    return MouseRegion(
      cursor: isLocked ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        hoverColor: isLocked ? Colors.transparent : null,
        splashColor: isLocked ? Colors.transparent : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: circleBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor, width: 1.0),
                ),
                child: Center(child: circleContent),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: labelWeight,
                      color: labelColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Common Card Box Decoration
  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: const Color(0xFFFAF7F2).withOpacity(0.92),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFE8DFD3), width: 1.2),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF2A231A).withOpacity(0.06),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  // Common Input Decorator
  InputDecoration _inputDecoration({
    required String hint,
    String? errorText,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      suffixIcon: suffixIcon,
      hintStyle: GoogleFonts.inter(
        color: const Color(0xFF9E9589).withOpacity(0.5),
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
      ),
      errorText: errorText,
      errorStyle: GoogleFonts.inter(
        color: const Color(0xFFB42318),
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
      ),
      filled: true,
      fillColor: Colors.white.withOpacity(0.85),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFDCCFBE)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFBA8A55), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFB42318)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFB42318), width: 1.5),
      ),
    );
  }

  BoxDecoration _inputContainerBox() {
    return BoxDecoration(
      color: Colors.white.withOpacity(0.85),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0xFFDCCFBE)),
    );
  }

  Widget _buildFormField({
    required String label,
    required Widget child,
    String? errorText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
            color: const Color(0xFF5E574E),
          ),
        ),
        const SizedBox(height: 6),
        child,
        if (errorText != null && errorText.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            errorText,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFFB42318),
            ),
          ),
        ],
      ],
    );
  }
}
