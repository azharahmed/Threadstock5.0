// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/config/app_preferences_service.dart';
import '../../../../core/navigation/navigation_guard.dart';
import '../../../../core/reference/country_currency_reference.dart';
import '../../../../core/services/google_places_service.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import '../../../../app/router/app_router.dart';
import '../../../inventory/data/brand_repository.dart';
import '../../../inventory/data/category_repository.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../../inventory/data/product_media_repository.dart';
import '../../../inventory/data/product_repository.dart';
import '../../../inventory/data/supplier_repository.dart';
import '../../../inventory/presentation/pages/inventory_page.dart';
import '../../../inventory/presentation/providers/brand_provider.dart';
import '../../data/onboarding_repository.dart';
import '../../domain/models/onboarding_progress.dart';
import '../widgets/google_location_map_view.dart';
import '../widgets/team_onboarding_view.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'onboarding_parts/onboarding_widgets.dart';
part 'onboarding_parts/onboarding_persistence.dart';
part 'onboarding_parts/onboarding_steps_business.dart';
part 'onboarding_parts/onboarding_steps_catalog_review.dart';

enum LocationRange { one, twoToFive, sixToTwenty, twentyPlus }

enum CurrencySelectionMode { none, automatic, userSelected }

/// How the merchant chooses to start inventory during onboarding Step 4.
enum InventoryStartMethod { manual, fileImport, shopify }

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({
    super.key,
    this.initialStep,
    this.initialSelectedCountry,
    this.initialSelectedCurrency,
    this.repository,
    this.enforceStepPrerequisites = false,
    this.brandRepository,
    this.brandProvider,
    this.categoryRepository,
    this.mediaRepository,
    this.productRepository,
    this.supplierRepository,
    this.locationRepository,
  });

  final int? initialStep;
  final String? initialSelectedCountry;
  final String? initialSelectedCurrency;
  final OnboardingRepository? repository;
  final bool enforceStepPrerequisites;
  final BrandRepository? brandRepository;
  final BrandProvider? brandProvider;
  final CategoryRepository? categoryRepository;
  final ProductMediaRepository? mediaRepository;
  final ProductRepository? productRepository;
  final SupplierRepository? supplierRepository;
  final LocationRepository? locationRepository;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  void _updateState(VoidCallback fn) => setState(fn);
  // Current active step:
  // 0: Welcome (/onboarding/welcome)
  // 1: Business Profile (/onboarding/business) - STEP 1 OF 5
  // 2: Location Nodes (/onboarding/location) - STEP 2 OF 5
  // 3: Commerce Channels (/onboarding/commerce) - STEP 3 OF 5
  // 4: Inventory Ingestion (/onboarding/inventory) - STEP 4 OF 5
  // 5: Team Setup (/onboarding/team) - STEP 5 OF 5
  // 6: Ready / Complete (/onboarding/complete)
  late int _currentStep;
  late OnboardingRepository _repository;
  bool _isCheckingCompletion = false;
  bool _redirectScheduled = false;


  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_onCurrentBusinessChanged);
    _repository = widget.repository ?? OnboardingRepository.instance;
    final progress = _repository.currentProgress;

    // Completed onboarding guard: never reopen onboarding for a completed business
    if (progress.isOnboardingCompleted) {
      _currentStep = 6;
      _isCheckingCompletion = true;
      _redirectToOverview(source: 'OnboardingPage.initState.alreadyComplete');
      return;
    }

    if (widget.initialStep == null) {
      _currentStep = (progress.firstIncompleteStep - 1).clamp(0, 6);
    } else if (widget.enforceStepPrerequisites) {
      if (widget.initialStep! == 0) {
        _currentStep = 0;
      } else if (progress.isStepAccessible(widget.initialStep!)) {
        _currentStep = widget.initialStep!;
      } else {
        _currentStep = (progress.firstIncompleteStep - 1).clamp(0, 6);
      }
    } else {
      _currentStep = widget.initialStep!;
    }

    _hydrateFields(progress);

    final sb =
        CurrentBusinessService.instance.client ??
        (() {
          try {
            return Supabase.instance.client;
          } catch (_) {
            return null;
          }
        })();

    if (sb != null && sb.auth.currentUser != null) {
      _isCheckingCompletion = true;
      _verifyServerOnboardingStatus();
    }
  }


  // Step 1: Business Profile controllers & state
  final TextEditingController _businessNameController = TextEditingController();
  String? _selectedIndustry;
  String? _selectedCountryCode;
  String? _selectedCurrencyCode;
  CurrencySelectionMode _currencySelectionMode = CurrencySelectionMode.none;
  String? _currencySuggestion;
  LocationRange? _selectedLocationRange;

  String? _businessNameError;
  String? _industryError;
  String? _countryError;
  String? _currencyError;
  String? _locationRangeError;
  bool _isSavingBusinessStep = false;
  String? _step1ErrorMessage;


  // Step 2: Location controllers & state
  final TextEditingController _locationNameController = TextEditingController();
  String? _selectedLocationType;
  final TextEditingController _streetController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _postalController = TextEditingController();
  bool _useCorporateRules = false;

  String? _locationNameError;
  String? _locationTypeError;
  String? _streetError;
  String? _cityError;
  String? _postalError;
  bool _locationReviewRequired = false;
  String? _locationReviewMessage;
  bool _isSavingLocationStep = false;
  String? _locationSaveError;

  // Google Places Autocomplete & Details
  List<PlacePrediction> _namePredictions = [];
  bool _isSearchingName = false;
  String? _nameSearchNotice;
  Timer? _nameDebounceTimer;

  List<PlacePrediction> _streetPredictions = [];
  bool _isSearchingStreet = false;
  String? _streetSearchNotice;
  Timer? _streetDebounceTimer;

  String? _locationPlacesSessionToken;
  String? _googlePlaceId;
  double? _selectedLatitude;
  double? _selectedLongitude;
  String? _formattedAddress;
  String? _stateRegion;
  bool _isGoogleVerified = false;


  // Multiple configured locations list
  final List<Map<String, String>> _configuredLocations = [];
  int? _editingLocationIndex;


  // Step 3: Commerce sales channels
  final Set<int> _selectedSalesChannels = {};
  String? _paymentTerms;
  String? _salesChannelsError;
  String? _paymentTermsError;


  bool _isSavingCommerce = false;
  String? _commerceSaveError;


  // Step 4: Inventory ingestion option — null until the user explicitly chooses.
  InventoryStartMethod? _inventoryStartMethod;
  String? _inventorySelectionError;
  bool _isInitializingCatalog = false;
  bool _isSkippingToDashboard = false;


  // Step 5: Team members (starts with 0 demo members)
  final List<Map<String, String>> _savedTeamInvites = [];

  static const List<String> _stepLabels = [
    'Login',
    'Business',
    'Location',
    'Commerce',
    'Inventory',
    'Team',
  ];

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onCurrentBusinessChanged);
    _nameDebounceTimer?.cancel();
    _streetDebounceTimer?.cancel();
    _businessNameController.dispose();
    _locationNameController.dispose();
    _streetController.dispose();
    _cityController.dispose();
    _postalController.dispose();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    if (_isCheckingCompletion ||
        _repository.currentProgress.isOnboardingCompleted) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return Scaffold(
      body: Stack(
        children: [
          // Background Image
          Positioned.fill(
            child: Image.asset('Assets/OnBoardBG/BG.png', fit: BoxFit.cover),
          ),

          // Main Scaffold Layout
          SafeArea(
            child: Column(
              children: [
                // Top Header: ThreadStock logo only on the left, support link on the right
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 16 : 36,
                    vertical: isMobile ? 8 : 18,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: isMobile ? 50 : 145,
                            maxWidth: isMobile ? 120 : 340,
                          ),
                          child: Image.asset(
                            'Assets/logo.png',
                            height: isMobile ? 50 : 145,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),

                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ThreadStockTooltip(
                                title: 'ThreadStock Support',
                                description:
                                    'Access setup documentation, live onboarding assistance, and support guides.',
                                icon: Icons.help_outline_rounded,
                                accent: TooltipAccent.sales,
                                child: InkWell(
                                  onTap: () {
                                    showDialog<void>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('ThreadStock Support'),
                                        content: const Text(
                                          'Complete your business details, primary store location, and tax profile to activate your workspace. '
                                          'Your progress is saved automatically after each step.',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.of(ctx).pop(),
                                            child: const Text('Got it'),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(20),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isMobile ? 4 : 6,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.help_outline_rounded,
                                          size: 15,
                                          color: Color(0xFF1E1C1A),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          isMobile
                                              ? 'Support'
                                              : 'ThreadStock Support',
                                          style: GoogleFonts.inter(
                                            fontSize: isMobile ? 11.5 : 13,
                                            fontWeight: FontWeight.w500,
                                            color: const Color(0xFF1E1C1A),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: Text(
                                  '|',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: const Color(0xFFD6CABD),
                                  ),
                                ),
                              ),
                              InkWell(
                                key: const ValueKey(
                                  'onboarding_sign_out_button',
                                ),
                                onTap: _handleSignOut,
                                borderRadius: BorderRadius.circular(20),
                                hoverColor: Colors.transparent,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.logout_rounded,
                                        size: 14,
                                        color: Color(0xFF7A7268),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Sign out',
                                        style: GoogleFonts.inter(
                                          fontSize: isMobile ? 12 : 13,
                                          fontWeight: FontWeight.w500,
                                          color: const Color(0xFF7A7268),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          // Subtle Workspace / Business indicator across all onboarding pages
                          ThreadStockTooltip(
                            title: 'Active Organization',
                            description:
                                'All locations, tax configurations, and catalog data will be initialized under this business entity.',
                            icon: Icons.business_outlined,
                            accent: TooltipAccent.location,
                            child: Container(
                              key: const ValueKey('onboarding_workspace_badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFF6EFE6,
                                ).withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFDFD4C5),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.business_outlined,
                                    size: 12,
                                    color: Color(0xFFBA8A55),
                                  ),
                                  const SizedBox(width: 5),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: isMobile ? 130 : 240,
                                    ),
                                    child: Text(
                                      'Setting up: $_currentBusinessDisplayName',
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 1,
                                      style: GoogleFonts.inter(
                                        fontSize: isMobile ? 10.5 : 12,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF5E574E),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Center Content Area (Biased slightly upward for luxury spacing)
                Expanded(
                  child: Align(
                    alignment: const Alignment(0.0, -0.28),
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: isMobile ? 16 : 24,
                        vertical: isMobile ? 12 : 20,
                      ),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        layoutBuilder: (currentChild, previousChildren) {
                          return currentChild ?? const SizedBox.shrink();
                        },
                        transitionBuilder: (child, animation) {
                          final curved = CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          );
                          return FadeTransition(
                            opacity: curved,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.04),
                                end: Offset.zero,
                              ).animate(curved),
                              child: child,
                            ),
                          );
                        },
                        child: _buildCurrentView(),
                      ),
                    ),
                  ),
                ),

                // Bottom Steps Navigation Bar (Clearly separated vertical zone)
                Container(
                  padding: EdgeInsets.only(
                    top: isMobile ? 14 : 22,
                    bottom: isMobile ? 18 : 30,
                    left: isMobile ? 12 : 24,
                    right: isMobile ? 12 : 24,
                  ),
                  child: _buildBottomStepBar(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }


  // ==========================================
  // STEP 0: WELCOME / BUSINESS (Exact matching design)
  // ==========================================
  Widget _buildCompactProgressBar(
    int percentage,
    int completedCount, {
    bool isMobile = false,
  }) {
    final trackWidth = isMobile ? 90.0 : 130.0;
    final spacing = isMobile ? 8.0 : 14.0;
    final fontSize = isMobile ? 11.5 : 12.5;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '$percentage% completed',
            style: GoogleFonts.inter(
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF5E574E),
            ),
          ),
          SizedBox(width: spacing),
          // Progress track & bar (thin 2.5px height, rounded ends)
          Container(
            width: trackWidth,
            height: 2.5,
            decoration: BoxDecoration(
              color: const Color(0xFFE5DACD),
              borderRadius: BorderRadius.circular(2),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: (percentage / 100.0).clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFBA8A55),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          SizedBox(width: spacing),
          const Text(
            '|',
            style: TextStyle(
              color: Color(0xFFD6CABD),
              fontSize: 12,
              fontWeight: FontWeight.w300,
            ),
          ),
          SizedBox(width: spacing),
          Text(
            '$completedCount of 6 completed',
            style: GoogleFonts.inter(
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF5E574E),
            ),
          ),
        ],
      ),
    );
  }


}

