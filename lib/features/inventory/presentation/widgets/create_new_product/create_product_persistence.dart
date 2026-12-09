// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

extension _CreateProductPersistence on _CreateNewProductViewState {
  Future<void> _loadMostUsedTags() async {
    final loadGeneration = ++_mostUsedTagsGeneration;
    final businessId = _effectiveBusinessId;
    try {
      final list = await _productRepository.getMostUsedTags(
        businessId: businessId,
        limit: 10,
      );
      if (!mounted ||
          loadGeneration != _mostUsedTagsGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      _updateState(() {
        _mostUsedTags = list;
      });
    } catch (e) {
      AppLogger.warn('CreateNewProductView', 'Error loading most used tags: $e');
    }
  }

  Set<String> get _duplicateSkusInProduct {
    final counts = <String, int>{};
    for (final v in _stagedVariants.where(
      (v) => v.isEnabled && v.sku.trim().isNotEmpty,
    )) {
      final s = v.sku.trim().toUpperCase();
      counts[s] = (counts[s] ?? 0) + 1;
    }
    return counts.entries.where((e) => e.value > 1).map((e) => e.key).toSet();
  }

  Future<void> _loadInitialProductData() async {
    final pid = widget.initialProductId;
    if (pid == null || pid.isEmpty) return;
    final loadGeneration = ++_productDataLoadGeneration;
    final formGeneration = _formContextGeneration;
    final businessId = _effectiveBusinessId;

    try {
      final details = await _productRepository.getProductDetails(
        pid,
        businessId: businessId,
      );
      if (!mounted ||
          loadGeneration != _productDataLoadGeneration ||
          formGeneration != _formContextGeneration ||
          widget.initialProductId != pid ||
          businessId != _effectiveBusinessId) {
        return;
      }
      if (details != null) {
        final prod = details['product'] as Product?;
        final variants = (details['variants'] as List<ProductVariant>?) ?? [];
        final mediaList = (details['media'] as List<ProductImageItem>?) ?? [];

        if (prod != null) {
          _nameController.text = prod.name;
          _descriptionController.text = prod.description ?? '';
          _selectedBrandId = prod.brandId;
          _selectedCategoryId = prod.categoryId;
          _selectedCollectionId = prod.collectionId;
          _selectedSupplierId = prod.supplierId;
          _selectedTaxCategory = prod.taxCategory;
          _tags.clear();
          _tags.addAll(ProductRepository.normalizeTags(prod.tags));
          _trackStockLevels = prod.trackStockLevels;
          if (prod.lowStockThreshold != null) {
            _reorderPointController.text = prod.lowStockThreshold.toString();
          }
        }

        if (variants.isNotEmpty) {
          final v = variants.first;
          _skuController.text = v.sku;
          _barcodeController.text = v.barcode ?? '';
          if (v.costPriceCents > 0) {
            _costPriceController.text = (v.costPriceCents / 100)
                .toStringAsFixed(2);
          }
          if (v.retailPriceCents > 0) {
            _retailPriceController.text = (v.retailPriceCents / 100)
                .toStringAsFixed(2);
          }

          if (variants.length > 1 ||
              (v.color != null && v.color!.isNotEmpty) ||
              (v.size != null && v.size!.isNotEmpty)) {
            _hasVariants = true;
            _stagedVariants.clear();
            _generatorColors.clear();
            _generatorSizes.clear();
            for (final item in variants) {
              if (item.color != null && item.color!.trim().isNotEmpty) {
                final col = item.color!.trim();
                if (!_generatorColors.contains(col)) {
                  _generatorColors.add(col);
                }
                if (!_availableColors.contains(col)) {
                  _availableColors.add(col);
                }
              }
              if (item.size != null && item.size!.trim().isNotEmpty) {
                final sz = item.size!.trim();
                if (!_generatorSizes.contains(sz)) {
                  _generatorSizes.add(sz);
                }
                if (!_availableSizes.contains(sz)) {
                  _availableSizes.add(sz);
                }
              }
              final staged = StagedVariantItem(
                id: item.id,
                sku: item.sku,
                color: item.color,
                size: item.size,
                material: item.material,
                costPriceCents: item.costPriceCents,
                retailPriceCents: item.retailPriceCents,
                openingStock: 0,
                status: item.status,
                isEnabled: item.status != 'archived',
              );
              _stagedVariants.add(staged);
            }
          }
        }

        if (mediaList.isNotEmpty) {
          _images.clear();
          _images.addAll(mediaList);
        } else {
          final fallback = ProductMediaRepository.instance.getMediaForProduct(
            pid,
            businessId: businessId,
          );
          if (fallback.isNotEmpty) {
            _images.clear();
            _images.addAll(fallback);
          }
        }

        _updateState(() {
          _lastSavedSnapshot = _takeFormSnapshot();
        });
      }
    } catch (e) {
      AppLogger.warn('CreateNewProductView', 'Error loading initial product: $e');
    }
  }

  bool get _hasUnsavedWork {
    if (_isFormBlank) {
      return false;
    }
    if (_lastSavedSnapshot != null) {
      final current = _takeFormSnapshot();
      for (final key in current.keys) {
        if (key == 'tags') {
          final curTags = current[key] as List<String>;
          final snapTags =
              (_lastSavedSnapshot![key] as List?)
                  ?.map((t) => t.toString())
                  .toList() ??
              [];
          if (curTags.length != snapTags.length) return true;
          for (int i = 0; i < curTags.length; i++) {
            if (curTags[i] != snapTags[i]) return true;
          }
          continue;
        }
        if (current[key] != _lastSavedSnapshot![key]) {
          return true;
        }
      }
      return false;
    }
    return true;
  }

  Future<void> _handleSaveDraft() async {
    if (_isSavingDraft || _isPublishing) return;

    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      _updateState(() => _nameError = 'Enter a product name.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a product name to save draft.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final costStr = _costPriceController.text.replaceAll(',', '').trim();
    final retailStr = _retailPriceController.text.replaceAll(',', '').trim();
    final costVal = costStr.isNotEmpty ? double.tryParse(costStr) : null;
    final retailVal = retailStr.isNotEmpty ? double.tryParse(retailStr) : null;

    if (costVal != null && costVal < 0) {
      _updateState(() => _pricingError = 'Unit cost cannot be negative.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unit cost cannot be negative.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (retailVal != null && retailVal < 0) {
      _updateState(() => _pricingError = 'Selling price cannot be negative.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selling price cannot be negative.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_isSavingDraft || _isPublishing) return;

    final operationGeneration = _formContextGeneration;
    final operationBusinessId = _effectiveBusinessId;
    final operationProductId = _savedProductId;
    final operationLocationId = _selectedLocationId;
    final operationStartTime = DateTime.now().toUtc();
    _updateState(() {
      _isSavingDraft = true;
      _nameError = null;
      _pricingError = null;
    });

    try {
      final costCents = costVal != null ? (costVal * 100).round() : 0;
      final retailCents = retailVal != null ? (retailVal * 100).round() : 0;
      final normalizedTags = ProductRepository.normalizeTags(_tags);

      String? draftSupplierId = _selectedSupplierId;
      if (draftSupplierId != null && !_CreateNewProductViewState._uuidRegex.hasMatch(draftSupplierId)) {
        draftSupplierId = null;
      }

      final activeColorIds = _generatorColors
          .map((c) => _getColorOptionId(c))
          .whereType<String>()
          .toSet();
      final imagesToPersist = _images.where((img) {
        if (img.colorOptionValueId == null) return true;
        return activeColorIds.contains(img.colorOptionValueId);
      }).toList();

      final saved = await _productRepository.saveDraft(
        productId: operationProductId,
        businessId: operationBusinessId,
        name: trimmedName,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        brandId: _selectedBrandId ?? _selectedBrand,
        categoryId: _selectedCategoryId ?? _selectedCategory,
        collectionId: _selectedCollectionId ?? _selectedCollection,
        supplierId: draftSupplierId,
        taxCategory: _selectedTaxCategory,
        tags: normalizedTags,
        costPriceCents: costCents,
        retailPriceCents: retailCents,
        sku: _skuController.text.trim().isEmpty
            ? null
            : _skuController.text.trim(),
        barcode: _barcodeController.text.trim().isEmpty
            ? null
            : _barcodeController.text.trim(),
        trackStockLevels: _trackStockLevels,
        locationId: operationLocationId,
        lowStockThreshold: int.tryParse(_reorderPointController.text.trim()),
        images: imagesToPersist,
        onImageUploadStarted: (image) => _onImageUploadStarted(
          image: image,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
        onImageUploadCompleted: (stagedImage, savedImage) =>
            _onImageUploadCompleted(
          stagedImage: stagedImage,
          savedImage: savedImage,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
      );
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }

      // Reconcile staged variants if any
      if (_hasVariants && _stagedVariants.isNotEmpty) {
        try {
          final existing = await _productRepository.getProductVariants(
            saved.id,
          );
          final remainingExisting = List<ProductVariant>.from(existing);

          for (final item in _stagedVariants) {
            final trimmedItemSku = item.sku.trim();
            ProductVariant? match;
            if (item.id.isNotEmpty) {
              match = remainingExisting.firstWhereOrNull(
                (v) => v.id == item.id,
              );
            }
            if (trimmedItemSku.isNotEmpty) {
              match ??= remainingExisting.firstWhereOrNull(
                (v) =>
                    v.sku.trim().toLowerCase() == trimmedItemSku.toLowerCase(),
              );
            }
            if (match == null && item.color != null && item.size != null) {
              match = remainingExisting.firstWhereOrNull(
                (v) =>
                    v.color?.toLowerCase() == item.color?.toLowerCase() &&
                    v.size?.toLowerCase() == item.size?.toLowerCase(),
              );
            }

            if (match != null) {
              remainingExisting.remove(match);
              item.id = match.id;
              await _productRepository.updateVariant(
                variantId: match.id,
                productId: saved.id,
                businessId: operationBusinessId,
                sku: trimmedItemSku.isNotEmpty ? trimmedItemSku : match.sku,
                color: item.color,
                size: item.size,
                material: item.material,
                costPriceCents: item.costPriceCents,
                retailPriceCents: item.retailPriceCents,
                status: item.status,
              );
            } else if (trimmedItemSku.isNotEmpty) {
              final created = await _productRepository.createVariant(
                productId: saved.id,
                businessId: operationBusinessId,
                sku: trimmedItemSku,
                color: item.color,
                size: item.size,
                material: item.material,
                costPriceCents: item.costPriceCents,
                retailPriceCents: item.retailPriceCents,
                status: item.status,
                locationId: operationLocationId,
                initialStock: _trackStockLevels ? item.openingStock : 0,
              );
              item.id = created.id;
            }
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('CreateNewProductView', 'Handled exception in operation', error, stackTrace);
        }
      }

      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;

      _updateState(() {
        _savedProductId = saved.id;
        _tags.clear();
        _tags.addAll(saved.tags.isNotEmpty ? saved.tags : normalizedTags);
        _lastSavedSnapshot = _takeFormSnapshot();
        _isSavingDraft = false;
      });

      unawaited(_loadMostUsedTags());

      if (widget.onDraftSaved != null) {
        widget.onDraftSaved!(saved);
      }
      if (widget.onSaveDraft != null) {
        widget.onSaveDraft!();
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Draft saved'),
          backgroundColor: Color(0xFF181513),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on OptimisticLockException catch (ole) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      _updateState(() => _isSavingDraft = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ole.message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Refresh',
            textColor: Colors.white,
            onPressed: _loadInitialProductData,
          ),
        ),
      );
    } on TimeoutException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: false,
        operationStartTime: operationStartTime,
      );
    } on SocketException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: false,
        operationStartTime: operationStartTime,
      );
    } on PostgrestException catch (pe) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      _updateState(() => _isSavingDraft = false);
      AppLogger.debug('CreateNewProductView.saveDraft', 'PostgrestException: code=${pe.code}, message=${pe.message}, details=${pe.details}');
      final isDuplicate =
          pe.code == '23505' ||
          pe.message.contains('products_business_id_name_key') ||
          (pe.details?.toString().contains('products_business_id_name_key') ??
              false);
      if (isDuplicate) {
        _updateState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  unawaited(_showPossibleMatchReviewDialog(match));
                }
              },
            ),
          ),
        );
        return;
      }
      final isUuidError = pe.code == '22P02' || pe.message.contains('uuid');
      final errorMsg = isUuidError
          ? 'Select a valid supplier.'
          : "We couldn't save this product. Please review the highlighted fields and try again.";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      _updateState(() => _isSavingDraft = false);
      if (e is ProductMediaUploadException) {
        _onImageUploadFailed(
          error: e,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        );
        return;
      }
      AppLogger.warn('CreateNewProductView.saveDraft', 'Error: $e');
      final str = e.toString();
      if (str.contains('SocketException') ||
          str.contains('TimeoutException') ||
          str.contains('ClientException')) {
        await _handleUncertainSave(
          operationGeneration: operationGeneration,
          operationBusinessId: operationBusinessId,
          operationProductId: operationProductId,
          trimmedName: trimmedName,
          isPublish: false,
          operationStartTime: operationStartTime,
        );
        return;
      }
      if (str.contains('23505') ||
          str.contains('products_business_id_name_key')) {
        _updateState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  unawaited(_showPossibleMatchReviewDialog(match));
                }
              },
            ),
          ),
        );
        return;
      }
      final raw = e
          .toString()
          .replaceAll('Exception: ', '')
          .replaceAll('ArgumentError: ', '');
      final isTechnical =
          raw.contains('PostgrestException') ||
          raw.contains('22P02');
      final errorMsg = isTechnical
          ? "We couldn't save this product. Please review the highlighted fields and try again."
          : raw;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleUncertainSave({
    required int operationGeneration,
    required String? operationBusinessId,
    required String? operationProductId,
    required String trimmedName,
    required bool isPublish,
    DateTime? operationStartTime,
  }) async {
    if (!_isCurrentFormOperation(
      generation: operationGeneration,
      businessId: operationBusinessId,
      productId: operationProductId,
    )) {
      return;
    }
    if (!mounted) return;
    _updateState(() {
      _isSavingDraft = false;
      _isPublishing = false;
    });

    if (operationProductId != null) {
      final reconciled = await _tryReconcileCommittedProduct(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        operationStartTime: operationStartTime,
      );
      if (reconciled) return;
    }

    if (!mounted) return;

    // When operationProductId is null, check if a product with the same name exists
    Product? possibleMatch;
    if (operationProductId == null) {
      try {
        possibleMatch = await _productRepository.findProductByName(
          trimmedName,
          businessId: operationBusinessId,
        );
      } catch (error, stackTrace) {
        AppLogger.swallowed('CreateNewProductView', 'Handled exception in _tryReconcileCommittedProduct', error, stackTrace);
      }
    }

    if (!_isCurrentFormOperation(
      generation: operationGeneration,
      businessId: operationBusinessId,
      productId: operationProductId,
    )) {
      return;
    }
    if (!mounted) return;

    if (possibleMatch != null) {
      // Truthful uncertain state: do NOT auto-adopt without durable unique operation ID
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
          ),
          backgroundColor: const Color(0xFFB45309),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Review',
            textColor: Colors.white,
            onPressed: () {
              _showPossibleMatchReviewDialog(possibleMatch!);
            },
          ),
        ),
      );
      return;
    }

    // No existing product in DB: general network interruption
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Save outcome uncertain due to network interruption. Your form inputs are preserved.',
        ),
        backgroundColor: const Color(0xFFB45309),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Retry',
          textColor: Colors.white,
          onPressed: () {
            if (isPublish) {
              _handlePublishProduct();
            } else {
              _handleSaveDraft();
            }
          },
        ),
      ),
    );
  }

  Future<void> _showPossibleMatchReviewDialog(Product match) async {
    if (!mounted) return;
    if (match.businessId != _effectiveBusinessId) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.help_outline_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Possible Matching Product',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A product named "${match.name}" exists in your business catalog. Because the network response was interrupted during save, this record may have been created by another user or in a separate session. It has NOT been adopted as the current form\'s saved product.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: const Color(0xFF4B5563),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            match.name,
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111827),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: match.status == 'active'
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            match.status.toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: match.status == 'active'
                                  ? const Color(0xFF166534)
                                  : const Color(0xFF4B5563),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Product ID: ${match.id}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    if (match.createdAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Created: ${match.createdAt!.toLocal().toString().split('.').first}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                    if (match.description != null && match.description!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Description: ${match.description}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF4B5563),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'All your entered form values, staged variants, and photos remain safely preserved. Return to your form to review or rename your product.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF6B7280),
                  fontStyle: FontStyle.italic,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              elevation: 0,
            ),
            child: Text(
              'Return to Form',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handlePublishProduct() async {
    if (_isSavingDraft || _isPublishing) return;

    final trimmedName = _nameController.text.trim();
    final missingName = trimmedName.isEmpty;
    final missingBrand = _selectedBrandId == null && _selectedBrand == null;
    final missingCategory =
        _selectedCategoryId == null && _selectedCategory == null;
    final missingSupplier =
        _selectedSupplierId == null && _selectedSupplier == null;
    final missingTax =
        _selectedTaxCategory == null || _selectedTaxCategory!.trim().isEmpty;
    final missingLocation =
        _trackStockLevels &&
        (_selectedLocationId == null || _locations.isEmpty);

    final costStr = _costPriceController.text.replaceAll(',', '').trim();
    final retailStr = _retailPriceController.text.replaceAll(',', '').trim();
    final costVal = double.tryParse(costStr);
    final retailVal = double.tryParse(retailStr);

    final invalidCost = costVal == null || costVal < 0;
    final invalidRetail = retailVal == null || retailVal <= 0;

    final trimmedSku = _skuController.text.trim();
    final missingSku = trimmedSku.isEmpty;

    // Build human-readable validation error list
    final errors = <String>[];
    if (missingName) errors.add('Product name is required');
    if (missingBrand) errors.add('Brand is required');
    if (missingCategory) errors.add('Category is required');
    if (missingSupplier) errors.add('Primary Supplier is required');
    if (missingTax) errors.add('Tax category is required');
    if (invalidRetail) errors.add('Selling price must be greater than 0');
    if (invalidCost) errors.add('Unit cost cannot be negative');
    if (missingSku)
      errors.add('System SKU is required — enter one or click Auto-generate');
    if (missingLocation) {
      errors.add(
        _locations.isEmpty
            ? 'Create a stock location before publishing'
            : 'Opening Stock Location is required',
      );
    }

    _updateState(() {
      _hasAttemptedPublish = true;
      _validationErrors = errors;
      _nameError = missingName ? 'Enter a product name.' : null;
      _brandError = missingBrand ? 'Select a brand.' : null;
      _categoryError = missingCategory ? 'Select a category.' : null;
      _supplierError = missingSupplier ? 'Select a valid supplier.' : null;
      _taxCategoryError = missingTax ? 'Select a tax category.' : null;
      _locationError = missingLocation
          ? (_locations.isEmpty
                ? 'Create a location before adding stock.'
                : 'Select a stock location.')
          : null;
      _pricingError = invalidRetail
          ? 'Enter a selling price greater than 0.'
          : (invalidCost ? 'Unit cost cannot be negative.' : null);
      _skuError = missingSku
          ? 'Enter a System SKU or click Auto-generate.'
          : null;
    });

    if (errors.isNotEmpty) {
      // Scroll to the validation summary panel at the top of the form
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _validationSummaryKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeInOut,
            alignment: 0.0,
          );
        }
      });
      return;
    }

    // All required fields are valid — clear the validation summary
    if (_validationErrors.isNotEmpty) {
      _updateState(() => _validationErrors = []);
    }

    // costVal and retailVal are guaranteed non-null here (validated above)
    final cost = costVal!;
    final retail = retailVal!;

    if (retail < cost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Warning: Selling price is below unit cost.'),
          backgroundColor: Color(0xFFB45309),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    int openingStock = 0;
    if (_trackStockLevels) {
      final stockStr = _openingStockController.text.trim();
      if (stockStr.isNotEmpty) {
        final parsed = int.tryParse(stockStr);
        if (parsed == null || parsed < 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Opening stock cannot be negative.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        openingStock = parsed;
      }
    }

    final operationGeneration = _formContextGeneration;
    final operationBusinessId = _effectiveBusinessId;
    final operationProductId = _savedProductId;
    final operationLocationId = _selectedLocationId;
    final operationStartTime = DateTime.now().toUtc();
    _updateState(() => _isPublishing = true);

    try {
      String? resolvedSupplierId = _selectedSupplierId;
      if (resolvedSupplierId == null && _selectedSupplier != null) {
        final match = _suppliers
            .where((s) => s.name == _selectedSupplier)
            .firstOrNull;
        if (match != null) {
          resolvedSupplierId = match.id;
        }
      }

      if (resolvedSupplierId == null ||
          !_CreateNewProductViewState._uuidRegex.hasMatch(resolvedSupplierId)) {
        _updateState(() {
          _isPublishing = false;
          _supplierError = 'Select a valid supplier.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Select a valid supplier.'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final costCents = (cost * 100).round();
      final retailCents = (retail * 100).round();

      final enabledVariants = _hasVariants
          ? _stagedVariants.where((v) => v.isEnabled).toList()
          : <StagedVariantItem>[];

      // Check variant configurations if variants enabled
      if (_hasVariants) {
        if (enabledVariants.isEmpty) {
          _updateState(() => _isPublishing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('At least one variant must be enabled to publish.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        final skus = enabledVariants.map((v) => v.sku.trim()).toList();
        if (skus.any((s) => s.isEmpty)) {
          _updateState(() => _isPublishing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('All variant combinations must have a valid SKU.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (skus.toSet().length != skus.length) {
          _updateState(() => _isPublishing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Variant combinations contain duplicate SKUs. Ensure each SKU is unique.',
              ),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }

      final firstVar = (_hasVariants && enabledVariants.isNotEmpty)
          ? enabledVariants.first
          : null;
      final effectiveSku = trimmedSku.isNotEmpty
          ? trimmedSku
          : (firstVar?.sku.trim() ?? '');
      final effectiveCostCents = firstVar?.costPriceCents ?? costCents;
      final effectiveRetailCents = firstVar?.retailPriceCents ?? retailCents;
      final effectiveOpeningStock = firstVar != null
          ? (_trackStockLevels ? firstVar.openingStock : 0)
          : openingStock;

      final normalizedTags = ProductRepository.normalizeTags(_tags);

      final activeColorIds = _generatorColors
          .map((c) => _getColorOptionId(c))
          .whereType<String>()
          .toSet();
      final imagesToPersist = _images.where((img) {
        if (img.colorOptionValueId == null) return true;
        return activeColorIds.contains(img.colorOptionValueId);
      }).toList();

      final published = await _productRepository.publishProduct(
        productId: operationProductId,
        businessId: operationBusinessId,
        name: trimmedName,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        brandId: _selectedBrandId ?? _selectedBrand,
        categoryId: _selectedCategoryId ?? _selectedCategory,
        collectionId: _selectedCollectionId ?? _selectedCollection,
        supplierId: resolvedSupplierId,
        taxCategory: _selectedTaxCategory,
        tags: normalizedTags,
        costPriceCents: effectiveCostCents,
        retailPriceCents: effectiveRetailCents,
        sku: effectiveSku,
        barcode: _barcodeController.text.trim().isEmpty
            ? null
            : _barcodeController.text.trim(),
        trackStockLevels: _trackStockLevels,
        locationId: operationLocationId,
        locationName: _selectedLocationName,
        openingStock: effectiveOpeningStock,
        lowStockThreshold: int.tryParse(_reorderPointController.text.trim()),
        images: imagesToPersist,
        onImageUploadStarted: (image) => _onImageUploadStarted(
          image: image,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
        onImageUploadCompleted: (stagedImage, savedImage) =>
            _onImageUploadCompleted(
          stagedImage: stagedImage,
          savedImage: savedImage,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
      );
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }

      // If product has variants, update/reconcile variants safely without duplicates
      if (_hasVariants && enabledVariants.isNotEmpty) {
        final existing = await _productRepository.getProductVariants(
          published.id,
        );
        final remainingExisting = List<ProductVariant>.from(existing);

        for (int i = 0; i < enabledVariants.length; i++) {
          final item = enabledVariants[i];
          final trimmedItemSku = item.sku.trim();
          ProductVariant? match;
          if (item.id.isNotEmpty) {
            match = remainingExisting.firstWhereOrNull((v) => v.id == item.id);
          }
          if (trimmedItemSku.isNotEmpty) {
            match ??= remainingExisting.firstWhereOrNull(
              (v) => v.sku.trim().toLowerCase() == trimmedItemSku.toLowerCase(),
            );
          }
          if (match == null && item.color != null && item.size != null) {
            match = remainingExisting.firstWhereOrNull(
              (v) =>
                  v.color?.toLowerCase() == item.color?.toLowerCase() &&
                  v.size?.toLowerCase() == item.size?.toLowerCase(),
            );
          }
          if (match == null && i == 0 && remainingExisting.isNotEmpty) {
            match = remainingExisting.first;
          }

          if (match != null) {
            remainingExisting.remove(match);
            item.id = match.id;
            await _productRepository.updateVariant(
              variantId: match.id,
              productId: published.id,
              businessId: operationBusinessId,
              sku: trimmedItemSku.isNotEmpty ? trimmedItemSku : match.sku,
              color: item.color,
              size: item.size,
              material: item.material,
              costPriceCents: item.costPriceCents,
              retailPriceCents: item.retailPriceCents,
              status: item.status,
            );
          } else {
            final created = await _productRepository.createVariant(
              productId: published.id,
              businessId: operationBusinessId,
              sku: trimmedItemSku,
              color: item.color,
              size: item.size,
              material: item.material,
              costPriceCents: item.costPriceCents,
              retailPriceCents: item.retailPriceCents,
              status: item.status,
              locationId: operationLocationId,
              initialStock: _trackStockLevels ? item.openingStock : 0,
            );
            item.id = created.id;
          }
        }
      }

      InventoryChangeNotifier.instance.notifyInventoryChanged();

      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;

      _updateState(() {
        _savedProductId = published.id;
        _tags.clear();
        _tags.addAll(
          published.tags.isNotEmpty ? published.tags : normalizedTags,
        );
        _lastSavedSnapshot = _takeFormSnapshot();
        _isPublishing = false;
      });

      unawaited(_loadMostUsedTags());

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Product published'),
          backgroundColor: Color(0xFF181513),
          behavior: SnackBarBehavior.floating,
        ),
      );

      widget.onPublishSuccess?.call(published);

      if (widget.onPublishProduct != null) {
        await widget.onPublishProduct!();
      } else if (Navigator.canPop(context)) {
        unawaited(Navigator.maybePop(context));
      }
    } on OptimisticLockException catch (ole) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      _updateState(() => _isPublishing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ole.message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Refresh',
            textColor: Colors.white,
            onPressed: _loadInitialProductData,
          ),
        ),
      );
    } on TimeoutException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: true,
        operationStartTime: operationStartTime,
      );
    } on SocketException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: true,
        operationStartTime: operationStartTime,
      );
    } on PostgrestException catch (pe) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      _updateState(() => _isPublishing = false);
      AppLogger.debug('CreateNewProductView.publishProduct', 'PostgrestException: code=${pe.code}, message=${pe.message}, details=${pe.details}');
      final isDuplicate =
          pe.code == '23505' ||
          pe.message.contains('products_business_id_name_key') ||
          (pe.details?.toString().contains('products_business_id_name_key') ??
              false);
      if (isDuplicate) {
        _updateState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  unawaited(_showPossibleMatchReviewDialog(match));
                }
              },
            ),
          ),
        );
        return;
      }
      final isUuidError = pe.code == '22P02' || pe.message.contains('uuid');
      final errorMsg = isUuidError
          ? 'Select a valid supplier.'
          : "We couldn't save this product. Please review the highlighted fields and try again.";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      _updateState(() => _isPublishing = false);
      if (e is ProductMediaUploadException) {
        _onImageUploadFailed(
          error: e,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        );
        return;
      }
      AppLogger.warn('CreateNewProductView.publishProduct', 'Error: $e');
      final str = e.toString();
      if (str.contains('SocketException') ||
          str.contains('TimeoutException') ||
          str.contains('ClientException')) {
        await _handleUncertainSave(
          operationGeneration: operationGeneration,
          operationBusinessId: operationBusinessId,
          operationProductId: operationProductId,
          trimmedName: trimmedName,
          isPublish: true,
          operationStartTime: operationStartTime,
        );
        return;
      }
      if (str.contains('23505') ||
          str.contains('products_business_id_name_key')) {
        _updateState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  unawaited(_showPossibleMatchReviewDialog(match));
                }
              },
            ),
          ),
        );
        return;
      }
      final raw = e
          .toString()
          .replaceAll('Exception: ', '')
          .replaceAll('ArgumentError: ', '');
      final isTechnical =
          raw.contains('PostgrestException') ||
          raw.contains('22P02');
      final errorMsg = isTechnical
          ? "We couldn't save this product. Please review the highlighted fields and try again."
          : raw;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleBack() async {
    if (_hasUnsavedWork) {
      final shouldLeave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Leave product setup?',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181614),
            ),
          ),
          content: Text(
            'Your unsaved product information will be lost.',
            style: GoogleFonts.inter(
              fontSize: 14,
              color: const Color(0xFF5E574E),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'Stay',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                'Leave',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFDC2626),
                ),
              ),
            ),
          ],
        ),
      );

      if (shouldLeave != true) {
        return;
      }
    }

    if (!mounted) {
      return;
    }

    if (widget.onBack != null) {
      widget.onBack!.call();
      return;
    }

    if (Navigator.canPop(context)) {
      unawaited(Navigator.maybePop(context));
    }
  }
}
