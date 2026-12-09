// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/network/unconfirmed_write.dart';
import '../../../../core/theme/threadstock_typography.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../inventory/data/location_repository.dart';
import 'settings_read_scope.dart';

class AddLocationView extends StatefulWidget {
  const AddLocationView({
    super.key,
    this.onCancel,
    this.onCreated,
    this.repository,
  });

  final VoidCallback? onCancel;
  final ValueChanged<String>? onCreated;
  final LocationRepository? repository;

  @override
  State<AddLocationView> createState() => _AddLocationViewState();
}

class _AddLocationViewState extends State<AddLocationView>
    with SettingsReadScope<AddLocationView> {
  static const _countries = {
    'Not set': null,
    'India (IN)': 'IN',
    'United States (US)': 'US',
    'United Kingdom (GB)': 'GB',
    'United Arab Emirates (AE)': 'AE',
    'Singapore (SG)': 'SG',
  };
  static const _timezones = {
    'Not set': null,
    'India (Kolkata)': 'Asia/Kolkata',
    'United Kingdom (London)': 'Europe/London',
    'US Eastern (New York)': 'America/New_York',
    'US Pacific (Los Angeles)': 'America/Los_Angeles',
    'United Arab Emirates (Dubai)': 'Asia/Dubai',
    'Singapore': 'Asia/Singapore',
  };

  late final _repository = widget.repository ?? LocationRepository();
  final _authorization = AuthorizationService.instance;
  bool _isCreating = false;
  String? _errorMessage;
  String? _unconfirmedName;

  final _nameController = TextEditingController();
  final _streetController = TextEditingController();
  final _cityController = TextEditingController();
  final _postalCodeController = TextEditingController();
  String _locationType = 'Retail Store';
  String _country = 'Not set';
  String _timezone = 'Not set';

  bool get _canManage =>
      settingsBusinessId != null && _authorization.can('settings.manage');

  @override
  void reloadSettingsScope() {
    _nameController.clear();
    _streetController.clear();
    _cityController.clear();
    _postalCodeController.clear();
    setState(() {
      _locationType = 'Retail Store';
      _country = 'Not set';
      _timezone = 'Not set';
      _isCreating = false;
      _errorMessage = null;
      _unconfirmedName = null;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _streetController.dispose();
    _cityController.dispose();
    _postalCodeController.dispose();
    super.dispose();
  }

  Future<void> _handleCreate() async {
    final businessId = settingsBusinessId;
    if (_isCreating || _unconfirmedName != null || businessId == null || !_canManage) return;
    final locationName = _nameController.text.trim();
    if (locationName.isEmpty) {
      setState(() => _errorMessage = 'Enter a location name.');
      return;
    }

    final revision = beginSettingsRead();
    setState(() {
      _isCreating = true;
      _errorMessage = null;
    });

    try {
      final location = await _repository.createConfirmedLocation(
        businessId: businessId,
        name: locationName,
        locationType: _locationType,
        isCurrentRequest: () => isCurrentSettingsRead(revision) && _canManage,
        streetAddress: _streetController.text,
        city: _cityController.text,
        postalCode: _postalCodeController.text,
        countryCode: _countries[_country],
        timezone: _timezones[_timezone],
      );
      if (!mounted || !isCurrentSettingsRead(revision) || !_canManage) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Location "${location.name}" created.')),
      );
      widget.onCreated?.call(location.name);
      if (widget.onCreated == null) _nameController.clear();
    } catch (e) {
      if (isCurrentSettingsRead(revision) && _canManage) {
        setState(() {
          _errorMessage = e is StateError
              ? e.message
              : LocationRepository.unconfirmedLocationWrite;
          if (e is UnconfirmedWrite || e is! StateError) {
            _unconfirmedName = locationName;
          }
        });
      }
    } finally {
      if (isCurrentSettingsRead(revision)) {
        setState(() => _isCreating = false);
      }
    }
  }

  Future<void> _checkSavedLocation() async {
    final businessId = settingsBusinessId;
    final name = _unconfirmedName;
    if (_isCreating || businessId == null || name == null || !_canManage) return;
    final revision = beginSettingsRead();
    setState(() => _isCreating = true);
    try {
      final locations = await _repository.getLocations(
        businessId: businessId,
        onlyActive: false,
        requireFresh: true,
      );
      if (!isCurrentSettingsRead(revision)) return;
      final exists = locations.any(
        (location) => location.businessId == businessId &&
            location.name.trim().toLowerCase() == name.toLowerCase(),
      );
      setState(() {
        if (!exists) _unconfirmedName = null;
        _errorMessage = exists
            ? 'A location named "$name" is saved. Open Locations to review it.'
            : 'No saved location named "$name" was found. You can try creating it again.';
      });
    } catch (_) {
      if (isCurrentSettingsRead(revision)) {
        setState(() => _errorMessage =
            'The saved location could not be checked. Try checking again.');
      }
    } finally {
      if (isCurrentSettingsRead(revision)) setState(() => _isCreating = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _authorization,
    builder: (context, _) => _buildForm(),
  );

  Widget _buildForm() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 20,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Header Row: Title + Subtitle + Action Buttons (Cancel / Create Location)
              _buildHeader(),
              const SizedBox(height: 24),

              // Card 1: GENERAL INFORMATION
              _buildGeneralInfoCard(),
              const SizedBox(height: 18),

              // Card 2: PHYSICAL ADDRESS & LOCALIZATION
              _buildAddressCard(),
              const SizedBox(height: 18),

              _buildCardWrapper(
                title: 'UNAVAILABLE LOCATION SETTINGS',
                child: const Text(
                  'Location code, state or region, operational switches, '
                  'tax rules, receipt templates and printers cannot be set here.',
                ),
              ),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // HEADER ROW
  // ========================================================
  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title & Description
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add Location',
                    style: ThreadStockTypography.pageTitle(context),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Introduce a new operational physical store, warehouse facility, or stockroom partition.',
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

            // Action Buttons: [Cancel] and [Create Location]
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Cancel Button
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _isCreating ? null : widget.onCancel,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFDFD6C9)),
                      ),
                      child: Text(
                        'Cancel',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // Create Location Button
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _isCreating || !_canManage || _unconfirmedName != null
                        ? null
                        : _handleCreate,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _isCreating || !_canManage || _unconfirmedName != null
                            ? const Color(0xFF9CA3AF)
                            : const Color(0xFF181513),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1E1C1A).withOpacity(0.12),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: _isCreating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Create Location',
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (!_canManage) ...[
          const SizedBox(height: 12),
          Text(
            settingsBusinessId == null
                ? 'Select a business before adding a location.'
                : 'You do not have permission to add locations.',
          ),
        ],
        if (_errorMessage != null && _canManage) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xFFDC2626),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_unconfirmedName != null)
            TextButton(
              onPressed: _isCreating ? null : _checkSavedLocation,
              child: const Text('Check saved location'),
            ),
        ],
      ],
    );
  }

  // ========================================================
  // CARD 1: GENERAL INFORMATION
  // ========================================================
  Widget _buildGeneralInfoCard() {
    return _buildCardWrapper(
      title: 'GENERAL INFORMATION',
      child: Row(
        children: [
          // Location Name
          Expanded(
            child: _buildInputField(
              label: 'Location Name',
              hint: 'e.g. Downtown Flagship',
              controller: _nameController,
            ),
          ),
          const SizedBox(width: 16),

          // Location Type
          Expanded(
            child: _buildDropdownField(
              label: 'Location Type',
              value: _locationType,
              options: const [
                'Retail Store',
                'Flagship Retail',
                'Storage Node / Warehouse',
                'Showroom',
                'Pop-up Boutique',
              ],
              onSelected: (val) => setState(() => _locationType = val),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // CARD 2: PHYSICAL ADDRESS & LOCALIZATION
  // ========================================================
  Widget _buildAddressCard() {
    return _buildCardWrapper(
      title: 'PHYSICAL ADDRESS & LOCALIZATION',
      child: Column(
        children: [
          // Row 1: Street Address and City
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Street Address',
                  hint: 'e.g. 12, Whitefield Main Road',
                  controller: _streetController,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildInputField(
                  label: 'City',
                  hint: 'Bengaluru',
                  controller: _cityController,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Row 2: Postal / ZIP Code, Country, Local Timezone
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Postal / ZIP Code',
                  hint: '560066',
                  controller: _postalCodeController,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildDropdownField(
                  label: 'Country',
                  value: _country,
                  options: _countries.keys.toList(),
                  onSelected: (val) => setState(() => _country = val),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildDropdownField(
                  label: 'Local Timezone',
                  value: _timezone,
                  options: _timezones.keys.toList(),
                  onSelected: (val) => setState(() => _timezone = val),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ========================================================
  // REUSABLE CARD WRAPPER
  // ========================================================
  Widget _buildCardWrapper({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEBE2D5)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _buildInputField({
    required String label,
    required String hint,
    required TextEditingController controller,
  }) {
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
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFDFD6C9)),
          ),
          child: Center(
            child: TextField(
              controller: controller,
              enabled: _canManage && !_isCreating && _unconfirmedName == null,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF181513),
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF9E958A),
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDropdownField({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) {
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
          enabled: _canManage && !_isCreating && _unconfirmedName == null,
          onSelected: onSelected,
          color: const Color(0xFFFAF7F2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFDFD4C5)),
          ),
          itemBuilder: (ctx) => options.map((opt) {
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
