// ignore_for_file: deprecated_member_use
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../data/business_profile_repository.dart';

import 'settings_read_scope.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class BusinessProfileView extends StatefulWidget {
  const BusinessProfileView({super.key, this.repository});

  final BusinessProfileRepository? repository;

  @override
  State<BusinessProfileView> createState() => _BusinessProfileViewState();
}

class _BusinessProfileViewState extends State<BusinessProfileView>
    with SettingsReadScope<BusinessProfileView> {
  late final BusinessProfileRepository _repository;

  // Business Identity
  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _legalEntityController = TextEditingController();
  String _businessType = 'Apparel & Accessories Retail';
  String _registeredCountry = 'India (IN)';
  String? _currentLogoUrl;

  // Contact Matrix
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _websiteController = TextEditingController();

  // Registered Office Address
  final TextEditingController _streetAddressController =
      TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _postalCodeController = TextEditingController();

  // System Localization
  String _defaultLanguage = 'English (United States)';
  String _timezone = 'India Standard Time (GMT+5:30)';
  String _accountingCurrency = 'INR (₹) - Indian Rupee';

  // Tax & GST Compliance
  bool _gstRegistered = false;
  final TextEditingController _gstinController = TextEditingController();
  String _taxSystem = 'GST — India';

  bool _isLoading = true;
  String _readStatus = 'unavailable';
  bool _readConfirmed = false;
  List<String> _cachedFields = const [];
  static const _profileFieldLabels = {
    'display_name': 'Business name',
    'legal_entity_name': 'Legal entity name',
    'business_type': 'Business type',
    'registered_country': 'Registered country',
    'primary_currency': 'Primary currency',
    'default_language': 'Default language',
    'timezone': 'Time zone',
    'email': 'Email',
    'phone': 'Phone',
    'website': 'Website',
    'street_address': 'Street address',
    'city': 'City',
    'postal_code': 'Postal code',
    'gst_registered': 'GST registration',
    'gstin': 'GSTIN',
    'tax_system': 'Tax system',
  };
  bool _isSaving = false;
  bool _isUploadingLogo = false;
  bool _logoNeedsRefresh = false;
  int _logoScopeRevision = 0;
  String _savedLegalName = '';
  (bool, String?, String) _savedTax = (false, null, 'GST — India');

  bool get _canEditLegalName =>
      AuthorizationService.instance.isOwner &&
      AuthorizationService.instance.can('settings.manage');

  bool get _canUploadLogo =>
      AuthorizationService.instance.can('inventory.manage');

  (bool, String?, String) get _taxFields => (
    _gstRegistered,
    _gstRegistered ? _gstinController.text.trim() : null,
    _taxSystem,
  );

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? BusinessProfileRepository();
    AuthorizationService.instance.addListener(_authorizationChanged);
    _loadProfile();
  }

  void _authorizationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void reloadSettingsScope() {
    _logoScopeRevision++;
    _isUploadingLogo = false;
    _logoNeedsRefresh = false;
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final revision = beginSettingsRead();
    final bizId = settingsBusinessId;
    setState(() {
      _isLoading = bizId != null;
      _isSaving = false;
      _readConfirmed = false;
      _readStatus = 'unavailable';
    });
    if (bizId == null) return;

    try {
      final data = await _repository.loadProfile(businessId: bizId);
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _readStatus = data['profile_read_status'] as String? ?? 'unavailable';
        _readConfirmed = data['profile_read_confirmed'] == true;
        if (data['logo_read_confirmed'] == true) _logoNeedsRefresh = false;
        _cachedFields =
            (data['cached_profile_fields'] as List<String>?)
                ?.map((key) => _profileFieldLabels[key])
                .whereType<String>()
                .toList() ??
            const [];
        _currentLogoUrl = null;
        _businessNameController.clear();
        _legalEntityController.clear();
        _emailController.clear();
        _phoneController.clear();
        _websiteController.clear();
        _streetAddressController.clear();
        _cityController.clear();
        _postalCodeController.clear();
        _gstinController.clear();
        if (data['display_name'] != null &&
            (data['display_name'] as String).isNotEmpty) {
          _businessNameController.text = data['display_name'] as String;
        }
        if (data['legal_entity_name'] != null &&
            (data['legal_entity_name'] as String).isNotEmpty) {
          _legalEntityController.text = data['legal_entity_name'] as String;
        }
        if (data['business_type'] != null) {
          _businessType = data['business_type'] as String;
        }
        if (data['registered_country'] != null) {
          _registeredCountry = data['registered_country'] as String;
        }
        if (data['email'] != null) {
          _emailController.text = data['email'] as String;
        }
        if (data['phone'] != null) {
          _phoneController.text = data['phone'] as String;
        }
        if (data['website'] != null) {
          _websiteController.text = data['website'] as String;
        }
        if (data['street_address'] != null) {
          _streetAddressController.text = data['street_address'] as String;
        }
        if (data['city'] != null) {
          _cityController.text = data['city'] as String;
        }
        if (data['postal_code'] != null) {
          _postalCodeController.text = data['postal_code'] as String;
        }
        if (data['default_language'] != null) {
          _defaultLanguage = data['default_language'] as String;
        }
        if (data['timezone'] != null) {
          _timezone = data['timezone'] as String;
        }
        if (data['primary_currency'] != null) {
          _accountingCurrency = data['primary_currency'] as String;
        }
        if (data['logo_url'] != null) {
          _currentLogoUrl = data['logo_url'] as String;
        }
        _gstRegistered = data['gst_registered'] as bool? ?? false;
        if (data['gstin'] != null) {
          _gstinController.text = data['gstin'] as String;
        }
        _taxSystem = data['tax_system'] as String? ?? 'GST — India';
        _savedLegalName = _legalEntityController.text.trim();
        _savedTax = _taxFields;
        _isLoading = false;
      });
    } catch (e) {
      AppLogger.warn('BusinessProfileView', 'Error loading business profile: $e');
      if (isCurrentSettingsRead(revision)) {
        setState(() {
          _readStatus = 'unavailable';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _pickAndUploadLogo() async {
    final bizId = settingsBusinessId;
    if (bizId == null || !_canUploadLogo || _isUploadingLogo || _logoNeedsRefresh) {
      return;
    }
    final revision = _logoScopeRevision;
    bool isCurrent() => mounted && revision == _logoScopeRevision;

    setState(() => _isUploadingLogo = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        withData: true,
        lockParentWindow: true,
      );
      if (!isCurrent() || result == null || result.files.isEmpty) return;
      if (!_canUploadLogo) {
        _showFeedback(
          'You do not have permission to change the company logo.',
          isError: true,
        );
        return;
      }
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        _showFeedback('Could not read the selected logo file.', isError: true);
        return;
      }

      final url = await _repository.uploadLogo(
        businessId: bizId,
        bytes: bytes,
        fileName: file.name,
      );
      if (!isCurrent() || !_canUploadLogo) return;
      setState(() => _currentLogoUrl = url);
      _showFeedback('Company logo updated successfully.');
    } on StorageException catch (error) {
      if (!isCurrent()) return;
      final message = switch (error.statusCode) {
        '401' => 'Sign in again to upload a company logo.',
        '403' => 'You do not have permission to change the company logo.',
        '413' => 'The selected logo is too large.',
        _ => 'Could not confirm the logo upload.',
      };
      if (message == 'Could not confirm the logo upload.') {
        setState(() => _logoNeedsRefresh = true);
      }
      _showFeedback(message, isError: true);
    } catch (_) {
      if (isCurrent()) {
        setState(() => _logoNeedsRefresh = true);
        _showFeedback('Could not confirm the logo upload.', isError: true);
      }
    } finally {
      if (isCurrent()) setState(() => _isUploadingLogo = false);
    }
  }

  Future<void> _saveProfile() async {
    final bizId = settingsBusinessId;
    final authorization = AuthorizationService.instance;
    if (bizId == null ||
        _isLoading ||
        _isSaving ||
        !_readConfirmed ||
        !authorization.can('settings.manage')) {
      return;
    }
    if (_businessNameController.text.trim().isEmpty) {
      _showFeedback('Business Name is required.', isError: true);
      return;
    }
    final legalName = _legalEntityController.text.trim();
    final saveLegalName = _canEditLegalName && legalName != _savedLegalName;
    if (saveLegalName && legalName.isEmpty) {
      _showFeedback('Legal Entity Name is required.', isError: true);
      return;
    }
    final tax = _taxFields;
    final saveTax = tax != _savedTax;
    if (saveTax && tax.$1 && tax.$2!.isEmpty) {
      _showFeedback(
        'GSTIN is required when GST Registered is enabled.',
        isError: true,
      );
      return;
    }

    final revision = beginSettingsRead();
    setState(() => _isSaving = true);
    try {
      await _repository.saveProfile(
        businessId: bizId,
        displayName: _businessNameController.text.trim(),
        legalEntityName: saveLegalName ? legalName : null,
        businessType: _businessType,
        registeredCountry: _registeredCountry,
        primaryCurrency: _accountingCurrency,
        defaultLanguage: _defaultLanguage,
        timezone: _timezone,
        email: _emailController.text.trim(),
        phone: _phoneController.text.trim(),
        website: _websiteController.text.trim(),
        streetAddress: _streetAddressController.text.trim(),
        city: _cityController.text.trim(),
        postalCode: _postalCodeController.text.trim(),
        gstRegistered: saveTax ? tax.$1 : null,
        gstin: saveTax ? tax.$2 : null,
        taxSystem: saveTax ? tax.$3 : null,
      );
      if (!isCurrentSettingsRead(revision)) return;
      if (saveLegalName) {
        _savedLegalName = legalName;
        if (_canEditLegalName) {
          CurrentBusinessService.instance.updateConfirmedLegalName(
            bizId,
            legalName,
          );
        }
      }
      if (saveTax) _savedTax = tax;
      if (authorization.can('settings.manage')) {
        _showFeedback('Business profile saved.');
      }
    } on PostgrestException catch (error) {
      if (!isCurrentSettingsRead(revision)) return;
      final message = switch (error.code) {
        '401' || 'PGRST301' || 'PGRST303' =>
          'Sign in again to save the Business Profile.',
        '42501' ||
        '403' => 'You do not have permission to make these changes.',
        'P0002' => 'Complete commerce setup before changing tax settings.',
        'PGRST202' => 'Saving the Business Profile is unavailable.',
        '22023' || '23514' => 'Check the Business Profile and tax values.',
        _ => null,
      };
      if (message == null) {
        _showUnconfirmedSave();
      } else {
        _showFeedback(message, isError: true);
      }
    } catch (e) {
      if (isCurrentSettingsRead(revision)) _showUnconfirmedSave();
    } finally {
      if (isCurrentSettingsRead(revision)) setState(() => _isSaving = false);
    }
  }

  void _showUnconfirmedSave() {
    setState(() => _readConfirmed = false);
    _showFeedback(
      'Could not confirm the Business Profile save.',
      isError: true,
    );
  }

  @override
  void dispose() {
    AuthorizationService.instance.removeListener(_authorizationChanged);
    _businessNameController.dispose();
    _legalEntityController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _websiteController.dispose();
    _streetAddressController.dispose();
    _cityController.dispose();
    _postalCodeController.dispose();
    _gstinController.dispose();
    super.dispose();
  }

  void _showFeedback(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_rounded,
              color: isError
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: isError
            ? const Color(0xFF991B1B)
            : const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 80),
          child: CircularProgressIndicator(color: Color(0xFFBA8A55)),
        ),
      );
    }

    if (_readStatus == 'unavailable') {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Business Profile is unavailable.'),
            if (settingsBusinessId != null)
              TextButton(onPressed: _loadProfile, child: const Text('Retry')),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 20,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Row: Business Profile Title + Subtitle + Save Changes CTA
              _buildHeader(),
              if (_readStatus != 'current' || !_readConfirmed || _logoNeedsRefresh) ...[
                const SizedBox(height: 12),
                Text(switch (_readStatus) {
                  'current' when !_readConfirmed => 'Refresh the profile to verify the last save.',
                  'current' => 'Refresh the profile to check the latest saved logo.',
                  'cached' =>
                    'Cached values — ${_cachedFields.join(', ')}. Refresh to verify the latest settings.',
                  _ =>
                    'Some Business Profile values are unavailable or use form defaults.',
                }),
                TextButton(
                  onPressed: _isSaving || _isUploadingLogo
                      ? null
                      : _loadProfile,
                  child: const Text('Refresh profile'),
                ),
              ],
              const SizedBox(height: 24),

              // Card 1: Business Identity & Brand Logo
              _buildBusinessIdentityCard(),
              const SizedBox(height: 18),

              // Card 2: Contact Matrix
              _buildContactMatrixCard(),
              const SizedBox(height: 18),

              // Card 3: Registered Office Address
              _buildOfficeAddressCard(),
              const SizedBox(height: 18),

              // Card 4: System Localization
              _buildLocalizationCard(),
              const SizedBox(height: 18),

              // Card 5: Tax & GST Compliance
              _buildTaxAndGstCard(),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // HEADER ROW: Business Profile Title + Save Changes Button
  // ========================================================
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Title & Description
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Business Profile',
                style: GoogleFonts.inter(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Update workspace identity parameters, registry addresses, contact details, and localization matrices.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6E665B),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),

        // Save Changes Button — requires settings.manage
        if (AuthorizationService.instance.can('settings.manage'))
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _isSaving || !_readConfirmed ? null : _saveProfile,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF382718),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E1C1A).withOpacity(0.12),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isSaving)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    else
                      const Icon(
                        Icons.save_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                    const SizedBox(width: 8),
                    Text(
                      _isSaving ? 'Saving...' : 'Save Changes',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ========================================================
  // CARD 1: BUSINESS IDENTITY & BRAND LOGO
  // ========================================================
  Widget _buildBusinessIdentityCard() {
    return _buildCardContainer(
      icon: Icons.business_outlined,
      title: 'BUSINESS IDENTITY',
      subtitle: 'Basic information and brand assets for your business entity.',
      child: Column(
        children: [
          // Logo Upload / Display section
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5DCD0)),
            ),
            child: Row(
              children: [
                SafeImage(
                  source: _currentLogoUrl,
                  width: 52,
                  height: 52,
                  borderRadius: BorderRadius.circular(8),
                  fallbackIcon: Icons.storefront_rounded,
                  fallbackColor: const Color(0xFFEDE5DA),
                  iconColor: const Color(0xFFBA8A55),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Company Brand Logo',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _canUploadLogo
                            ? 'Upload your business logo for sidebar, invoices, and documents (PNG, JPG, or WEBP).'
                            : 'Changing the logo requires permission to manage inventory.',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF6E665B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _isUploadingLogo || !_canUploadLogo || _logoNeedsRefresh
                      ? null
                      : _pickAndUploadLogo,
                  icon: _isUploadingLogo
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFFBA8A55),
                          ),
                        )
                      : const Icon(Icons.upload_file_rounded, size: 16),
                  label: Text(
                    _currentLogoUrl != null ? 'Change Logo' : 'Upload Logo',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF382718),
                    side: const BorderSide(color: Color(0xFFBA8A55)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Row 1: Business Name * & Legal Entity Name *
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Business Name',
                  isRequired: true,
                  controller: _businessNameController,
                  icon: Icons.storefront_outlined,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildInputField(
                  label: 'Legal Entity Name',
                  isRequired: _canEditLegalName,
                  controller: _legalEntityController,
                  icon: Icons.storefront_outlined,
                  readOnly: !_canEditLegalName,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Row 2: Business Type & Registered Country
          Row(
            children: [
              Expanded(
                child: _buildSelectField(
                  label: 'Business Type',
                  value: _businessType,
                  icon: Icons.storefront_outlined,
                  options: const [
                    'Apparel & Accessories Retail',
                    'Luxury Fashion Wholesale',
                    'Textile Manufacturing',
                    'Haute Couture Studio',
                  ],
                  onSelected: (val) => setState(() => _businessType = val),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSelectField(
                  label: 'Registered Country',
                  value: _registeredCountry,
                  icon: Icons.public_outlined,
                  options: const [
                    'India (IN)',
                    'United States (US)',
                    'United Kingdom (UK)',
                    'United Arab Emirates (AE)',
                    'Singapore (SG)',
                  ],
                  onSelected: (val) => setState(() => _registeredCountry = val),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ========================================================
  // CARD 2: CONTACT MATRIX
  // ========================================================
  Widget _buildContactMatrixCard() {
    return _buildCardContainer(
      icon: Icons.phone_outlined,
      title: 'CONTACT MATRIX',
      subtitle: 'Primary contact information for operational communication.',
      child: Row(
        children: [
          // Operational Email *
          Expanded(
            child: _buildInputField(
              label: 'Operational Email',
              isRequired: true,
              controller: _emailController,
              icon: Icons.mail_outline_rounded,
            ),
          ),
          const SizedBox(width: 16),

          // Billing Phone *
          Expanded(
            child: _buildInputField(
              label: 'Billing Phone',
              isRequired: true,
              controller: _phoneController,
              icon: Icons.phone_outlined,
            ),
          ),
          const SizedBox(width: 16),

          // Public Website
          Expanded(
            child: _buildInputField(
              label: 'Public Website',
              isRequired: false,
              controller: _websiteController,
              icon: Icons.link_rounded,
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // CARD 3: REGISTERED OFFICE ADDRESS
  // ========================================================
  Widget _buildOfficeAddressCard() {
    return _buildCardContainer(
      icon: Icons.location_on_outlined,
      title: 'REGISTERED OFFICE ADDRESS',
      subtitle: 'Legal address registered with authorities.',
      child: Row(
        children: [
          // Street Address Line 1 *
          Expanded(
            flex: 5,
            child: _buildInputField(
              label: 'Street Address Line 1',
              isRequired: true,
              controller: _streetAddressController,
              icon: Icons.apartment_outlined,
            ),
          ),
          const SizedBox(width: 16),

          // City / Region *
          Expanded(
            flex: 4,
            child: _buildInputField(
              label: 'City / Region',
              isRequired: true,
              controller: _cityController,
              icon: Icons.location_city_outlined,
            ),
          ),
          const SizedBox(width: 16),

          // Postal Code *
          Expanded(
            flex: 3,
            child: _buildInputField(
              label: 'Postal Code',
              isRequired: true,
              controller: _postalCodeController,
              icon: Icons.mail_outline_rounded,
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // CARD 4: SYSTEM LOCALIZATION
  // ========================================================
  Widget _buildLocalizationCard() {
    return _buildCardContainer(
      icon: Icons.language_rounded,
      title: 'SYSTEM LOCALIZATION',
      subtitle: 'Regional settings for your workspace.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row of 3 Selectors
          Row(
            children: [
              // Default Language
              Expanded(
                child: _buildSelectField(
                  label: 'Default Language',
                  value: _defaultLanguage,
                  icon: Icons.translate_rounded,
                  options: const [
                    'English (United States)',
                    'English (United Kingdom)',
                    'French (Français)',
                    'Italian (Italiano)',
                  ],
                  onSelected: (val) => setState(() => _defaultLanguage = val),
                ),
              ),
              const SizedBox(width: 16),

              // Timezone
              Expanded(
                child: _buildSelectField(
                  label: 'Timezone',
                  value: _timezone,
                  icon: Icons.access_time_rounded,
                  options: const [
                    'India Standard Time (GMT+5:30)',
                    'Greenwich Mean Time (GMT+0:00)',
                    'Eastern Standard Time (GMT-5:00)',
                    'Pacific Standard Time (GMT-8:00)',
                  ],
                  onSelected: (val) => setState(() => _timezone = val),
                ),
              ),
              const SizedBox(width: 16),

              // Accounting Currency
              Expanded(
                child: _buildSelectField(
                  label: 'Accounting Currency',
                  value: _accountingCurrency,
                  icon: Icons.currency_rupee_rounded,
                  options: const [
                    'INR (₹) - Indian Rupee',
                    'USD (\$) - US Dollar',
                    'EUR (€) - Euro',
                    'GBP (£) - British Pound',
                  ],
                  onSelected: (val) {
                    setState(() => _accountingCurrency = val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Bottom Info Note Box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF5ED),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: Color(0xFFBA8A55),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Changes will be applied to your workspace settings and may affect data formatting, reports, and user experience.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF756C60),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaxAndGstCard() {
    return _buildCardContainer(
      icon: Icons.receipt_long_outlined,
      title: 'TAX & GST COMPLIANCE',
      subtitle: 'Tax regime, GST registration status, and corporate GSTIN',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'GST Registered Business',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Enable if this workspace possesses an active GST registration.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF6E665B),
                    ),
                  ),
                ],
              ),
              Switch(
                value: _gstRegistered,
                activeColor: const Color(0xFFBA8A55),
                onChanged: (val) {
                  setState(() => _gstRegistered = val);
                },
              ),
            ],
          ),
          if (_gstRegistered) ...[
            const SizedBox(height: 16),
            _buildInputField(
              controller: _gstinController,
              label: 'Goods and Services Tax Identification Number (GSTIN)',
              isRequired: true,
              icon: Icons.badge_outlined,
            ),
          ],
          const SizedBox(height: 16),
          _buildSelectField(
            label: 'Tax System',
            value: _taxSystem,
            icon: Icons.account_balance_outlined,
            options: const [
              'GST — India',
              'VAT',
              'Sales Tax',
              'Country tax system',
            ],
            onSelected: (val) => setState(() => _taxSystem = val),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // REUSABLE CARD CONTAINER
  // ========================================================
  Widget _buildCardContainer({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5DDD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF7F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE8DFD3)),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: const Color(0xFFBA8A55)),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          child,
        ],
      ),
    );
  }

  // ========================================================
  // REUSABLE INPUT FIELD
  // ========================================================
  Widget _buildInputField({
    required String label,
    required bool isRequired,
    required TextEditingController controller,
    required IconData icon,
    bool readOnly = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF474035),
              ),
            ),
            if (isRequired)
              Text(
                ' *',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFC0392B),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFDFD6C9)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: const Color(0xFF7A7268)),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: controller,
                  readOnly: readOnly,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF181513),
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ========================================================
  // REUSABLE SELECT DROPDOWN FIELD
  // ========================================================
  Widget _buildSelectField({
    required String label,
    required String value,
    required IconData icon,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) {
    final effectiveOptions = options.contains(value) || value.isEmpty
        ? options
        : [value, ...options];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF474035),
          ),
        ),
        const SizedBox(height: 6),
        PopupMenuButton<String>(
          onSelected: onSelected,
          color: const Color(0xFFFAF7F2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFDFD4C5)),
          ),
          itemBuilder: (ctx) => effectiveOptions.map((opt) {
            final isSelected = opt == value;
            return PopupMenuItem<String>(
              value: opt,
              height: 38,
              child: Row(
                children: [
                  Text(
                    opt,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: isSelected
                          ? const Color(0xFF1E1C1A)
                          : const Color(0xFF4A4237),
                    ),
                  ),
                  if (isSelected) ...[
                    const Spacer(),
                    const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Color(0xFFBA8A55),
                    ),
                  ],
                ],
              ),
            );
          }).toList(),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDFD6C9)),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: const Color(0xFF7A7268)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF6B6358),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
