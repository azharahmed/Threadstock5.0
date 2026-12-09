// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

extension _NewSaleCustomerDialog on _NewSaleViewState {
  Widget _buildCustomerSearchTile({
    Key? key,
    required String name,
    required String subtitle,
    required VoidCallback onTap,
    bool isAttached = false,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: isAttached
            ? BoxDecoration(
                color: const Color(0xFFF2EDE5),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBA8A55)),
              )
            : null,
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: isAttached
                    ? const Color(0xFFBA8A55)
                    : const Color(0xFFF2EDE5),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isAttached ? Colors.white : const Color(0xFFBA8A55),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF2C2720),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isAttached) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFF81C784)),
                          ),
                          child: Text(
                            'Attached',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2E7D32),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF8A8276),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (isAttached)
              const Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: Color(0xFF2E7D32),
              ),
          ],
        ),
      ),
    );
  }

  void _showSelectCustomerDialog() {
    final searchCtrl = TextEditingController();
    final newNameCtrl = TextEditingController();
    final newPhoneCtrl = TextEditingController();
    final newEmailCtrl = TextEditingController();

    final searchFocusNode = FocusNode();
    final nameFocusNode = FocusNode();
    final phoneFocusNode = FocusNode();
    final emailFocusNode = FocusNode();

    // Default country/ISD from current business settings
    final bizCountryCode =
        CurrentBusinessService.instance.currentBusiness?.countryCode ?? 'IN';
    final defaultIsd = CustomerInputClassifier.defaultIsdForCountryCode(
      bizCountryCode,
    );
    String selectedIsd = defaultIsd;

    List<Customer> recentCustomers = [];
    bool isLoadingRecent = true;
    List<Customer> searchResults = [];
    bool isSearching = false;
    bool showCreateForm = false;
    String? formError;
    Customer? duplicateCustomer;
    bool isCreating = false;

    // Track user manual edits to ensure we NEVER overwrite manual user input
    bool isNameManuallyEdited = false;
    bool isPhoneManuallyEdited = false;
    bool isEmailManuallyEdited = false;

    Timer? debounceTimer;
    bool hasLoadedInitial = false;

    final businessId = CurrentBusinessService.instance.currentBusinessId ?? '';

    void Function()? listenerCleanup;

    showDialog(
      context: context,
      builder: (ctx) => DialogControllerScope(
        onDispose: () {
          searchCtrl.dispose();
          newNameCtrl.dispose();
          newPhoneCtrl.dispose();
          newEmailCtrl.dispose();
          searchFocusNode.dispose();
          nameFocusNode.dispose();
          phoneFocusNode.dispose();
          emailFocusNode.dispose();
        },
        child: StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> loadRecentCustomers() async {
            if (!ctx.mounted) return;
            setModalState(() => isLoadingRecent = true);
            try {
              String resolvedBizId = businessId;
              if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
                final res = await SalesRepository.instance
                    .resolveCurrentBusinessId();
                if (res != null && res.isNotEmpty) resolvedBizId = res;
              }
              final list = await SalesRepository.instance.getRecentCustomers(
                businessId: resolvedBizId,
                limit: 10,
              );
              if (ctx.mounted) {
                setModalState(() {
                  recentCustomers = list;
                  isLoadingRecent = false;
                });
              }
            } catch (e) {
              if (ctx.mounted) {
                setModalState(() {
                  isLoadingRecent = false;
                });
              }
            }
          }

          if (!hasLoadedInitial) {
            hasLoadedInitial = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              loadRecentCustomers();
            });

            void onCustomerChanged() {
              if (ctx.mounted) {
                loadRecentCustomers();
              }
            }

            CustomerChangeNotifier.instance.addListener(onCustomerChanged);
            listenerCleanup = () {
              CustomerChangeNotifier.instance.removeListener(onCustomerChanged);
            };
          }

          void autoFillFromSearch(String rawQuery) {
            final classification = CustomerInputClassifier.classify(
              rawQuery,
              defaultIsd: defaultIsd,
            );

            switch (classification.type) {
              case CustomerInputType.phone:
                if (!isPhoneManuallyEdited) {
                  newPhoneCtrl.text = classification.detectedPhone ?? '';
                  if (classification.detectedIsd != null) {
                    selectedIsd = classification.detectedIsd!;
                  }
                }
                if (!isNameManuallyEdited) {
                  newNameCtrl.text = '';
                }
                if (!isEmailManuallyEdited) {
                  newEmailCtrl.text = '';
                }
                break;

              case CustomerInputType.email:
                if (!isEmailManuallyEdited) {
                  newEmailCtrl.text = classification.detectedEmail ?? '';
                }
                if (!isNameManuallyEdited) {
                  newNameCtrl.text = '';
                }
                if (!isPhoneManuallyEdited) {
                  newPhoneCtrl.text = '';
                }
                break;

              case CustomerInputType.name:
                if (!isNameManuallyEdited) {
                  newNameCtrl.text = classification.detectedName ?? '';
                }
                if (!isPhoneManuallyEdited) {
                  newPhoneCtrl.text = '';
                }
                if (!isEmailManuallyEdited) {
                  newEmailCtrl.text = '';
                }
                break;

              case CustomerInputType.empty:
                if (!isNameManuallyEdited) newNameCtrl.text = '';
                if (!isPhoneManuallyEdited) newPhoneCtrl.text = '';
                if (!isEmailManuallyEdited) newEmailCtrl.text = '';
                break;
            }
          }

          Future<void> doSearch(String query) async {
            if (query.isEmpty) {
              setModalState(() {
                searchResults = [];
                isSearching = false;
              });
              return;
            }
            setModalState(() => isSearching = true);
            String resolvedBizId = businessId;
            if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
              final res = await SalesRepository.instance
                  .resolveCurrentBusinessId();
              if (res != null && res.isNotEmpty) resolvedBizId = res;
            }
            final results = await SalesRepository.instance.searchCustomers(
              businessId: resolvedBizId,
              query: query,
              defaultIsd: defaultIsd,
            );
            if (ctx.mounted) {
              setModalState(() {
                searchResults = results;
                isSearching = false;
              });
            }
          }

          Future<void> doCreate() async {
            final name = newNameCtrl.text.trim();
            final localPhone = newPhoneCtrl.text.trim();
            final email = newEmailCtrl.text.trim();

            if (name.isEmpty) {
              setModalState(() => formError = 'Full Name is required');
              nameFocusNode.requestFocus();
              return;
            }

            String resolvedBizId = businessId;
            if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
              final res = await SalesRepository.instance
                  .resolveCurrentBusinessId();
              if (res != null && res.isNotEmpty) resolvedBizId = res;
            }

            String? phoneE164;
            if (localPhone.isNotEmpty) {
              phoneE164 = CustomerInputClassifier.normalizeToE164(
                localPhone,
                defaultIsd: selectedIsd,
              );
            }

            // Real-time duplicate check
            final duplicate = await SalesRepository.instance
                .findDuplicateCustomer(
                  businessId: resolvedBizId,
                  phoneE164: phoneE164,
                  email: email.isNotEmpty ? email : null,
                );

            if (duplicate != null) {
              if (ctx.mounted) {
                setModalState(() {
                  duplicateCustomer = duplicate;
                  formError = 'Customer already exists';
                });
              }
              return;
            }

            setModalState(() {
              isCreating = true;
              formError = null;
              duplicateCustomer = null;
            });

            final created = await SalesRepository.instance.createCustomer(
              businessId: resolvedBizId,
              name: name,
              phone: phoneE164,
              email: email.isNotEmpty ? email : null,
            );

            if (!ctx.mounted) return;

            if (created != null) {
              _updateState(() {
                _selectedCustomer = created.name;
                _selectedCustomerId = created.id;
                _customerPhone = created.phone;
              });
              _persistActiveSession();
              Navigator.pop(ctx);
              _showToast('Customer "${created.name}" attached to sale');
            } else {
              setModalState(() {
                isCreating = false;
                formError = 'Failed to create customer. Check your connection.';
              });
            }
          }

          Future<void> handleSearchSubmitted(String query) async {
            final q = query.trim();
            if (q.isEmpty) return; // Do not attach Walk-in on empty Enter
            debounceTimer?.cancel();

            String resolvedBizId = businessId;
            if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
              final res = await SalesRepository.instance
                  .resolveCurrentBusinessId();
              if (res != null && res.isNotEmpty) resolvedBizId = res;
            }

            List<Customer> candidates = searchResults;
            if (candidates.isEmpty || isSearching) {
              setModalState(() => isSearching = true);
              candidates = await SalesRepository.instance.searchCustomers(
                businessId: resolvedBizId,
                query: q,
                defaultIsd: defaultIsd,
              );
              if (ctx.mounted) {
                setModalState(() {
                  searchResults = candidates;
                  isSearching = false;
                });
              }
            }

            final classification = CustomerInputClassifier.classify(
              q,
              defaultIsd: defaultIsd,
            );
            Customer? exactMatch;

            if (classification.type == CustomerInputType.phone) {
              final cleanQ = CustomerInputClassifier.cleanDigits(q);
              final e164Q = classification.normalizedE164;
              for (final c in candidates) {
                if (c.phone == null || c.phone!.isEmpty) continue;
                final cClean = CustomerInputClassifier.cleanDigits(c.phone!);
                final cE164 = CustomerInputClassifier.normalizeToE164(
                  c.phone!,
                  defaultIsd: defaultIsd,
                );
                if (c.phone == q ||
                    (e164Q.isNotEmpty &&
                        (c.phone == e164Q || cE164 == e164Q)) ||
                    (cleanQ.length >= 7 &&
                        (cClean == cleanQ ||
                            cClean.endsWith(cleanQ) ||
                            cleanQ.endsWith(cClean)))) {
                  exactMatch = c;
                  break;
                }
              }
              if (exactMatch == null) {
                final dup = await SalesRepository.instance
                    .findDuplicateCustomer(
                      businessId: resolvedBizId,
                      phoneE164: e164Q.isNotEmpty ? e164Q : null,
                    );
                if (dup != null) exactMatch = dup;
              }
            } else if (classification.type == CustomerInputType.email ||
                q.contains('@')) {
              final emailLower = q.toLowerCase();
              for (final c in candidates) {
                if (c.email != null &&
                    c.email!.trim().toLowerCase() == emailLower) {
                  exactMatch = c;
                  break;
                }
              }
              if (exactMatch == null) {
                final dup = await SalesRepository.instance
                    .findDuplicateCustomer(
                      businessId: resolvedBizId,
                      email: emailLower,
                    );
                if (dup != null) exactMatch = dup;
              }
            } else {
              // Name match
              final nameLower = q.toLowerCase();
              for (final c in candidates) {
                if (c.name.trim().toLowerCase() == nameLower) {
                  exactMatch = c;
                  break;
                }
              }
            }

            // 1. If exact/strong matching customer exists:
            //    -> attach/select that customer
            if (exactMatch != null && ctx.mounted) {
              final match = exactMatch;
              _updateState(() {
                _selectedCustomer = match.name;
                _selectedCustomerId = match.id;
                _customerPhone = match.phone;
              });
              _persistActiveSession();
              Navigator.pop(ctx);
              _showToast('${match.name} attached to sale');
              return;
            }

            // 2. If no matching customer exists:
            //    -> automatically expand Create new customer
            //    -> infer what type of value was entered
            //    -> put it into the correct field
            //    -> focus the next missing required field
            if (ctx.mounted) {
              setModalState(() {
                showCreateForm = true;
                formError = null;
                duplicateCustomer = null;
                isNameManuallyEdited = false;
                isPhoneManuallyEdited = false;
                isEmailManuallyEdited = false;
                autoFillFromSearch(q);
              });

              final targetFocus = classification.type == CustomerInputType.name
                  ? phoneFocusNode
                  : nameFocusNode;

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) {
                  targetFocus.requestFocus();
                }
              });
            }
          }

          final hasExactMatch = searchResults.any((c) {
            final cleanSearch = CustomerInputClassifier.cleanDigits(
              searchCtrl.text,
            );
            final isEmail = searchCtrl.text.contains('@');
            if (isEmail && c.email != null) {
              return c.email!.toLowerCase() ==
                  searchCtrl.text.trim().toLowerCase();
            }
            if (cleanSearch.length >= 7 && c.phone != null) {
              return CustomerInputClassifier.cleanDigits(c.phone!) ==
                  cleanSearch;
            }
            return false;
          });

          return Focus(
            autofocus: false,
            onKeyEvent: (node, event) {
              if (event.logicalKey == LogicalKeyboardKey.alt ||
                  event.logicalKey == LogicalKeyboardKey.altLeft ||
                  event.logicalKey == LogicalKeyboardKey.altRight ||
                  event.logicalKey == LogicalKeyboardKey.control ||
                  event.logicalKey == LogicalKeyboardKey.controlLeft ||
                  event.logicalKey == LogicalKeyboardKey.controlRight ||
                  event.logicalKey == LogicalKeyboardKey.shift ||
                  event.logicalKey == LogicalKeyboardKey.shiftLeft ||
                  event.logicalKey == LogicalKeyboardKey.shiftRight ||
                  event.logicalKey == LogicalKeyboardKey.meta ||
                  event.logicalKey == LogicalKeyboardKey.metaLeft ||
                  event.logicalKey == LogicalKeyboardKey.metaRight) {
                return KeyEventResult.ignored;
              }
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                if (showCreateForm) {
                  setModalState(() {
                    showCreateForm = false;
                    formError = null;
                    duplicateCustomer = null;
                  });
                  searchFocusNode.requestFocus();
                  return KeyEventResult.handled;
                } else {
                  Navigator.pop(ctx);
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: const Color(0xFFFAF7F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFDFD4C5)),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 460,
                  maxHeight: 680,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title
                      Text(
                        'Attach Customer',
                        style: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Search field
                      TextField(
                        key: const Key('customer_search_field'),
                        controller: searchCtrl,
                        focusNode: searchFocusNode,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Search by name, phone or email...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 18,
                          ),
                          suffixIcon: isSearching
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                    ),
                                  ),
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFDFD4C5),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFDFD4C5),
                            ),
                          ),
                        ),
                        onChanged: (v) {
                          if (showCreateForm) {
                            autoFillFromSearch(v);
                          }
                          debounceTimer?.cancel();
                          debounceTimer = Timer(
                            const Duration(milliseconds: 200),
                            () {
                              doSearch(v.trim());
                            },
                          );
                          setModalState(() {});
                        },
                        onSubmitted: (query) {
                          handleSearchSubmitted(query);
                        },
                      ),
                      const SizedBox(height: 10),

                      // Results list
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            // Walk-in option (always visible)
                            _buildCustomerSearchTile(
                              key: const Key('walk_in_customer_tile'),
                              name: 'Walk-in Customer',
                              subtitle: 'No account attached',
                              isAttached:
                                  _selectedCustomerId == null &&
                                  (_selectedCustomer == null ||
                                      _selectedCustomer == 'Walk-in Customer'),
                              onTap: () {
                                _updateState(() {
                                  _selectedCustomer = 'Walk-in Customer';
                                  _selectedCustomerId = null;
                                  _customerPhone = null;
                                });
                                _persistActiveSession();
                                Navigator.pop(ctx);
                                _showToast('Walk-in sale');
                              },
                            ),

                            // Search is empty: display Recent Customers
                            if (searchCtrl.text.trim().isEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 12,
                                  top: 12,
                                  bottom: 6,
                                ),
                                child: Text(
                                  'Recent Customers',
                                  key: const Key('recent_customers_header'),
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF7A7268),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                              if (isLoadingRecent)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                )
                              else if (recentCustomers.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    'No saved customers found.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: const Color(0xFF8A8276),
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                )
                              else
                                for (final c in recentCustomers)
                                  _buildCustomerSearchTile(
                                    key: Key('customer_tile_${c.id}'),
                                    name: c.name,
                                    subtitle:
                                        c.phone != null && c.phone!.isNotEmpty
                                        ? (c.email != null &&
                                                  c.email!.isNotEmpty
                                              ? '${c.phone} • ${c.email}'
                                              : c.phone!)
                                        : (c.email ?? ''),
                                    isAttached: c.id == _selectedCustomerId,
                                    onTap: () {
                                      _updateState(() {
                                        _selectedCustomer = c.name;
                                        _selectedCustomerId = c.id;
                                        _customerPhone = c.phone;
                                      });
                                      _persistActiveSession();
                                      Navigator.pop(ctx);
                                      _showToast('${c.name} attached to sale');
                                    },
                                  ),

                              // Option to create new customer even when search is empty
                              InkWell(
                                key: const Key('create_new_customer_tile'),
                                onTap: () {
                                  setModalState(() {
                                    showCreateForm = !showCreateForm;
                                    if (showCreateForm) {
                                      autoFillFromSearch(searchCtrl.text);
                                    }
                                  });
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.person_add_alt_1_outlined,
                                        size: 16,
                                        color: Color(0xFFBA8A55),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Create new customer',
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFFBA8A55),
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        showCreateForm
                                            ? Icons.keyboard_arrow_up_rounded
                                            : Icons.keyboard_arrow_down_rounded,
                                        size: 16,
                                        color: const Color(0xFFBA8A55),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ] else ...[
                              // Search is active
                              if (isSearching)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                )
                              else if (searchResults.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    'No customers matching "${searchCtrl.text.trim()}".',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF8A8276),
                                    ),
                                  ),
                                )
                              else
                                for (final c in searchResults)
                                  _buildCustomerSearchTile(
                                    key: Key('customer_tile_${c.id}'),
                                    name: c.name,
                                    subtitle:
                                        c.phone != null && c.phone!.isNotEmpty
                                        ? (c.email != null &&
                                                  c.email!.isNotEmpty
                                              ? '${c.phone} • ${c.email}'
                                              : c.phone!)
                                        : (c.email ?? ''),
                                    isAttached: c.id == _selectedCustomerId,
                                    onTap: () {
                                      _updateState(() {
                                        _selectedCustomer = c.name;
                                        _selectedCustomerId = c.id;
                                        _customerPhone = c.phone;
                                      });
                                      _persistActiveSession();
                                      Navigator.pop(ctx);
                                      _showToast('${c.name} attached to sale');
                                    },
                                  ),

                              // "Create new customer" option when not exact match
                              if (!isSearching && !hasExactMatch)
                                InkWell(
                                  key: const Key('create_new_customer_tile'),
                                  onTap: () {
                                    setModalState(() {
                                      showCreateForm = !showCreateForm;
                                      if (showCreateForm) {
                                        autoFillFromSearch(searchCtrl.text);
                                      }
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.person_add_alt_1_outlined,
                                          size: 16,
                                          color: Color(0xFFBA8A55),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Create new customer'
                                            '${searchCtrl.text.trim().isNotEmpty ? ' "${searchCtrl.text.trim()}"' : ''}',
                                            style: GoogleFonts.inter(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFFBA8A55),
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          showCreateForm
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons
                                                    .keyboard_arrow_down_rounded,
                                          size: 16,
                                          color: const Color(0xFFBA8A55),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],

                            // Inline create form
                            if (showCreateForm) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFE2D6C5),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TextField(
                                      key: const Key('customer_name_field'),
                                      controller: newNameCtrl,
                                      focusNode: nameFocusNode,
                                      textInputAction: TextInputAction.next,
                                      decoration: const InputDecoration(
                                        labelText: 'Full Name *',
                                        isDense: true,
                                      ),
                                      onChanged: (_) {
                                        isNameManuallyEdited = true;
                                        setModalState(() => formError = null);
                                      },
                                      onSubmitted: (_) {
                                        if (newNameCtrl.text
                                            .trim()
                                            .isNotEmpty) {
                                          if (newPhoneCtrl.text
                                                  .trim()
                                                  .isNotEmpty ||
                                              newEmailCtrl.text
                                                  .trim()
                                                  .isNotEmpty) {
                                            doCreate();
                                          } else {
                                            phoneFocusNode.requestFocus();
                                          }
                                        }
                                      },
                                    ),
                                    const SizedBox(height: 10),
                                    // ISD + phone
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        // ISD selector
                                        Container(
                                          height: 48,
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: const Color(0xFFCCC5BB),
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            color: const Color(0xFFFAF7F2),
                                          ),
                                          child: DropdownButtonHideUnderline(
                                            child: DropdownButton<String>(
                                              value: selectedIsd,
                                              isDense: true,
                                              style: GoogleFonts.inter(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w500,
                                                color: const Color(0xFF1E1C1A),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              items: CustomerInputClassifier
                                                  .isdCodes
                                                  .map(
                                                    (m) => DropdownMenuItem(
                                                      value: m['isd'],
                                                      child: Text(
                                                        '${m['isd']} ${m['code']}',
                                                        style:
                                                            GoogleFonts.inter(
                                                              fontSize: 12.5,
                                                            ),
                                                      ),
                                                    ),
                                                  )
                                                  .toList(),
                                              onChanged: (v) {
                                                if (v != null) {
                                                  setModalState(() {
                                                    selectedIsd = v;
                                                    formError = null;
                                                    duplicateCustomer = null;
                                                  });
                                                }
                                              },
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            key: const Key(
                                              'customer_phone_field',
                                            ),
                                            controller: newPhoneCtrl,
                                            focusNode: phoneFocusNode,
                                            keyboardType: TextInputType.phone,
                                            textInputAction:
                                                TextInputAction.next,
                                            decoration: const InputDecoration(
                                              labelText: 'Phone',
                                              isDense: true,
                                            ),
                                            onChanged: (_) {
                                              isPhoneManuallyEdited = true;
                                              setModalState(() {
                                                formError = null;
                                                duplicateCustomer = null;
                                              });
                                            },
                                            onSubmitted: (_) {
                                              if (newNameCtrl.text
                                                  .trim()
                                                  .isNotEmpty) {
                                                doCreate();
                                              } else {
                                                nameFocusNode.requestFocus();
                                              }
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    TextField(
                                      key: const Key('customer_email_field'),
                                      controller: newEmailCtrl,
                                      focusNode: emailFocusNode,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.done,
                                      decoration: const InputDecoration(
                                        labelText: 'Email',
                                        isDense: true,
                                      ),
                                      onChanged: (_) {
                                        isEmailManuallyEdited = true;
                                        setModalState(() {
                                          formError = null;
                                          duplicateCustomer = null;
                                        });
                                      },
                                      onSubmitted: (_) {
                                        if (newNameCtrl.text
                                            .trim()
                                            .isNotEmpty) {
                                          doCreate();
                                        } else {
                                          nameFocusNode.requestFocus();
                                        }
                                      },
                                    ),
                                    if (duplicateCustomer != null) ...[
                                      const SizedBox(height: 10),
                                      Container(
                                        key: const Key(
                                          'customer_duplicate_alert',
                                        ),
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFF59E0B),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(
                                                  Icons.warning_amber_rounded,
                                                  size: 16,
                                                  color: Color(0xFFB45309),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    'Customer already exists',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: const Color(
                                                        0xFF92400E,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${duplicateCustomer!.name} (${duplicateCustomer!.phone ?? duplicateCustomer!.email ?? ""})',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: const Color(0xFF1E1C1A),
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            SizedBox(
                                              width: double.infinity,
                                              child: ElevatedButton(
                                                key: const Key(
                                                  'attach_duplicate_customer_button',
                                                ),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(
                                                    0xFFB45309,
                                                  ),
                                                  foregroundColor: Colors.white,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 8,
                                                      ),
                                                ),
                                                onPressed: () {
                                                  _updateState(() {
                                                    _selectedCustomer =
                                                        duplicateCustomer!.name;
                                                    _selectedCustomerId =
                                                        duplicateCustomer!.id;
                                                    _customerPhone =
                                                        duplicateCustomer!
                                                            .phone;
                                                  });
                                                  _persistActiveSession();
                                                  Navigator.pop(ctx);
                                                  _showToast(
                                                    '${duplicateCustomer!.name} attached to sale',
                                                  );
                                                },
                                                child: Text(
                                                  'Attach Existing Customer',
                                                  style: GoogleFonts.inter(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ] else if (formError != null) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        formError!,
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: const Color(0xFFDC2626),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    // Create & Attach button — disabled until a valid name is entered
                                    Builder(
                                      builder: (context) {
                                        final canCreate =
                                            !isCreating &&
                                            newNameCtrl.text.trim().isNotEmpty;
                                        return SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton(
                                            key: const Key(
                                              'create_and_attach_customer_button',
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF1E1C1A,
                                              ),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 10,
                                                  ),
                                            ),
                                            onPressed: canCreate
                                                ? doCreate
                                                : null,
                                            child: isCreating
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          color: Colors.white,
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : Text(
                                                    'Create & Attach',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: const Color(0xFF635A4F),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
      ),
    ).then((_) {
      listenerCleanup?.call();
    });
  }
}
