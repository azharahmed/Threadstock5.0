// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_automation_view.dart';

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({
    required this.color,
    this.dashHeight = 4,
    this.dashSpace = 3,
  });

  final Color color;
  final double dashHeight;
  final double dashSpace;

  @override
  void paint(Canvas canvas, Size size) {
    double startY = 0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width
      ..style = PaintingStyle.stroke;

    final x = size.width / 2;
    while (startY < size.height) {
      canvas.drawLine(Offset(x, startY), Offset(x, startY + dashHeight), paint);
      startY += dashHeight + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.dashHeight != dashHeight ||
        oldDelegate.dashSpace != dashSpace;
  }
}

class _PreviewContextDialog extends StatefulWidget {
  const _PreviewContextDialog({
    required this.ruleName,
    required this.initialLocationId,
    required this.availableLocations,
  });

  final String ruleName;
  final String initialLocationId;
  final List<AutomationTenantEntity> availableLocations;

  @override
  State<_PreviewContextDialog> createState() => _PreviewContextDialogState();
}

class _PreviewContextDialogState extends State<_PreviewContextDialog> {
  late final TextEditingController _availableQtyController;
  late final TextEditingController _locationIdController;
  late final TextEditingController _extraJsonController;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _availableQtyController = TextEditingController();
    _locationIdController = TextEditingController(
      text: widget.initialLocationId,
    );
    _extraJsonController = TextEditingController(text: '{}');
  }

  @override
  void dispose() {
    _availableQtyController.dispose();
    _locationIdController.dispose();
    _extraJsonController.dispose();
    super.dispose();
  }

  void _submit() {
    final result = <String, dynamic>{};

    final qtyRaw = _availableQtyController.text.trim();
    if (qtyRaw.isNotEmpty) {
      final parsedInt = int.tryParse(qtyRaw);
      final parsedNum = parsedInt ?? num.tryParse(qtyRaw);
      if (parsedNum == null) {
        setState(() {
          _validationError =
              'Simulated available_qty must be a valid number (or leave blank).';
        });
        return;
      }
      result['available_qty'] = parsedNum;
    }

    final locRaw = _locationIdController.text.trim();
    if (locRaw.isNotEmpty) {
      if (!CurrentBusinessService.isValidUuid(locRaw)) {
        setState(() {
          _validationError =
              'Simulated location_id must be a valid UUID (or leave blank).';
        });
        return;
      }
      result['location_id'] = locRaw;
    }

    final extraRaw = _extraJsonController.text.trim();
    if (extraRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(extraRaw);
        if (decoded is! Map) {
          setState(() {
            _validationError = 'Extra simulated context must be a JSON object.';
          });
          return;
        }
        result.addAll(Map<String, dynamic>.from(decoded));
      } catch (_) {
        setState(() {
          _validationError = 'Invalid JSON in extra simulated context.';
        });
        return;
      }
    }

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(
        'Simulated Preview Inputs (Dry Run)',
        style: GoogleFonts.inter(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF181513),
        ),
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Supply explicit simulated values for "${widget.ruleName}". Live inventory and forecast values are never invented automatically.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF5A5248),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('preview_available_qty_input'),
                controller: _availableQtyController,
                keyboardType: TextInputType.number,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Simulated available_qty (optional)',
                  hintText: 'e.g. 2',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('preview_location_id_input'),
                controller: _locationIdController,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Simulated location_id UUID (optional)',
                  hintText: 'Leave blank or enter scoped location UUID',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              if (widget.availableLocations.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.availableLocations
                      .map(
                        (loc) => ActionChip(
                          label: Text(
                            loc.name,
                            style: GoogleFonts.inter(fontSize: 11.5),
                          ),
                          onPressed: () {
                            setState(() {
                              _locationIdController.text = loc.id;
                              _validationError = null;
                            });
                          },
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const Key('preview_extra_context_input'),
                controller: _extraJsonController,
                maxLines: 3,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Additional Simulated Context (JSON object)',
                  hintText: '{}',
                  errorText: _validationError,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('preview_confirm_button'),
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF181513),
            foregroundColor: Colors.white,
          ),
          child: const Text('Run Preview'),
        ),
      ],
    );
  }
}
