// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../onboarding_page.dart';

extension _OnboardingPersistence on _OnboardingPageState {
  void _hydrateFields(OnboardingProgress progress) {
    // Hydrate fields from persisted progress or signup metadata if available
    final metaBizName = AuthService
        .instance
        .currentUser
        ?.userMetadata?['business_name']
        ?.toString();
    final nameToPrefill =
        (progress.businessName != null && progress.businessName!.isNotEmpty)
        ? progress.businessName!
        : (metaBizName != null && metaBizName.trim().isNotEmpty
              ? metaBizName.trim()
              : null);
    if (nameToPrefill != null && _businessNameController.text.isEmpty) {
      _businessNameController.text = nameToPrefill;
    }
    _selectedIndustry = progress.businessType;
    _selectedCountryCode = _normalizeCountryCode(
      widget.initialSelectedCountry ?? progress.countryCode,
    );
    _selectedCurrencyCode = _normalizeCurrencyCode(
      widget.initialSelectedCurrency ?? progress.currencyCode,
    );
    if (progress.locationRange != null) {
      _selectedLocationRange = _parseLocationRange(progress.locationRange);
    }
    if (progress.configuredLocations.isNotEmpty &&
        _configuredLocations.isEmpty) {
      for (final loc in progress.configuredLocations) {
        _configuredLocations.add(
          loc.map((k, v) => MapEntry(k, v?.toString() ?? '')),
        );
      }
    }
    if (progress.hasIncompatibleLocations(_selectedCountryCode)) {
      _locationReviewRequired = true;
      _locationReviewMessage =
          'Country changed. Please review your location details.';
    }
    if (progress.selectedSalesChannels.isNotEmpty &&
        _selectedSalesChannels.isEmpty) {
      _selectedSalesChannels.addAll(progress.selectedSalesChannels);
    }
    if (progress.paymentTerms != null) {
      _paymentTerms = progress.paymentTerms;
    }
    if (progress.inventoryStartMethod != null) {
      if (progress.inventoryStartMethod == 'manual') {
        _inventoryStartMethod = InventoryStartMethod.manual;
      } else if (progress.inventoryStartMethod == 'file_import') {
        _inventoryStartMethod = InventoryStartMethod.fileImport;
      } else if (progress.inventoryStartMethod == 'shopify') {
        _inventoryStartMethod = InventoryStartMethod.shopify;
      }
    }
    if (progress.savedTeamInvites.isNotEmpty && _savedTeamInvites.isEmpty) {
      for (final inv in progress.savedTeamInvites) {
        _savedTeamInvites.add(
          inv.map((k, v) => MapEntry(k, v?.toString() ?? '')),
        );
      }
    }

    if (_selectedCountryCode != null && _selectedCurrencyCode == null) {
      _selectedCurrencyCode =
          CountryCurrencyReference.primaryCurrencyForCountry(
            _selectedCountryCode,
          );
      _currencySelectionMode = CurrencySelectionMode.automatic;
    }
    if (_selectedCountryCode != null &&
        _selectedCurrencyCode != null &&
        _currencySelectionMode == CurrencySelectionMode.none) {
      _currencySelectionMode = CurrencySelectionMode.userSelected;
    }
  }

  Future<void> _verifyServerOnboardingStatus() async {
    final sb =
        CurrentBusinessService.instance.client ??
        (() {
          try {
            return Supabase.instance.client;
          } catch (_) {
            return null;
          }
        })();

    if (sb == null || sb.auth.currentUser == null) {
      return;
    }

    try {
      final bizId = await CurrentBusinessService.instance
          .resolveCurrentBusinessId();
      if (bizId != null && bizId.isNotEmpty) {
        final progress = await _repository.loadProgressForBusiness(bizId);
        if (progress.isOnboardingCompleted) {
          _redirectToOverview(
            source: 'OnboardingPage._verifyServerOnboardingStatus.completed',
          );
          return;
        }

        if (mounted) {
          _updateState(() {
            _isCheckingCompletion = false;
            _hydrateFields(progress);
            if (widget.initialStep == null ||
                (widget.enforceStepPrerequisites &&
                    !progress.isStepAccessible(widget.initialStep!))) {
              _currentStep = (progress.firstIncompleteStep - 1).clamp(0, 6);
            }
          });
          return;
        }
      }
    } catch (e) {
      AppLogger.warn('OnboardingPage', 'Error checking server onboarding status: $e');
    }

    if (mounted) {
      _updateState(() {
        _isCheckingCompletion = false;
      });
    }
  }

  void _onLocationNameChanged(String val) {
    _updateState(() {
      _locationNameError = null;
      _nameSearchNotice = null;
    });
    _nameDebounceTimer?.cancel();
    final query = val.trim();
    if (query.length < 2) {
      _locationPlacesSessionToken = null;
      if (_namePredictions.isNotEmpty || _nameSearchNotice != null) {
        _updateState(() {
          _namePredictions = [];
          _nameSearchNotice = null;
        });
      }
      return;
    }

    _locationPlacesSessionToken ??= PlacesSessionToken.generate();

    _nameDebounceTimer = Timer(const Duration(milliseconds: 300), () async {
      _updateState(() => _isSearchingName = true);
      final result = await GooglePlacesService.instance.searchPlacesWithResult(
        query: query,
        countryCode: _selectedCountryCode,
        sessionToken: _locationPlacesSessionToken,
      );
      if (mounted) {
        _updateState(() {
          _namePredictions = result.predictions;
          _isSearchingName = false;
          if (result.isZeroResults) {
            _nameSearchNotice =
                'No matching locations found. Try another search or enter the address manually.';
          } else if (result.isUnavailable) {
            _nameSearchNotice =
                'Location search is temporarily unavailable. You can enter the address manually.';
          } else {
            _nameSearchNotice = null;
          }
        });
      }
    });
  }

  Future<void> _selectNamePrediction(PlacePrediction prediction) async {
    final title = prediction.mainText.isNotEmpty
        ? prediction.mainText
        : prediction.description;
    _updateState(() {
      _locationNameController.text = title;
      _namePredictions = [];
      _nameSearchNotice = null;
    });
    if (prediction.placeId.isNotEmpty) {
      final details = await GooglePlacesService.instance.getPlaceDetails(
        prediction.placeId,
        sessionToken: _locationPlacesSessionToken,
      );
      _locationPlacesSessionToken = null; // Session ends on selection
      if (details != null && mounted) {
        _updateState(() {
          if (details.streetAddress.isNotEmpty) {
            _streetController.text = details.streetAddress;
          } else if (details.formattedAddress.isNotEmpty) {
            _streetController.text = details.formattedAddress;
          }
          if (details.city.isNotEmpty) {
            _cityController.text = details.city;
          }
          if (details.postalCode.isNotEmpty) {
            _postalController.text = details.postalCode;
          }
          _googlePlaceId = details.placeId;
          _selectedLatitude = details.latitude;
          _selectedLongitude = details.longitude;
          _formattedAddress = details.formattedAddress;
          _stateRegion = details.state;
          _isGoogleVerified = true;

          _locationNameError = null;
          _streetError = null;
          _cityError = null;
          _postalError = null;
        });
      }
    }
  }

  void _onStreetAddressChanged(String val) {
    _updateState(() {
      _streetError = null;
      _streetSearchNotice = null;
    });
    _streetDebounceTimer?.cancel();
    final query = val.trim();
    if (query.length < 2) {
      _locationPlacesSessionToken = null;
      if (_streetPredictions.isNotEmpty || _streetSearchNotice != null) {
        _updateState(() {
          _streetPredictions = [];
          _streetSearchNotice = null;
        });
      }
      return;
    }

    _locationPlacesSessionToken ??= PlacesSessionToken.generate();

    _streetDebounceTimer = Timer(const Duration(milliseconds: 300), () async {
      _updateState(() => _isSearchingStreet = true);
      final result = await GooglePlacesService.instance.searchPlacesWithResult(
        query: query,
        countryCode: _selectedCountryCode,
        sessionToken: _locationPlacesSessionToken,
        types: 'address',
      );
      if (mounted) {
        _updateState(() {
          _streetPredictions = result.predictions;
          _isSearchingStreet = false;
          if (result.isZeroResults) {
            _streetSearchNotice =
                'No matching locations found. Try another search or enter the address manually.';
          } else if (result.isUnavailable) {
            _streetSearchNotice =
                'Location search is temporarily unavailable. You can enter the address manually.';
          } else {
            _streetSearchNotice = null;
          }
        });
      }
    });
  }

  Future<void> _selectStreetPrediction(PlacePrediction prediction) async {
    final addressText = prediction.mainText.isNotEmpty
        ? prediction.mainText
        : prediction.description;
    _updateState(() {
      _streetController.text = addressText;
      _streetPredictions = [];
      _streetSearchNotice = null;
    });
    if (prediction.placeId.isNotEmpty) {
      final details = await GooglePlacesService.instance.getPlaceDetails(
        prediction.placeId,
        sessionToken: _locationPlacesSessionToken,
      );
      _locationPlacesSessionToken = null; // Session ends on selection
      if (details != null && mounted) {
        _updateState(() {
          if (details.streetAddress.isNotEmpty) {
            _streetController.text = details.streetAddress;
          }
          if (details.city.isNotEmpty) {
            _cityController.text = details.city;
          }
          if (details.postalCode.isNotEmpty) {
            _postalController.text = details.postalCode;
          }
          _googlePlaceId = details.placeId;
          _selectedLatitude = details.latitude;
          _selectedLongitude = details.longitude;
          _formattedAddress = details.formattedAddress;
          _stateRegion = details.state;
          _isGoogleVerified = true;

          _streetError = null;
          _cityError = null;
          _postalError = null;
        });
      }
    }
  }

  void _addOrUpdateLocation() {
    if (!_validateLocationStep()) {
      return;
    }

    final name = _locationNameController.text.trim();
    final type = _selectedLocationType?.trim();
    final street = _streetController.text.trim();
    final city = _cityController.text.trim();
    final postal = _postalController.text.trim();

    final newLoc = {
      'name': name,
      'type': type ?? '',
      'street': street,
      'city': city,
      'postal': postal,
      'countryCode': _selectedCountryCode ?? '',
      'useCorporateRules': _useCorporateRules ? 'true' : 'false',
      'currencyCode': _useCorporateRules ? (_selectedCurrencyCode ?? '') : '',
      'taxSystem': _useCorporateRules
          ? CountryCurrencyReference.taxSystemLabelForCountry(
              _selectedCountryCode,
            )
          : '',
      'google_place_id': _googlePlaceId ?? '',
      'latitude': _selectedLatitude?.toString() ?? '',
      'longitude': _selectedLongitude?.toString() ?? '',
      'formatted_address': _formattedAddress ?? '',
      'is_verified': _isGoogleVerified ? 'true' : 'false',
    };

    _updateState(() {
      if (_editingLocationIndex != null &&
          _editingLocationIndex! < _configuredLocations.length) {
        _configuredLocations[_editingLocationIndex!] = newLoc;
        _editingLocationIndex = null;
      } else {
        _configuredLocations.add(newLoc);
      }
      _locationNameController.clear();
      _streetController.clear();
      _cityController.clear();
      _postalController.clear();
      _selectedLocationType = null;
      _useCorporateRules = false;
      _locationPlacesSessionToken = null;
      _googlePlaceId = null;
      _selectedLatitude = null;
      _selectedLongitude = null;
      _formattedAddress = null;
      _stateRegion = null;
      _isGoogleVerified = false;
      _namePredictions = [];
      _streetPredictions = [];
      _nameSearchNotice = null;
      _streetSearchNotice = null;
      _locationNameError = null;
      _locationTypeError = null;
      _streetError = null;
      _cityError = null;
      _postalError = null;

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

  Future<void> _saveAndContinueStep1() async {
    final hasActiveFormEntry =
        _locationNameController.text.trim().isNotEmpty ||
        _streetController.text.trim().isNotEmpty ||
        _cityController.text.trim().isNotEmpty ||
        _postalController.text.trim().isNotEmpty ||
        _selectedLocationType != null;

    if (_configuredLocations.isEmpty || hasActiveFormEntry) {
      if (!_validateLocationStep()) {
        return;
      }

      final loc = {
        'name': _locationNameController.text.trim(),
        'type': _selectedLocationType ?? '',
        'street': _streetController.text.trim(),
        'city': _cityController.text.trim(),
        'postal': _postalController.text.trim(),
        'countryCode': _selectedCountryCode ?? '',
        'useCorporateRules': _useCorporateRules ? 'true' : 'false',
        'currencyCode': _useCorporateRules ? (_selectedCurrencyCode ?? '') : '',
        'taxSystem': _useCorporateRules
            ? CountryCurrencyReference.taxSystemLabelForCountry(
                _selectedCountryCode,
              )
            : '',
        'google_place_id': _googlePlaceId ?? '',
        'latitude': _selectedLatitude?.toString() ?? '',
        'longitude': _selectedLongitude?.toString() ?? '',
        'formatted_address': _formattedAddress ?? '',
        'is_verified': _isGoogleVerified ? 'true' : 'false',
      };

      if (_editingLocationIndex != null &&
          _editingLocationIndex! < _configuredLocations.length) {
        _configuredLocations[_editingLocationIndex!] = loc;
      } else {
        _configuredLocations.add(loc);
      }
      _editingLocationIndex = null;
    }

    // Validate that all configured locations match the current country
    for (int i = 0; i < _configuredLocations.length; i++) {
      final loc = _configuredLocations[i];
      final postal = loc['postal'] ?? '';
      final err = CountryCurrencyReference.validatePostalCode(
        _selectedCountryCode,
        postal,
      );
      if (err != null) {
        _updateState(() {
          _locationReviewRequired = true;
          _locationReviewMessage =
              'Location "${loc['name']}" has an invalid postal code for ${CountryCurrencyReference.countryNameFor(_selectedCountryCode)} ($postal). Please edit and update it.';
        });
        return;
      }
    }

    _locationReviewRequired = false;
    _locationReviewMessage = null;

    _updateState(() {
      _isSavingLocationStep = true;
      _locationSaveError = null;
    });

    try {
      final locRepo = widget.locationRepository ?? LocationRepository();
      final bizId = await CurrentBusinessService.instance
          .resolveCurrentBusinessId();

      StockLocation? firstPersisted;
      for (final loc in _configuredLocations) {
        try {
          final created = await locRepo.createLocation(
            name: loc['name'] ?? 'Primary Location',
            locationType: loc['type'] ?? 'retail_store',
            streetAddress: loc['street'],
            city: loc['city'],
            postalCode: loc['postal'],
            countryCode: loc['countryCode'] ?? _selectedCountryCode,
            businessId: bizId,
            googlePlaceId: loc['google_place_id']?.trim().isNotEmpty == true
                ? loc['google_place_id']
                : null,
            latitude: loc['latitude']?.trim().isNotEmpty == true
                ? double.tryParse(loc['latitude']!)
                : null,
            longitude: loc['longitude']?.trim().isNotEmpty == true
                ? double.tryParse(loc['longitude']!)
                : null,
            formattedAddress:
                loc['formatted_address']?.trim().isNotEmpty == true
                ? loc['formatted_address']
                : null,
          );
          firstPersisted ??= created;
        } on StateError catch (_) {
          final all = await locRepo.getLocations(
            businessId: bizId,
            onlyActive: false,
          );
          final existing = all.firstWhere(
            (l) =>
                l.name.trim().toLowerCase() ==
                (loc['name'] ?? '').trim().toLowerCase(),
            orElse: () => all.first,
          );
          firstPersisted ??= existing;
        }
      }

      if (firstPersisted != null) {
        CurrentBusinessService.instance.setCurrentLocationId(firstPersisted.id);
      }

      await _repository.markStepComplete(
        2,
        data: {'configuredLocations': _configuredLocations},
      );

      if (mounted) {
        _updateState(() {
          _isSavingLocationStep = false;
          _currentStep = 3;
        });
      }
    } catch (e) {
      AppLogger.warn('OnboardingPage', 'Error saving location: $e');
      if (mounted) {
        _updateState(() {
          _isSavingLocationStep = false;
          _locationSaveError =
              'Could not save location. Please check details and try again.';
        });
      }
    }
  }

  Future<void> _saveCommerceAndContinue() async {
    if (_isSavingCommerce) return;
    if (!_validateCommerceStep()) return;

    _updateState(() {
      _isSavingCommerce = true;
      _commerceSaveError = null;
    });

    try {
      // 1. await the database upsert & 2. await onboarding step update
      await _repository.markStepComplete(
        3,
        data: {
          'selectedSalesChannels': _selectedSalesChannels,
          'paymentTerms': _paymentTerms,
          'taxSystem': _resolvedTaxSystemLabel,
        },
      );

      // 3. Invalidate/refresh the onboarding progress provider with authoritative persisted milestones
      final bizId =
          CurrentBusinessService.instance.currentBusinessId ??
          _repository.currentProgress.businessId;
      if (bizId != null && bizId.isNotEmpty) {
        await _repository.loadProgressForBusiness(bizId);
      }

      // 4. Rebuild the stepper/progress with refreshed persisted state
      // 5. Navigate to Inventory only after refreshed state is available
      if (mounted) {
        _updateState(() {
          _isSavingCommerce = false;
          _hydrateFields(_repository.currentProgress);
          _currentStep = 4;
        });
      }
    } catch (e) {
      AppLogger.warn('OnboardingPage', 'Error saving commerce profile: $e');
      if (mounted) {
        _updateState(() {
          _isSavingCommerce = false;
          _commerceSaveError =
              'Could not save commerce profile. Please check details and try again.';
        });
      }
    }
  }

  Future<void> _handleInventoryContinue() async {
    if (_isInitializingCatalog || _isSkippingToDashboard) {
      return;
    }
    if (!_validateInventoryStep()) {
      return;
    }

    final method = _inventoryStartMethod!;
    if (method == InventoryStartMethod.shopify) {
      _updateState(() {
        _inventorySelectionError =
            'SHOPIFY INTEGRATION NOT IMPLEMENTED. Shopify connection requires OAuth/backend infrastructure. Please choose Create Manually or Upload CSV / Excel.';
      });
      return;
    }

    _updateState(() {
      _isInitializingCatalog = true;
      _inventorySelectionError = null;
    });

    try {
      if (!mounted) {
        return;
      }
      bool setupCompleted = false;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            backgroundColor: const Color(0xFFF7F3EC),
            body: InventoryPage(
              initialMode: method == InventoryStartMethod.manual
                  ? InventoryPageMode.createProduct
                  : InventoryPageMode.uploadFile,
              brandRepository: widget.brandRepository,
              brandProvider: widget.brandProvider,
              categoryRepository: widget.categoryRepository,
              mediaRepository: widget.mediaRepository,
              productRepository: widget.productRepository,
              supplierRepository: widget.supplierRepository,
              locationRepository: widget.locationRepository,
              onCatalogSetupCompleted: () async {
                if (setupCompleted) return;
                setupCompleted = true;
                await _repository.markStepComplete(
                  4,
                  data: {
                    'inventoryStartMethod': _inventoryMethodToString(method),
                    'inventorySetupStatus': 'completed',
                  },
                );
                if (mounted) {
                  _updateState(() {});
                }
              },
              onBackFromUpload: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                }
              },
            ),
          ),
        ),
      );

      if (setupCompleted) {
        if (!_repository.currentProgress.isInventoryCompleted) {
          await _repository.markStepComplete(
            4,
            data: {
              'inventoryStartMethod': _inventoryMethodToString(method),
              'inventorySetupStatus': 'completed',
            },
          );
        }
        if (mounted) {
          _updateState(() {});
        }
      }
    } catch (error, stackTrace) {
      AppLogger.warn('OnboardingPersistence', 'Initialize Catalog Setup failed: $error\n$stackTrace');
      if (!mounted) {
        return;
      }
      _updateState(() {
        _inventorySelectionError =
            'Unable to open catalog setup. Check your connection and try again.';
      });
    } finally {
      if (mounted) {
        _updateState(() => _isInitializingCatalog = false);
      }
    }
  }

  Future<void> _skipAndGoToDashboard() async {
    if (_isSkippingToDashboard || _isInitializingCatalog) {
      return;
    }

    // MANDATORY REQUIREMENT: Business and Location cannot be bypassed by Skip
    if (!_repository.currentProgress.isLocationCompleted) {
      if (mounted) {
        _updateState(() {
          _isSkippingToDashboard = false;
          _currentStep = 2; // Route to mandatory Location step
          _inventorySelectionError =
              'At least one location must be configured before accessing the dashboard.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please configure at least one location before proceeding to the dashboard.',
            ),
            backgroundColor: Color(0xFFC5A059),
          ),
        );
      }
      return;
    }

    _updateState(() {
      _isSkippingToDashboard = true;
      _inventorySelectionError = null;
    });

    try {
      final bizId =
          _repository.currentProgress.businessId ??
          CurrentBusinessService.instance.currentBusinessId;
      final methodStr = _inventoryStartMethod != null
          ? _inventoryMethodToString(_inventoryStartMethod!)
          : null;

      // 1. Persist completion
      final completeProgress = await _repository.skipToDashboard(
        businessId: bizId,
        inventoryStartMethod: methodStr,
      );

      // 2. Verify success
      if (!completeProgress.isOnboardingCompleted) {
        throw Exception('Failed to record onboarding completion.');
      }

      // 3. Update/invalidate onboarding provider & business preferences
      if (bizId != null && bizId.isNotEmpty) {
        await AppPreferencesService.instance.setCurrentBusinessId(bizId);
        CurrentBusinessService.instance.setCurrentBusinessId(bizId);
        try {
          await AuthorizationService.instance.refreshAuthorization(
            businessId: bizId,
          );
        } catch (e) {
          AppLogger.warn('OnboardingPage', 'Notice refreshing authorization: $e');
        }
      }

      // 4. Clear local onboarding state
      // (Atomic inside skipToDashboard)

      if (!mounted) return;

      // 5. Route-replace directly to Overview/Dashboard
      await NavigationGuard.safePushNamedAndRemoveUntil(
        context,
        AppRoutes.overview,
        (route) => false,
        source: 'OnboardingPage._skipAndGoToDashboard',
      );
    } catch (e, st) {
      AppLogger.warn('OnboardingPage', 'Skip & Go to Dashboard failed: $e\n$st');
      if (mounted) {
        final isLocationMissing =
            e is StateError && e.message.contains('location');
        _updateState(() {
          _inventorySelectionError = isLocationMissing
              ? 'At least one location must be configured before accessing the dashboard.'
              : 'Unable to complete onboarding. Please check your connection and try again.';
          _isSkippingToDashboard = false;
          if (isLocationMissing) {
            _currentStep = 2;
          }
        });
      }
    } finally {
      if (mounted && _isSkippingToDashboard) {
        _updateState(() {
          _isSkippingToDashboard = false;
        });
      }
    }
  }

  Future<void> _continueFromBusinessStep() async {
    if (_isSavingBusinessStep) return;

    if (!_validateStep1Business()) {
      return;
    }

    _updateState(() {
      _isSavingBusinessStep = true;
      _step1ErrorMessage = null;
    });

    try {
      final priorCountry = _repository.currentProgress.countryCode;
      final priorCurrency = _repository.currentProgress.currencyCode;

      final dbLocationRange = _selectedLocationRange != null
          ? _locationRangeDbValue(_selectedLocationRange!)
          : '1';

      await _repository.markStepComplete(
        1,
        data: {
          'businessName': _businessNameController.text.trim(),
          'businessType': _selectedIndustry,
          'countryCode': _selectedCountryCode,
          'currencyCode': _selectedCurrencyCode,
          'locationRange': dbLocationRange,
        },
      );

      final countryChanged =
          priorCountry != null && priorCountry != _selectedCountryCode;
      final currencyChanged =
          priorCurrency != null && priorCurrency != _selectedCurrencyCode;

      if (countryChanged) {
        await _repository.invalidateFrom(2);
        _locationReviewRequired = true;
        _locationReviewMessage =
            'Country changed. Please review your location details.';
      } else if (currencyChanged) {
        await _repository.invalidateFrom(3);
      }

      if (!mounted) return;
      _updateState(() {
        _isSavingBusinessStep = false;
        _currentStep = 2;
      });
    } catch (e) {
      if (!mounted) return;

      final sb =
          CurrentBusinessService.instance.client ??
          (() {
            try {
              return Supabase.instance.client;
            } catch (_) {
              return null;
            }
          })();

      final authUserPresent = sb?.auth.currentUser != null;
      final currentBizId =
          CurrentBusinessService.instance.currentBusinessId ??
          CurrentBusinessService.instance.currentBusiness?.id;
      final onboardingBizId = _repository.currentProgress.businessId;
      final targetBizId = currentBizId ?? onboardingBizId;

      String errorCode = 'UNKNOWN';
      String errorMsg = e.toString();
      String? errorDetails;
      String? errorHint;

      if (e is PostgrestException) {
        errorCode = e.code ?? 'POSTGREST_ERROR';
        errorMsg = e.message;
        errorDetails = e.details?.toString();
        errorHint = e.hint?.toString();
      } else if (e is AuthException) {
        errorCode = e.statusCode ?? 'AUTH_ERROR';
        errorMsg = e.message;
      }

      AppLogger.warn('OnboardingPersistence', '==========================================================\n'
        'Business update failed\n'
        'operation: update_business\n'
        'business_id: ${targetBizId ?? "unknown"}\n'
        'postgres_code: $errorCode\n'
        'message: $errorMsg\n'
        'details: ${errorDetails ?? "none"}\n'
        'hint: ${errorHint ?? "none"}\n'
        '==========================================================');

      String userFacingError =
          "We couldn't save your business setup.\nPlease try again.";

      if (errorMsg.contains('Anonymous Sign-Ins are disabled')) {
        userFacingError =
            'Anonymous Sign-Ins are disabled in your Supabase project. '
            'Please sign in with a registered account or check project authentication settings.';
      } else if (sb != null && !authUserPresent) {
        userFacingError =
            "We couldn't establish an authenticated session.\n"
            "Please sign in to your account, then try again.";
      } else if (errorMsg.contains('record not found or not owned') ||
          errorMsg.contains('Business ID mismatch')) {
        userFacingError =
            'Workspace authorization failed. Please reload the workspace or re-authenticate.';
      }

      _updateState(() {
        _isSavingBusinessStep = false;
        _step1ErrorMessage = userFacingError;
      });
    }
  }

  /// Checks if the user has entered unsaved edits on the current onboarding step.
  bool get _hasUnsavedEdits {
    final progress = _repository.currentProgress;
    switch (_currentStep) {
      case 1:
        final nameChanged =
            _businessNameController.text.trim().isNotEmpty &&
            _businessNameController.text.trim() !=
                (progress.businessName ?? '');
        final typeChanged =
            _selectedIndustry != null &&
            _selectedIndustry != progress.businessType;
        final countryChanged =
            _selectedCountryCode != null &&
            _selectedCountryCode != progress.countryCode;
        return nameChanged || typeChanged || countryChanged;
      case 2:
        return _locationNameController.text.trim().isNotEmpty ||
            _streetController.text.trim().isNotEmpty ||
            _cityController.text.trim().isNotEmpty;
      case 3:
        return _selectedSalesChannels.isNotEmpty &&
            _selectedSalesChannels != progress.selectedSalesChannels;
      case 4:
        return _inventoryStartMethod != null &&
            (_inventoryMethodToString(_inventoryStartMethod!) !=
                progress.inventoryStartMethod);
      default:
        return false;
    }
  }

  Widget _buildPredictionsDropdown({
    required List<PlacePrediction> predictions,
    required ValueChanged<PlacePrediction> onSelect,
    bool isSearching = false,
    String? notice,
  }) {
    if (!isSearching && notice == null && predictions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFDCCFBE)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      constraints: const BoxConstraints(maxHeight: 220),
      child: isSearching && predictions.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Color(0xFFBA8A55),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Searching...',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ],
              ),
            )
          : notice != null && predictions.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Color(0xFFBA8A55),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      notice,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF5E574E),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: predictions.length,
              separatorBuilder: (context, index) =>
                  const Divider(color: Color(0xFFF2ECE1), height: 1),
              itemBuilder: (context, index) {
                final pred = predictions[index];
                return InkWell(
                  onTap: () => onSelect(pred),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: Color(0xFFBA8A55),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pred.mainText.isNotEmpty
                                    ? pred.mainText
                                    : pred.description,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                              if (pred.secondaryText.isNotEmpty)
                                Text(
                                  pred.secondaryText,
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: const Color(0xFF7A7268),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
