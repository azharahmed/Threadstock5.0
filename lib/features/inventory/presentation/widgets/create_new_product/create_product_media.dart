// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

extension _CreateProductMedia on _CreateNewProductViewState {
  List<ProductImageItem> get _currentTabImages {
    if (!_hasVariants || _generatorColors.isEmpty) {
      return _images;
    }
    if (_selectedMediaTabOptionId == null) {
      return _images.where((img) => img.colorOptionValueId == null).toList();
    }
    return _images
        .where((img) => img.colorOptionValueId == _selectedMediaTabOptionId)
        .toList();
  }

  void _onImageUploadStarted({
    required ProductImageItem image,
    required int generation,
    required String? businessId,
    required String? productId,
  }) {
    if (!_isCurrentFormOperation(
      generation: generation,
      businessId: businessId,
      productId: productId,
    )) {
      return;
    }
    _updateState(() {
      _uploadingImageIds.add(image.id);
      _imageUploadErrors.remove(image.id);
    });
  }

  void _onImageUploadCompleted({
    required ProductImageItem stagedImage,
    required ProductImageItem savedImage,
    required int generation,
    required String? businessId,
    required String? productId,
  }) {
    if (!_isCurrentFormOperation(
      generation: generation,
      businessId: businessId,
      productId: productId,
    )) {
      return;
    }
    final imageIndex = _images.indexWhere(
      (entry) => entry.id == stagedImage.id,
    );
    _updateState(() {
      _uploadingImageIds.remove(stagedImage.id);
      _imageUploadErrors.remove(stagedImage.id);
      if (imageIndex >= 0) _images[imageIndex] = savedImage;
    });
  }

  void _onImageUploadFailed({
    required ProductMediaUploadException error,
    required int generation,
    required String? businessId,
    required String? productId,
  }) {
    if (!_isCurrentFormOperation(
      generation: generation,
      businessId: businessId,
      productId: productId,
    )) {
      return;
    }
    _updateState(() {
      _uploadingImageIds.remove(error.itemId);
      _imageUploadErrors[error.itemId] = error;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error.displayMessage),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickImages() async {
    if (_isPickingImages) return;
    final formGeneration = _formContextGeneration;
    final businessId = _effectiveBusinessId;
    _updateState(() => _isPickingImages = true);
    try {
      final picked = await _mediaRepository.pickImages(allowMultiple: true);
      if (!mounted ||
          formGeneration != _formContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      if (picked.isNotEmpty) {
        _updateState(() {
          final targetColorId = (_hasVariants && _generatorColors.isNotEmpty)
              ? _selectedMediaTabOptionId
              : null;

          final existingInScope = _images
              .where((img) => img.colorOptionValueId == targetColorId)
              .toList();
          final hasColorPrimaryInScope =
              targetColorId != null &&
              existingInScope.any((img) => img.isColorPrimary);
          final hasProductPrimary = _images.any((img) => img.isPrimary);

          for (int i = 0; i < picked.length; i++) {
            final item = picked[i];
            final shouldBeProductPrimary =
                !hasProductPrimary &&
                ((targetColorId == null && i == 0) ||
                    (_images.isEmpty && i == 0));
            final shouldBeColorPrimary =
                targetColorId != null &&
                !hasColorPrimaryInScope &&
                (existingInScope.isEmpty && i == 0);

            _images.add(
              item.copyWith(
                colorOptionValueId: targetColorId,
                isPrimary: shouldBeProductPrimary,
                isColorPrimary: shouldBeColorPrimary,
                sortOrder: _images.length,
              ),
            );
          }
          final tabItems = _currentTabImages;
          _selectedImageIndex = tabItems.isEmpty ? 0 : tabItems.length - 1;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e
                  .toString()
                  .replaceAll('Exception: ', '')
                  .replaceAll('ArgumentError: ', ''),
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted && formGeneration == _formContextGeneration) {
        _updateState(() => _isPickingImages = false);
      }
    }
  }

  Future<void> _replaceCurrentImage() async {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty || _isPickingImages) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];
    final globalIndex = _images.indexOf(currentItem);
    if (globalIndex == -1) return;

    final formGeneration = _formContextGeneration;
    final businessId = _effectiveBusinessId;
    _updateState(() => _isPickingImages = true);
    try {
      final picked = await _mediaRepository.pickImages(allowMultiple: false);
      if (!mounted ||
          formGeneration != _formContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      if (picked.isNotEmpty) {
        _updateState(() {
          _images[globalIndex] = picked.first.copyWith(
            colorOptionValueId: currentItem.colorOptionValueId,
            isPrimary: currentItem.isPrimary,
            isColorPrimary: currentItem.isColorPrimary,
            sortOrder: currentItem.sortOrder,
          );
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e
                  .toString()
                  .replaceAll('Exception: ', '')
                  .replaceAll('ArgumentError: ', ''),
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted && formGeneration == _formContextGeneration) {
        _updateState(() => _isPickingImages = false);
      }
    }
  }

  void _removeCurrentImage() {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final itemToRemove = tabItems[_selectedImageIndex];
    final globalIndex = _images.indexOf(itemToRemove);
    if (globalIndex == -1) return;

    _updateState(() {
      final wasProductPrimary = itemToRemove.isPrimary;
      final wasColorPrimary = itemToRemove.isColorPrimary;
      final colorId = itemToRemove.colorOptionValueId;

      _images.removeAt(globalIndex);

      if (wasProductPrimary) {
        final remainingGeneral = _images
            .where((img) => img.colorOptionValueId == null)
            .toList();
        if (remainingGeneral.isNotEmpty) {
          final idx = _images.indexOf(remainingGeneral.first);
          _images[idx] = remainingGeneral.first.copyWith(isPrimary: true);
        } else if (_images.isNotEmpty) {
          _images[0] = _images[0].copyWith(isPrimary: true);
        }
      }

      if (wasColorPrimary && colorId != null) {
        final remainingColor = _images
            .where((img) => img.colorOptionValueId == colorId)
            .toList();
        if (remainingColor.isNotEmpty) {
          final idx = _images.indexOf(remainingColor.first);
          _images[idx] = remainingColor.first.copyWith(isColorPrimary: true);
        }
      }

      final newTabItems = _currentTabImages;
      if (_selectedImageIndex >= newTabItems.length) {
        _selectedImageIndex = newTabItems.isEmpty ? 0 : newTabItems.length - 1;
      }
    });
  }

  void _setCurrentImageProductPrimary() {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];

    _updateState(() {
      for (int i = 0; i < _images.length; i++) {
        _images[i] = _images[i].copyWith(isPrimary: _images[i] == currentItem);
      }
    });
  }

  void _setCurrentImageColorPrimary() {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];
    final colorId = currentItem.colorOptionValueId;
    if (colorId == null) return;

    _updateState(() {
      for (int i = 0; i < _images.length; i++) {
        if (_images[i].colorOptionValueId == colorId) {
          _images[i] = _images[i].copyWith(
            isColorPrimary: _images[i] == currentItem,
          );
        }
      }
    });
  }

  void _assignCurrentImageToColor(String? targetColorOptionId) {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];
    final globalIndex = _images.indexOf(currentItem);
    if (globalIndex == -1) return;

    _updateState(() {
      final hasColorPrimary =
          targetColorOptionId != null &&
          _images.any(
            (img) =>
                img.colorOptionValueId == targetColorOptionId &&
                img.isColorPrimary,
          );

      final hasProductPrimary =
          targetColorOptionId == null &&
          _images.any((img) => img.colorOptionValueId == null && img.isPrimary);

      _images[globalIndex] = currentItem.copyWith(
        colorOptionValueId: targetColorOptionId,
        clearColor: targetColorOptionId == null,
        isColorPrimary: targetColorOptionId != null ? !hasColorPrimary : false,
        isPrimary: targetColorOptionId == null
            ? (!hasProductPrimary || currentItem.isPrimary)
            : currentItem.isPrimary,
      );

      final newTabItems = _currentTabImages;
      if (_selectedImageIndex >= newTabItems.length) {
        _selectedImageIndex = newTabItems.isEmpty ? 0 : newTabItems.length - 1;
      }
    });
  }

  // Card 3: Product Imagery
  Widget _buildImageUploadStatusBadge(ProductImageItem image) {
    final error = _imageUploadErrors[image.id];
    final isUploading = _uploadingImageIds.contains(image.id);
    final isPersisted =
        image.storagePath?.isNotEmpty == true &&
        image.remoteUrl?.isNotEmpty == true;
    final label = error != null
        ? 'Upload failed'
        : isUploading
        ? 'Uploading'
        : isPersisted
        ? 'Saved'
        : 'Staged';
    final color = error != null
        ? const Color(0xFFB91C1C)
        : isUploading
        ? const Color(0xFF1D4ED8)
        : isPersisted
        ? const Color(0xFF15803D)
        : const Color(0xFF475569);

    return Container(
      key: ValueKey('product_image_status_${image.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildProductImageryCard() {
    final showColorTabs = _hasVariants && _generatorColors.isNotEmpty;
    final currentTabImages = _currentTabImages;
    final hasImages = currentTabImages.isNotEmpty;
    final safeIndex =
        (_selectedImageIndex >= 0 &&
            _selectedImageIndex < currentTabImages.length)
        ? _selectedImageIndex
        : 0;
    final currentImage = hasImages ? currentTabImages[safeIndex] : null;

    final currentTabColorName = _selectedMediaTabOptionId != null
        ? _getColorDisplayName(_selectedMediaTabOptionId)
        : null;

    final generalImages = _images
        .where((img) => img.colorOptionValueId == null)
        .toList();
    final generalCount = generalImages.length;
    final generalPrimary = generalImages
            .where((img) => img.isPrimary)
            .firstOrNull ??
        generalImages.firstOrNull;

    final isColorTab = _selectedMediaTabOptionId != null;
    final isInheritingGeneral = isColorTab && !hasImages && generalCount > 0;

    final effectiveImage = hasImages
        ? currentTabImages[safeIndex]
        : (isInheritingGeneral ? generalPrimary : null);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.photo_library_outlined,
            title: 'Product Imagery',
            subtitle: 'Add high-quality images to showcase your product.',
          ),
          const SizedBox(height: 16),

          // Color Tabs (Requirement 3, 18, 19, 20)
          if (showColorTabs) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // General Tab
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      selected: _selectedMediaTabOptionId == null,
                      backgroundColor: const Color(0xFFF8FAFC),
                      selectedColor: const Color(0xFFFEF3C7),
                      checkmarkColor: const Color(0xFFB45309),
                      side: BorderSide(
                        color: _selectedMediaTabOptionId == null
                            ? const Color(0xFFD97706)
                            : const Color(0xFFE2E8F0),
                        width: _selectedMediaTabOptionId == null ? 1.5 : 1,
                      ),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.dashboard_customize_outlined,
                            size: 14,
                            color: _selectedMediaTabOptionId == null
                                ? const Color(0xFFB45309)
                                : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'General Product Images',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: _selectedMediaTabOptionId == null
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _selectedMediaTabOptionId == null
                                  ? const Color(0xFFB45309)
                                  : const Color(0xFF334155),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedMediaTabOptionId == null
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$generalCount',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: _selectedMediaTabOptionId == null
                                    ? const Color(0xFF92400E)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                        ],
                      ),
                      onSelected: (_) {
                        _updateState(() {
                          _selectedMediaTabOptionId = null;
                          _selectedImageIndex = 0;
                        });
                      },
                    ),
                  ),

                  // Individual Color Tabs
                  for (final color in _generatorColors) ...[
                    Builder(
                      builder: (context) {
                        final colorId = _getColorOptionId(color);
                        final isSelected = _selectedMediaTabOptionId == colorId;
                        final swatch = _getSwatchColor(color);
                        final count = _images
                            .where((img) => img.colorOptionValueId == colorId)
                            .length;
                        final inherits = count == 0 && generalCount > 0;

                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: isSelected,
                            backgroundColor: Colors.white,
                            selectedColor: const Color(0xFFFEF3C7),
                            checkmarkColor: const Color(0xFFB45309),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFFE2E8F0),
                              width: isSelected ? 1.5 : 1,
                            ),
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (swatch != null) ...[
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: swatch,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFF94A3B8),
                                        width: 0.8,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  '$color Images',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? const Color(0xFFB45309)
                                        : const Color(0xFF334155),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: count > 0
                                        ? (isSelected
                                            ? const Color(0xFFFDE68A)
                                            : const Color(0xFFE2E8F0))
                                        : (inherits
                                            ? (isSelected
                                                ? const Color(0xFFDBEAFE)
                                                : const Color(0xFFF1F5F9))
                                            : (isSelected
                                                ? const Color(0xFFFEF3C7)
                                                : const Color(0xFFF8FAFC))),
                                    borderRadius: BorderRadius.circular(10),
                                    border: inherits
                                        ? Border.all(
                                            color: isSelected
                                                ? const Color(0xFF93C5FD)
                                                : const Color(0xFFCBD5E1),
                                            width: 0.8,
                                          )
                                        : null,
                                  ),
                                  child: Text(
                                    count > 0
                                        ? '$count'
                                        : (inherits ? 'Inherited' : 'Optional'),
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: count > 0
                                          ? (isSelected
                                              ? const Color(0xFF92400E)
                                              : const Color(0xFF475569))
                                          : (inherits
                                              ? (isSelected
                                                  ? const Color(0xFF1D4ED8)
                                                  : const Color(0xFF475569))
                                              : (isSelected
                                                  ? const Color(0xFFB45309)
                                                  : const Color(0xFF64748B))),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            onSelected: (_) {
                              _updateState(() {
                                _selectedMediaTabOptionId = colorId;
                                _selectedImageIndex = 0;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Tab Scope Context Banner (Requirements 4, 7, 8)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Icon(
                    _selectedMediaTabOptionId == null
                        ? Icons.photo_library_outlined
                        : (isInheritingGeneral
                            ? Icons.link_rounded
                            : Icons.palette_outlined),
                    size: 15,
                    color: isInheritingGeneral
                        ? const Color(0xFF2563EB)
                        : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (_selectedMediaTabOptionId == null) ...[
                            TextSpan(
                              text: 'General Product Images — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Used across this product unless a color has its own images.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ] else if (isInheritingGeneral) ...[
                            TextSpan(
                              text: '$currentTabColorName Images (Optional) — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'General product images are currently used for $currentTabColorName. Add a $currentTabColorName-specific image only if you want to override them.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ] else if (hasImages) ...[
                            TextSpan(
                              text: '$currentTabColorName Images — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Overriding General Product Images for all $currentTabColorName variants.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ] else ...[
                            TextSpan(
                              text: '$currentTabColorName Images (Optional) — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Used for all $currentTabColorName variants. If none are added, General Product Images are used.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ],
                      ),
                      style: GoogleFonts.inter(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Image Gallery & Thumbnails Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Main Image Box
              Expanded(
                child: Container(
                  height: 230,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: effectiveImage == null
                            ? InkWell(
                                onTap: _pickImages,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.add_photo_alternate_outlined,
                                        size: 40,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _selectedMediaTabOptionId == null
                                            ? 'No general images yet'
                                            : 'No $currentTabColorName images yet (Optional)',
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF4B5563),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'PNG, JPG or WEBP up to 10MB',
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          color: const Color(0xFF9CA3AF),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _selectedMediaTabOptionId == null
                                            ? 'Used across this product unless a color has its own images.'
                                            : 'Used for all $currentTabColorName variants. If none are added, General Product Images are used.',
                                        textAlign: TextAlign.center,
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          color: const Color(0xFF9CA3AF),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFD1D5DB),
                                          ),
                                        ),
                                        child: Text(
                                          _selectedMediaTabOptionId == null
                                              ? 'Upload general image'
                                              : 'Upload for $currentTabColorName',
                                          style: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF374151),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: effectiveImage.bytes != null
                                    ? Image.memory(
                                        effectiveImage.bytes!,
                                        fit: BoxFit.contain,
                                        height: 220,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(
                                                  Icons.checkroom_rounded,
                                                  size: 48,
                                                  color: Color(0xFF9CA3AF),
                                                ),
                                      )
                                    : SafeImage(
                                        source:
                                            effectiveImage.remoteUrl ??
                                            effectiveImage.storagePath,
                                        height: 220,
                                        fit: BoxFit.contain,
                                        fallback: const Icon(
                                          Icons.checkroom_rounded,
                                          size: 48,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                              ),
                      ),
                      if (effectiveImage != null && isInheritingGeneral)
                        Positioned(
                          top: 10,
                          right: 10,
                          child: _buildImageUploadStatusBadge(effectiveImage),
                        ),
                      if (isInheritingGeneral) ...[
                        // Inherited Badge Overlay (Top Left)
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFBFDBFE),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.link_rounded,
                                      size: 12,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Using General Product Image',
                                      style: GoogleFonts.inter(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF1D4ED8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xE6FFFFFF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Text(
                                  'Inherited for $currentTabColorName',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Bottom Note: Visual inheritance only
                        Positioned(
                          bottom: 8,
                          left: 10,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xDD1E293B),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline_rounded,
                                  size: 13,
                                  color: Color(0xFF93C5FD),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Visual fallback only — no duplicate image file or database record.',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (hasImages && currentImage != null) ...[
                        // Context Badges on top-left (Requirement 21)
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              if (currentImage.isPrimary)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFFFDE68A),
                                    ),
                                  ),
                                  child: Text(
                                    '★ Product Primary',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                              if (currentImage.isColorPrimary)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEDE9FE),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFFDDD6FE),
                                    ),
                                  ),
                                  child: Text(
                                    '★ Color Primary',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF6D28D9),
                                    ),
                                  ),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xE6FFFFFF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Text(
                                  _getColorDisplayName(
                                    currentImage.colorOptionValueId,
                                  ),
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Action icons on top-right (Assign to menu + Delete)
                        Positioned(
                          top: 10,
                          right: 10,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildImageUploadStatusBadge(currentImage),
                              const SizedBox(width: 6),
                              // Assign to menu (Requirement 7)
                              if (showColorTabs)
                                Container(
                                  height: 28,
                                  decoration: const BoxDecoration(
                                    color: Color(0xE6FFFFFF),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x14000000),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                  child: PopupMenuButton<String?>(
                                    tooltip: 'Assign to color',
                                    icon: const Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 16,
                                      color: Color(0xFF4B5563),
                                    ),
                                    padding: EdgeInsets.zero,
                                    onSelected: (val) {
                                      _assignCurrentImageToColor(val);
                                    },
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: null,
                                        child: Text(
                                          'Assign to: General',
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      for (final c in _generatorColors)
                                        PopupMenuItem(
                                          value: _getColorOptionId(c),
                                          child: Text(
                                            'Assign to: $c',
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              const SizedBox(width: 6),

                              // Remove button
                              Tooltip(
                                message: 'Remove image',
                                child: InkWell(
                                  onTap: _removeCurrentImage,
                                  borderRadius: BorderRadius.circular(20),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: const BoxDecoration(
                                      color: Color(0xE6FFFFFF),
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Color(0x14000000),
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Thumbnail Strip (Vertical) (Requirement 17, 21)
              Column(
                children: [
                  if (isInheritingGeneral && generalPrimary != null) ...[
                    Tooltip(
                      message: 'General Product Image (Inherited)',
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF93C5FD),
                            width: 1.5,
                          ),
                        ),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: generalPrimary.bytes != null
                                  ? Image.memory(
                                      generalPrimary.bytes!,
                                      fit: BoxFit.cover,
                                      width: 54,
                                      height: 54,
                                      errorBuilder:
                                          (context, error, stackTrace) =>
                                              const Icon(
                                                Icons.image_outlined,
                                                size: 18,
                                                color: Color(0xFF9CA3AF),
                                              ),
                                    )
                                  : SafeImage(
                                      source:
                                          generalPrimary.remoteUrl ??
                                          generalPrimary.storagePath,
                                      fit: BoxFit.cover,
                                      height: 54,
                                      fallback: const Icon(
                                        Icons.image_outlined,
                                        size: 18,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                    ),
                            ),
                            Positioned(
                              bottom: 2,
                              right: 2,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF2563EB),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.link_rounded,
                                  size: 8,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ] else ...[
                    for (int i = 0; i < currentTabImages.length; i++) ...[
                      InkWell(
                        onTap: () => _updateState(() => _selectedImageIndex = i),
                        borderRadius: BorderRadius.circular(6),
                        child: Stack(
                          children: [
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: _selectedImageIndex == i
                                      ? const Color(0xFFD97706)
                                      : const Color(0xFFE5E7EB),
                                  width: _selectedImageIndex == i ? 2 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: currentTabImages[i].bytes != null
                                    ? Image.memory(
                                        currentTabImages[i].bytes!,
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(
                                                  Icons.image_outlined,
                                                  size: 18,
                                                  color: Color(0xFF9CA3AF),
                                                ),
                                      )
                                    : SafeImage(
                                        source:
                                            currentTabImages[i].remoteUrl ??
                                            currentTabImages[i].storagePath,
                                        fit: BoxFit.cover,
                                        fallback: const Icon(
                                          Icons.image_outlined,
                                          size: 18,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                              ),
                            ),
                            if (currentTabImages[i].isPrimary ||
                                currentTabImages[i].isColorPrimary)
                              Positioned(
                                top: 2,
                                right: 2,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: currentTabImages[i].isPrimary
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF7C3AED),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                  // Add image tile (Requirement 6)
                  Tooltip(
                    message: _selectedMediaTabOptionId == null
                        ? 'Upload general image'
                        : (isInheritingGeneral
                            ? 'Upload $currentTabColorName override image'
                            : 'Upload for $currentTabColorName'),
                    child: InkWell(
                      onTap: _pickImages,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isInheritingGeneral
                                ? const Color(0xFF93C5FD)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: isInheritingGeneral
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Bottom Action Buttons & Recommendations
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _pickImages,
                icon: const Icon(Icons.file_upload_outlined, size: 15),
                label: Text(
                  _selectedMediaTabOptionId == null
                      ? 'Add Image'
                      : (isInheritingGeneral
                          ? 'Add $currentTabColorName Override Image'
                          : 'Add $currentTabColorName Image'),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF374151),
                  side: const BorderSide(color: Color(0xFFD1D5DB)),
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (isInheritingGeneral)
                OutlinedButton.icon(
                  onPressed: () {
                    _updateState(() {
                      _selectedMediaTabOptionId = null;
                      _selectedImageIndex = 0;
                    });
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: const Text('Manage General Images'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF64748B),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              if (hasImages && currentImage != null) ...[
                OutlinedButton.icon(
                  onPressed: _replaceCurrentImage,
                  icon: const Icon(Icons.sync_rounded, size: 15),
                  label: const Text('Replace Image'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!currentImage.isPrimary)
                  Tooltip(
                    message: 'Use this image as the default product image.',
                    child: OutlinedButton.icon(
                      onPressed: _setCurrentImageProductPrimary,
                      icon: const Icon(Icons.star_outline_rounded, size: 15),
                      label: const Text('Set Product Primary'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB45309),
                        side: const BorderSide(color: Color(0xFFFDE68A)),
                        backgroundColor: const Color(0xFFFFFBEB),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        textStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                if (currentImage.colorOptionValueId != null &&
                    !currentImage.isColorPrimary)
                  OutlinedButton.icon(
                    onPressed: _setCurrentImageColorPrimary,
                    icon: const Icon(Icons.color_lens_outlined, size: 15),
                    label: Text('Set as $currentTabColorName Primary'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF6D28D9),
                      side: const BorderSide(color: Color(0xFFDDD6FE)),
                      backgroundColor: const Color(0xFFF5F3FF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      textStyle: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'PNG, JPG, WEBP up to 10MB  •  800 × 1000 recommended',
            style: GoogleFonts.inter(
              fontSize: 11,
              color: const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }
}
