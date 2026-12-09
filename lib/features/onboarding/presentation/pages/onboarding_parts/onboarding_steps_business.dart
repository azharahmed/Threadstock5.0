// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../onboarding_page.dart';

extension _OnboardingStepsBusiness on _OnboardingPageState {
  LocationRange? _parseLocationRange(String? label) {
    if (label == null) return null;
    final clean = label.replaceAll(' ', '');
    switch (clean) {
      case '1':
        return LocationRange.one;
      case '2-5':
        return LocationRange.twoToFive;
      case '6-20':
        return LocationRange.sixToTwenty;
      case '20+':
        return LocationRange.twentyPlus;
      default:
        return null;
    }
  }

  /// Authoritative current business / workspace display name across all onboarding pages.
  /// Before Business is saved: Setting up: Your Workspace
  /// After saving Business successfully: Setting up: [Business Name]
  String get _currentBusinessDisplayName {
    final progress = _repository.currentProgress;
    final activeBizName =
        CurrentBusinessService.instance.currentBusiness?.legalName;
    if (activeBizName != null && activeBizName.trim().isNotEmpty) {
      return activeBizName.trim();
    }
    final progressName = progress.businessName;
    if (progressName != null && progressName.trim().isNotEmpty) {
      return progressName.trim();
    }
    return 'Your Workspace';
  }

  List<String> get _availableLocations {
    final list = <String>[];
    for (final loc in _configuredLocations) {
      final name = loc['name'];
      if (name != null &&
          name.trim().isNotEmpty &&
          !list.contains(name.trim())) {
        list.add(name.trim());
      }
    }
    return list;
  }

  bool _validateLocationStep() {
    final name = _locationNameController.text.trim();
    final type = _selectedLocationType?.trim();
    final street = _streetController.text.trim();
    final city = _cityController.text.trim();
    final postal = _postalController.text.trim();

    final postalValidation = CountryCurrencyReference.validatePostalCode(
      _selectedCountryCode,
      postal,
    );

    _updateState(() {
      _locationNameError = name.isEmpty ? 'Enter a location name.' : null;
      _locationTypeError = (type == null || type.isEmpty)
          ? 'Select a location type.'
          : null;
      _streetError = street.isEmpty ? 'Enter a street address.' : null;
      _cityError = city.isEmpty ? 'Enter a city.' : null;
      _postalError = postalValidation;
    });

    return name.isNotEmpty &&
        type != null &&
        type.isNotEmpty &&
        street.isNotEmpty &&
        city.isNotEmpty &&
        postalValidation == null;
  }

  void _editLocation(int index) {
    if (index >= 0 && index < _configuredLocations.length) {
      final loc = _configuredLocations[index];
      _updateState(() {
        _editingLocationIndex = index;
        _locationNameController.text = loc['name'] ?? '';
        _selectedLocationType = loc['type']?.trim().isNotEmpty == true
            ? loc['type']
            : null;
        _streetController.text = loc['street'] ?? '';
        _cityController.text = loc['city'] ?? '';
        _postalController.text = loc['postal'] ?? '';
        _useCorporateRules = loc['useCorporateRules'] == 'true';
        _googlePlaceId = loc['google_place_id']?.trim().isNotEmpty == true
            ? loc['google_place_id']
            : null;
        _selectedLatitude = loc['latitude']?.trim().isNotEmpty == true
            ? double.tryParse(loc['latitude']!)
            : null;
        _selectedLongitude = loc['longitude']?.trim().isNotEmpty == true
            ? double.tryParse(loc['longitude']!)
            : null;
        _formattedAddress = loc['formatted_address']?.trim().isNotEmpty == true
            ? loc['formatted_address']
            : null;
        _isGoogleVerified = loc['is_verified'] == 'true';
        _locationNameError = null;
        _locationTypeError = null;
        _streetError = null;
        _cityError = null;
        _postalError = null;
      });
    }
  }

  void _removeLocation(int index) {
    _updateState(() {
      if (_editingLocationIndex == index) {
        _editingLocationIndex = null;
        _locationNameController.clear();
        _streetController.clear();
        _cityController.clear();
        _postalController.clear();
        _googlePlaceId = null;
        _selectedLatitude = null;
        _selectedLongitude = null;
        _formattedAddress = null;
        _stateRegion = null;
        _isGoogleVerified = false;
      } else if (_editingLocationIndex != null &&
          _editingLocationIndex! > index) {
        _editingLocationIndex = _editingLocationIndex! - 1;
      }
      _configuredLocations.removeAt(index);

      // Re-evaluate if any remaining locations require review
      bool hasInvalid = false;
      for (final loc in _configuredLocations) {
        if (!CountryCurrencyReference.isValidPostalCode(
          _selectedCountryCode,
          loc['postal'],
        )) {
          hasInvalid = true;
          break;
        }
      }
      if (!hasInvalid) {
        _locationReviewRequired = false;
        _locationReviewMessage = null;
      }
    });
  }

  void _onCurrentBusinessChanged() {
    if (mounted) {
      _updateState(() {});
    }
  }

  bool _validateStep1Business() {
    final businessName = _businessNameController.text.trim();
    final businessTypeIsValid =
        _selectedIndustry != null && _selectedIndustry!.trim().isNotEmpty;
    final countryIsValid =
        _selectedCountryCode != null && _selectedCountryCode!.trim().isNotEmpty;
    final currencyIsValid =
        _selectedCurrencyCode != null &&
        _selectedCurrencyCode!.trim().isNotEmpty;
    final locationsIsValid = _selectedLocationRange != null;

    _updateState(() {
      _businessNameError = businessName.isEmpty
          ? 'Enter your legal business name.'
          : null;
      _industryError = businessTypeIsValid
          ? null
          : 'Select your business type.';
      _countryError = countryIsValid ? null : 'Select your country.';
      _currencyError = currencyIsValid ? null : 'Select your primary currency.';
      _locationRangeError = locationsIsValid
          ? null
          : 'Select the number of active locations.';
    });

    return businessName.isNotEmpty &&
        businessTypeIsValid &&
        countryIsValid &&
        currencyIsValid &&
        locationsIsValid;
  }

  String _locationRangeDbValue(LocationRange range) {
    switch (range) {
      case LocationRange.one:
        return '1';
      case LocationRange.twoToFive:
        return '2-5';
      case LocationRange.sixToTwenty:
        return '6-20';
      case LocationRange.twentyPlus:
        return '20+';
    }
  }

  String _locationRangeLabel(LocationRange range) {
    switch (range) {
      case LocationRange.one:
        return '1';
      case LocationRange.twoToFive:
        return '2 - 5';
      case LocationRange.sixToTwenty:
        return '6 - 20';
      case LocationRange.twentyPlus:
        return '20+';
    }
  }

  // ==========================================
  // STEP 1: BUSINESS PROFILE (Canonical Step 1 of 5)
  // ==========================================
  Widget _buildStep1Business() {
    final progress = _repository.currentProgress;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return ConstrainedBox(
      key: const ValueKey('step_1_business'),
      constraints: const BoxConstraints(maxWidth: 540),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 20 : 36,
          vertical: isMobile ? 24 : 34,
        ),
        decoration: _cardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'STEP 2 OF 6 — BUSINESS',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
                color: const Color(0xFFBA8A55),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Tell us about your business',
              style: GoogleFonts.cormorantGaramond(
                fontSize: isMobile ? 28 : 34,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF161412),
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Provide your legal and operational details to configure your workspace.',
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
            const SizedBox(height: 22),

            // Field 1: Legal Business Name
            _buildFormField(
              label: 'LEGAL BUSINESS NAME *',
              child: TextFormField(
                controller: _businessNameController,
                onChanged: (_) {
                  if (_businessNameError != null) {
                    _updateState(() {
                      _businessNameError = null;
                    });
                  }
                },
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF1E1C1A),
                ),
                decoration: _inputDecoration(
                  hint: 'e.g. Acme Sartoria',
                  errorText: _businessNameError,
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Field 2: Industry / Business Type
            _buildFormField(
              label: 'INDUSTRY / BUSINESS TYPE *',
              child: DropdownButtonFormField<String>(
                value: _selectedIndustry,
                isExpanded: true,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF1E1C1A),
                ),
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xFF7A7268),
                  size: 20,
                ),
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(10),
                hint: Text(
                  'Select business type',
                  style: GoogleFonts.inter(
                    color: const Color(0xFF9E9589).withOpacity(0.5),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                decoration: _inputDecoration(
                  hint: 'Select business type',
                  errorText: _industryError,
                ).copyWith(prefixIcon: null),
                items: const [
                  DropdownMenuItem(
                    value: 'Boutique & Designer Wear',
                    child: Text('Boutique & Designer Wear'),
                  ),
                  DropdownMenuItem(
                    value: 'Couture & Bespoke Studio',
                    child: Text('Couture & Bespoke Studio'),
                  ),
                  DropdownMenuItem(
                    value: 'Luxury Ready-to-Wear',
                    child: Text('Luxury Ready-to-Wear'),
                  ),
                  DropdownMenuItem(
                    value: 'Footwear & Leather Goods',
                    child: Text('Footwear & Leather Goods'),
                  ),
                  DropdownMenuItem(
                    value: 'Jewelry & High Accessories',
                    child: Text('Jewelry & High Accessories'),
                  ),
                  DropdownMenuItem(
                    value: 'Multi-brand Fashion / Department',
                    child: Text('Multi-brand Fashion / Department'),
                  ),
                ],
                onChanged: (val) {
                  _updateState(() {
                    _selectedIndustry = val;
                    _industryError = null;
                  });
                },
              ),
            ),
            const SizedBox(height: 18),

            // Field 3 & 4: Country & Primary Currency
            Row(
              children: [
                // COUNTRY
                Expanded(
                  child: _buildFormField(
                    label: 'COUNTRY *',
                    errorText: _countryError,
                    child: DropdownButtonFormField<String>(
                      value: _selectedCountryCode,
                      isExpanded: true,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Color(0xFF7A7268),
                        size: 20,
                      ),
                      dropdownColor: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      hint: Text(
                        'Select country',
                        style: GoogleFonts.inter(
                          color: const Color(0xFF9E9589).withOpacity(0.5),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      decoration: _inputDecoration(
                        hint: 'Select country',
                        errorText: _countryError,
                      ),
                      items: CountryCurrencyReference.countryDropdownItems(),
                      onChanged: _handleCountryChanged,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),

                // PRIMARY CURRENCY
                Expanded(
                  child: _buildFormField(
                    label: 'PRIMARY CURRENCY *',
                    errorText: _currencyError,
                    child: DropdownButtonFormField<String>(
                      value: _selectedCurrencyCode,
                      isExpanded: true,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Color(0xFF7A7268),
                        size: 20,
                      ),
                      dropdownColor: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      hint: Text(
                        'Select currency',
                        style: GoogleFonts.inter(
                          color: const Color(0xFF9E9589).withOpacity(0.5),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      decoration: _inputDecoration(
                        hint: 'Select currency',
                        errorText: _currencyError,
                      ),
                      items: CountryCurrencyReference.currencyDropdownItems(),
                      onChanged: _handleCurrencyChanged,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_currencySuggestion != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F2EA),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE4D7C3), width: 1),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        _currencySuggestion!,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF5E574E),
                        ),
                      ),
                    ),
                    if (_selectedCountryCode != null)
                      TextButton(
                        onPressed: () {
                          final defaultCurrency =
                              CountryCurrencyReference.primaryCurrencyForCountry(
                                _selectedCountryCode,
                              );
                          _updateState(() {
                            _selectedCurrencyCode = defaultCurrency;
                            _currencySelectionMode =
                                CurrencySelectionMode.automatic;
                            _currencySuggestion = null;
                            _currencyError = null;
                          });
                        },
                        child: Text(
                          'Use ${CountryCurrencyReference.currencyLabel(CountryCurrencyReference.primaryCurrencyForCountry(_selectedCountryCode))}',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFBA8A55),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),

            // Field 5: Number of active operational locations
            _buildFormField(
              label: 'NUMBER OF ACTIVE OPERATIONAL LOCATIONS *',
              errorText: _locationRangeError,
              child: Row(
                children: [
                  for (final range in [
                    LocationRange.one,
                    LocationRange.twoToFive,
                    LocationRange.sixToTwenty,
                    LocationRange.twentyPlus,
                  ])
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: range != LocationRange.twentyPlus ? 8 : 0,
                        ),
                        child: InkWell(
                          onTap: () {
                            _updateState(() {
                              _selectedLocationRange = range;
                              _locationRangeError = null;
                            });
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            height: 44,
                            decoration: BoxDecoration(
                              color: _selectedLocationRange == range
                                  ? const Color(0xFFFBF7EE)
                                  : Colors.white.withOpacity(0.85),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _selectedLocationRange == range
                                    ? const Color(0xFFBA8A55)
                                    : const Color(0xFFDCCFBE),
                                width: _selectedLocationRange == range
                                    ? 1.5
                                    : 1.0,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              _locationRangeLabel(range),
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: _selectedLocationRange == range
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: _selectedLocationRange == range
                                    ? const Color(0xFF1E1C1A)
                                    : const Color(0xFF5E574E),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 26),

            if (_step1ErrorMessage != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F0),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFFA39E)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: Color(0xFFCF1322),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _step1ErrorMessage!,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFCF1322),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Continue to Locations Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _isSavingBusinessStep
                    ? null
                    : _continueFromBusinessStep,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(
                    0xFF1E1C1A,
                  ).withOpacity(0.6),
                  disabledForegroundColor: Colors.white.withOpacity(0.8),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: _isSavingBusinessStep
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Saving Business...',
                            style: GoogleFonts.inter(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        'Continue to Locations',
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // STEP 2: LOCATION (Nodes)
  // ==========================================
  Widget _buildStep2Location() {
    final progress = _repository.currentProgress;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return ConstrainedBox(
      key: const ValueKey('step_2_location'),
      constraints: const BoxConstraints(maxWidth: 1040),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left Main Form Card
          Expanded(
            flex: 3,
            child: Container(
              padding: EdgeInsets.all(isMobile ? 20 : 36),
              decoration: _cardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'STEP 3 OF 6 — LOCATION',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                          color: const Color(0xFFBA8A55),
                        ),
                      ),
                      if (_selectedCountryCode != null &&
                          _selectedCountryCode!.isNotEmpty)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE3D5),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.public_rounded,
                                  size: 13,
                                  color: Color(0xFF6B6358),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    '${CountryCurrencyReference.countryNameFor(_selectedCountryCode)} (${_selectedCountryCode!})',
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF3B362F),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _editingLocationIndex != null
                        ? 'Edit location'
                        : (_configuredLocations.isEmpty
                              ? 'Create your first location'
                              : 'Add another location'),
                    style: GoogleFonts.cormorantGaramond(
                      fontSize: isMobile ? 28 : 34,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF161412),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Set up your warehouse, boutique, or fulfillment center.',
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
                  const SizedBox(height: 18),
                  if (_locationReviewRequired) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDBA74)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Color(0xFFC2410C),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _locationReviewMessage ??
                                  'Country changed. Please review your location details.',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF9A3412),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

                  // Configured Locations Chips (if any)
                  if (_configuredLocations.isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'CONFIGURED LOCATIONS (${_configuredLocations.length})',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                            color: const Color(0xFF7A7268),
                          ),
                        ),
                        if (_editingLocationIndex != null)
                          TextButton(
                            onPressed: () {
                              _updateState(() {
                                _editingLocationIndex = null;
                                _locationNameController.clear();
                                _streetController.clear();
                                _cityController.clear();
                                _postalController.clear();
                              });
                            },
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Cancel Edit',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF9E3A3A),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: List.generate(_configuredLocations.length, (
                        idx,
                      ) {
                        final loc = _configuredLocations[idx];
                        final isEditing = _editingLocationIndex == idx;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: isEditing
                                ? const Color(0xFFF9F1E5)
                                : const Color(0xFFFAF7F2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isEditing
                                  ? const Color(0xFFBA8A55)
                                  : const Color(0xFFE5DACD),
                              width: isEditing ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                loc['type'] == 'Warehouse'
                                    ? Icons.warehouse_outlined
                                    : Icons.storefront_outlined,
                                size: 15,
                                color: const Color(0xFFBA8A55),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  loc['name'] ?? '',
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEDE3D5),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  loc['type'] ?? '',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF6B6358),
                                  ),
                                ),
                              ),
                              if (!CountryCurrencyReference.isValidPostalCode(
                                _selectedCountryCode,
                                loc['postal'],
                              )) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEE2E2),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Needs review',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF991B1B),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => _editLocation(idx),
                                borderRadius: BorderRadius.circular(4),
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.edit_outlined,
                                    size: 14,
                                    color: Color(0xFF7A7268),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => _removeLocation(idx),
                                borderRadius: BorderRadius.circular(4),
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: Color(0xFF9E3A3A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 18),
                    const Divider(color: Color(0xFFE5DACD), height: 1),
                    const SizedBox(height: 18),
                  ],

                  // Location Name & Type
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: _buildFormField(
                          label: 'LOCATION NAME *',
                          errorText: _locationNameError,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: _locationNameController,
                                onChanged: _onLocationNameChanged,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                ),
                                decoration: _inputDecoration(
                                  hint: 'Enter location name',
                                  suffixIcon: _isSearchingName
                                      ? const Padding(
                                          padding: EdgeInsets.all(12),
                                          child: SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    Color(0xFFBA8A55),
                                                  ),
                                            ),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.search_rounded,
                                          size: 18,
                                          color: Color(0xFF9E9589),
                                        ),
                                ),
                              ),
                              if (_namePredictions.isNotEmpty ||
                                  _nameSearchNotice != null ||
                                  _isSearchingName)
                                _buildPredictionsDropdown(
                                  predictions: _namePredictions,
                                  isSearching: _isSearchingName,
                                  notice: _nameSearchNotice,
                                  onSelect: _selectNamePrediction,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 2,
                        child: _buildFormField(
                          label: 'TYPE *',
                          errorText: _locationTypeError,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: _inputContainerBox(),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedLocationType,
                                hint: Text(
                                  'Select location type',
                                  style: GoogleFonts.inter(
                                    color: const Color(
                                      0xFF9E9589,
                                    ).withOpacity(0.5),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                isExpanded: true,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                ),
                                items:
                                    [
                                      'Flagship Store',
                                      'Retail Store',
                                      'Warehouse',
                                      'Stockroom',
                                      'Showroom',
                                      'Office',
                                      'Other',
                                    ].map((value) {
                                      return DropdownMenuItem<String>(
                                        value: value,
                                        child: Text(
                                          value,
                                          style: GoogleFonts.inter(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                onChanged: (val) {
                                  _updateState(() {
                                    _selectedLocationType = val;
                                    _locationTypeError = null;
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Street Address
                  _buildFormField(
                    label: 'STREET ADDRESS *',
                    errorText: _streetError,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _streetController,
                          onChanged: _onStreetAddressChanged,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                          decoration: _inputDecoration(
                            hint: 'Enter street address',
                            suffixIcon: _isSearchingStreet
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Color(0xFFBA8A55),
                                            ),
                                      ),
                                    ),
                                  )
                                : const Icon(
                                    Icons.place_outlined,
                                    size: 18,
                                    color: Color(0xFF9E9589),
                                  ),
                          ),
                        ),
                        if (_streetPredictions.isNotEmpty ||
                            _streetSearchNotice != null ||
                            _isSearchingStreet)
                          _buildPredictionsDropdown(
                            predictions: _streetPredictions,
                            isSearching: _isSearchingStreet,
                            notice: _streetSearchNotice,
                            onSelect: _selectStreetPrediction,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // City & Postal Code
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: _buildFormField(
                          label: 'CITY *',
                          errorText: _cityError,
                          child: TextField(
                            controller: _cityController,
                            onChanged: (_) => _updateState(() => _cityError = null),
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                            decoration: _inputDecoration(hint: 'Enter city'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 2,
                        child: _buildFormField(
                          label:
                              CountryCurrencyReference.postalCodeLabelForCountry(
                                _selectedCountryCode,
                              ),
                          errorText: _postalError,
                          child: TextField(
                            controller: _postalController,
                            onChanged: (_) =>
                                _updateState(() => _postalError = null),
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                            decoration: _inputDecoration(
                              hint:
                                  CountryCurrencyReference.postalCodeHintForCountry(
                                    _selectedCountryCode,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Checkbox: Use main corporate currency
                  InkWell(
                    onTap: () => _updateState(
                      () => _useCorporateRules = !_useCorporateRules,
                    ),
                    borderRadius: BorderRadius.circular(6),
                    child: Row(
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: _useCorporateRules
                                ? const Color(0xFFBA8A55)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: const Color(0xFFBA8A55),
                              width: 1.5,
                            ),
                          ),
                          child: _useCorporateRules
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Use main corporate currency and tax rules for this node',
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF3B362F),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Inherits ${_selectedCurrencyCode ?? 'AUD'} currency and $_resolvedTaxSystemLabel from ${CountryCurrencyReference.countryNameFor(_selectedCountryCode)} business profile.',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF7A7268),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Real Google Maps View + Coordinates & Verified / Manual Summary
                  GoogleLocationMapView(
                    latitude: _selectedLatitude,
                    longitude: _selectedLongitude,
                    placeName: _locationNameController.text.trim(),
                    formattedAddress: _formattedAddress,
                    streetAddress: _streetController.text.trim(),
                    city: _cityController.text.trim(),
                    postalCode: _postalController.text.trim(),
                    state: _stateRegion,
                    country: CountryCurrencyReference.countryNameFor(
                      _selectedCountryCode,
                    ),
                    isVerified: _isGoogleVerified,
                    interactive: true,
                    onCoordinatesChanged: (newLatLng) {
                      _updateState(() {
                        _selectedLatitude = newLatLng.latitude;
                        _selectedLongitude = newLatLng.longitude;
                      });
                    },
                  ),

                  if (_locationSaveError != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF1F0),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFFA39E)),
                      ),
                      child: Text(
                        _locationSaveError!,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFCF1322),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 28),

                  // Bottom Action Row
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 12,
                    children: [
                      TextButton.icon(
                        onPressed: _addOrUpdateLocation,
                        icon: Icon(
                          _editingLocationIndex != null
                              ? Icons.check_rounded
                              : Icons.add_rounded,
                          size: 18,
                          color: const Color(0xFFBA8A55),
                        ),
                        label: Text(
                          _editingLocationIndex != null
                              ? 'Update location'
                              : 'Add another location',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFBA8A55),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 46,
                        child: ElevatedButton.icon(
                          onPressed: _isSavingLocationStep
                              ? null
                              : _saveAndContinueStep1,
                          iconAlignment: IconAlignment.end,
                          icon: _isSavingLocationStep
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Colors.white,
                                    ),
                                  ),
                                )
                              : const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 16,
                                ),
                          label: Text(
                            _isSavingLocationStep
                                ? 'Saving Location...'
                                : 'Save & Continue',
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
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 20),

          // Right Info Card: UNDERSTANDING LOCATIONS
          Expanded(
            flex: 2,
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: _cardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 20,
                        color: Color(0xFFBA8A55),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'UNDERSTANDING LOCATIONS',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.9,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'ThreadStock uses locations to represent the places where your inventory is stored, sold, or moved. You can add stores, warehouses, showrooms, or other operational locations as your business grows.',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      height: 1.5,
                      color: const Color(0xFF5E574E),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Divider(color: Color(0xFFE5DACD), height: 1),
                  const SizedBox(height: 20),
                  Text(
                    'GOOD TO KNOW',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.9,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const _BulletItem(
                    text: 'You can add more locations anytime.',
                  ),
                  const SizedBox(height: 11),
                  const _BulletItem(
                    text:
                        'Each location can have its own inventory and stock levels.',
                  ),
                  const SizedBox(height: 11),
                  const _BulletItem(
                    text: 'Products can be transferred between locations.',
                  ),
                  const SizedBox(height: 11),
                  const _BulletItem(
                    text:
                        'Currency and tax settings can be inherited from your main business settings.',
                  ),
                  const SizedBox(height: 11),
                  const _BulletItem(
                    text:
                        'You can control which team members have access to each location.',
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9F3EA),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE5DACD)),
                    ),
                    child: Text(
                      'This will work for small shops, multi-store brands, warehouses, and larger businesses without assuming a specific setup.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        height: 1.45,
                        color: const Color(0xFF6B6358),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
