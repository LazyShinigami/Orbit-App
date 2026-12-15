import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../services/orbit_widget_bridge.dart';
import '../services/orbit_widget_sync_service.dart';
import '../services/polaroid_camera_service.dart';
import '../services/polaroid_gallery_service.dart';
import '../theme/app_theme.dart';

enum _EditorMode { crop, frame, adjust, caption }

/// Lets the user crop, frame, tone and caption a photo before the Polaroid is
/// generated around it.
class PolaroidEditorScreen extends StatefulWidget {
  const PolaroidEditorScreen({super.key, required this.photo});

  final PreparedPolaroid photo;

  @override
  State<PolaroidEditorScreen> createState() => _PolaroidEditorScreenState();
}

class _PolaroidEditorScreenState extends State<PolaroidEditorScreen> {
  final PolaroidCameraService _polaroid = const PolaroidCameraService();
  final CropController _cropController = CropController();
  final TextEditingController _captionController = TextEditingController();
  final FocusNode _captionFocusNode = FocusNode();

  late Uint8List _photoBytes;
  late Size _photoSize;
  late final Uint8List _originalBytes;
  late final Size _originalSize;

  _EditorMode _mode = _EditorMode.frame;
  double _brightness = 0;
  double _contrast = 1;
  double _saturation = 1;
  double _vignette = 0;
  double _borderLeft = polaroidDefaultBorderScale;
  double _borderTop = polaroidDefaultBorderScale;
  double _borderRight = polaroidDefaultBorderScale;
  double _borderBottom = polaroidDefaultBottomBorderScale;
  double _captionScale = .075;
  Offset _captionCenter = const Offset(.5, .9);
  String _captionFontId = 'classic';
  int _captionColor = 0xFF15151C;
  bool _captionBold = true;
  bool _usingCroppedPhoto = false;
  bool _cropReady = false;
  bool _cropping = false;
  bool _saving = false;

  String get _captionText => _captionController.text.trim();

  @override
  void initState() {
    super.initState();
    _photoBytes = widget.photo.bytes;
    _photoSize = widget.photo.size;
    _originalBytes = widget.photo.bytes;
    _originalSize = widget.photo.size;
    _captionController.addListener(_onCaptionChanged);
  }

  @override
  void dispose() {
    _captionController
      ..removeListener(_onCaptionChanged)
      ..dispose();
    _captionFocusNode.dispose();
    super.dispose();
  }

  void _onCaptionChanged() {
    if (mounted) setState(() {});
  }

  void _setMode(_EditorMode mode) {
    if (_saving || _cropping || _mode == mode) return;
    if (mode != _EditorMode.caption) _captionFocusNode.unfocus();
    setState(() {
      if (mode == _EditorMode.crop) _cropReady = false;
      _mode = mode;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving && !_cropping,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: AppTheme.ink,
          leading: IconButton(
            onPressed: _saving || _cropping
                ? null
                : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Discard',
          ),
          title: const Text(
            'EDIT POLAROID',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
            ),
          ),
          centerTitle: true,
          actions: [
            TextButton(
              onPressed: _saving || _cropping ? null : _save,
              child: Text(
                _saving ? 'SAVING' : 'SAVE',
                style: const TextStyle(
                  color: AppTheme.teal,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final panelMax = math.max(
                110.0,
                math.min(286.0, constraints.maxHeight * .42),
              );
              return Stack(
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                          child: _preview(),
                        ),
                      ),
                      _modeSwitcher(),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: panelMax),
                        child: _modePanel(),
                      ),
                    ],
                  ),
                  if (_saving) _savingOverlay(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _preview() {
    if (_mode == _EditorMode.crop) return _cropPreview();
    return _editedPreview();
  }

  Widget _cropPreview() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Crop(
          image: _photoBytes,
          controller: _cropController,
          onCropped: _onCropped,
          baseColor: Colors.black,
          maskColor: Colors.black.withValues(alpha: .62),
          radius: 4,
          cornerDotBuilder: (size, alignment) =>
              const DotControl(color: AppTheme.teal, padding: 7),
          progressIndicator: const Center(
            child: CircularProgressIndicator(color: AppTheme.teal),
          ),
          onStatusChanged: (status) {
            if (!mounted) return;
            if (status == CropStatus.ready) {
              setState(() => _cropReady = true);
            } else if (status == CropStatus.cropping && !_cropping) {
              setState(() => _cropping = true);
            }
          },
        ),
        if (_cropping)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x99000000),
              child: Center(
                child: CircularProgressIndicator(color: AppTheme.teal),
              ),
            ),
          ),
      ],
    );
  }

  /// Shows the finished Polaroid proportions: white frame, photo, and the
  /// caption drawn on top of both.
  Widget _editedPreview() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = Size(constraints.maxWidth, constraints.maxHeight);
        final geometry = _geometryFor(_photoSize, bounds);
        if (geometry == null) return const SizedBox.shrink();

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fromRect(
              rect: geometry.fullRect,
              child: ColoredBox(
                color: Colors.white,
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      rect: geometry.photoRectInFrame,
                      child: _photoPreview(),
                    ),
                  ],
                ),
              ),
            ),
            if (_captionText.isNotEmpty) _captionOverlay(geometry),
          ],
        );
      },
    );
  }

  Widget _photoPreview() {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColorFiltered(
            colorFilter: ColorFilter.matrix(_colorMatrix),
            child: Image.memory(
              _photoBytes,
              fit: BoxFit.fill,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (_vignette > .001)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: .9,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: _vignette * .82),
                    ],
                    stops: const [.28, 1],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _captionOverlay(_PolaroidGeometry geometry) {
    final text = _captionText;
    final full = geometry.fullRect;
    final photo = geometry.photoRect;
    if (text.isEmpty || full.isEmpty || photo.isEmpty) {
      return const SizedBox.shrink();
    }

    final fontSize = math.min(
      math.max(12.0, photo.width * _captionScale),
      full.height * .2,
    );
    final style = polaroidCaptionStyle(
      fontSize,
      fontId: _captionFontId,
      color: _captionColor,
      bold: _captionBold,
    );
    final maxWidth = full.width * .82;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      textDirection: Directionality.of(context),
    )..layout(maxWidth: maxWidth);

    // Use the same width for measuring and for the live text box so long
    // captions wrap identically and no letters get clipped.
    final boxWidth = maxWidth;
    final boxHeight = painter.height;
    final halfX = math.min(.5, boxWidth / 2 / full.width);
    final halfY = math.min(.5, boxHeight / 2 / full.height);
    final center = Offset(
      _captionCenter.dx.clamp(halfX, 1 - halfX).toDouble(),
      _captionCenter.dy.clamp(halfY, 1 - halfY).toDouble(),
    );
    final left = full.left + center.dx * full.width - boxWidth / 2;
    final top = full.top + center.dy * full.height - boxHeight / 2;

    return Positioned(
      left: left,
      top: top,
      width: boxWidth,
      height: boxHeight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _mode == _EditorMode.caption
            ? () => _captionFocusNode.requestFocus()
            : null,
        onPanUpdate: (details) {
          setState(() {
            _captionCenter = Offset(
              (_captionCenter.dx + details.delta.dx / full.width)
                  .clamp(halfX, 1 - halfX)
                  .toDouble(),
              (_captionCenter.dy + details.delta.dy / full.height)
                  .clamp(halfY, 1 - halfY)
                  .toDouble(),
            );
          });
        },
        child: RichText(
          text: TextSpan(text: text, style: style),
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          softWrap: true,
        ),
      ),
    );
  }

  Widget _modeSwitcher() {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.line)),
      ),
      child: Row(
        children: [
          _modeTab(_EditorMode.crop, Icons.crop_rotate_rounded, 'CROP'),
          _modeTab(_EditorMode.frame, Icons.photo_size_select_large, 'FRAME'),
          _modeTab(_EditorMode.adjust, Icons.tune_rounded, 'ADJUST'),
          _modeTab(_EditorMode.caption, Icons.text_fields_rounded, 'CAPTION'),
        ],
      ),
    );
  }

  Widget _modeTab(_EditorMode mode, IconData icon, String label) {
    final selected = _mode == mode;
    return Expanded(
      child: InkWell(
        onTap: _saving || _cropping ? null : () => _setMode(mode),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 21,
                color: selected ? AppTheme.teal : AppTheme.muted,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppTheme.teal : AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modePanel() {
    return switch (_mode) {
      _EditorMode.crop => _cropPanel(),
      _EditorMode.frame => _framePanel(),
      _EditorMode.adjust => _adjustPanel(),
      _EditorMode.caption => _captionPanel(),
    };
  }

  Widget _cropPanel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.open_with_rounded,
                size: 16,
                color: AppTheme.muted,
              ),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'Drag the crop corners. The white frame will follow the '
                  'cropped photo.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
              ),
              if (_usingCroppedPhoto)
                TextButton(
                  onPressed: _saving ? null : _resetCrop,
                  child: const Text('ORIGINAL'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: _cropping || _saving || !_cropReady
                  ? null
                  : _applyCrop,
              icon: const Icon(Icons.crop_rounded),
              label: const Text('USE THIS CROP'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _framePanel() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Each edge is controlled separately. Drag any side from none '
                  'to a wide white margin.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10,
                    height: 1.3,
                  ),
                ),
              ),
              TextButton(
                onPressed: _saving ? null : _resetBorders,
                child: const Text('RESET'),
              ),
            ],
          ),
          _borderSlider(
            label: 'LEFT',
            value: _borderLeft,
            onChanged: (value) => setState(() => _borderLeft = value),
          ),
          _borderSlider(
            label: 'TOP',
            value: _borderTop,
            onChanged: (value) => setState(() => _borderTop = value),
          ),
          _borderSlider(
            label: 'RIGHT',
            value: _borderRight,
            onChanged: (value) => setState(() => _borderRight = value),
          ),
          _borderSlider(
            label: 'BOTTOM',
            value: _borderBottom,
            onChanged: (value) => setState(() => _borderBottom = value),
          ),
        ],
      ),
    );
  }

  Widget _borderSlider({
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
  }) {
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: .7,
              ),
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(
                polaroidMinBorderScale,
                polaroidMaxBorderScale,
              ),
              min: polaroidMinBorderScale,
              max: polaroidMaxBorderScale,
              activeColor: AppTheme.teal,
              inactiveColor: AppTheme.line,
              onChanged: _saving ? null : onChanged,
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              '${(value * 100).toStringAsFixed(1)}%',
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _resetBorders() {
    setState(() {
      _borderLeft = polaroidDefaultBorderScale;
      _borderTop = polaroidDefaultBorderScale;
      _borderRight = polaroidDefaultBorderScale;
      _borderBottom = polaroidDefaultBottomBorderScale;
    });
  }

  Widget _adjustPanel() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _adjustSlider(
            label: 'BRIGHTNESS',
            value: _brightness,
            min: -.35,
            max: .35,
            display: _signedPercent(_brightness / .35),
            onChanged: (value) => setState(() => _brightness = value),
          ),
          _adjustSlider(
            label: 'CONTRAST',
            value: _contrast,
            min: .6,
            max: 1.5,
            display: '${((_contrast - 1) * 100).round()}%',
            onChanged: (value) => setState(() => _contrast = value),
          ),
          _adjustSlider(
            label: 'SATURATION',
            value: _saturation,
            min: 0,
            max: 1.8,
            display: '${((_saturation - 1) * 100).round()}%',
            onChanged: (value) => setState(() => _saturation = value),
          ),
          _adjustSlider(
            label: 'VIGNETTE',
            value: _vignette,
            min: 0,
            max: .9,
            display: '${(_vignette / .9 * 100).round()}%',
            onChanged: (value) => setState(() => _vignette = value),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _saving ? null : _resetAdjustments,
              child: const Text('RESET'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _adjustSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return SizedBox(
      height: 43,
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: .7,
              ),
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: min,
              max: max,
              activeColor: AppTheme.teal,
              inactiveColor: AppTheme.line,
              onChanged: _saving ? null : onChanged,
            ),
          ),
          SizedBox(
            width: 37,
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _captionPanel() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'CAPTION ON THE POLAROID',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                ),
              ),
              const Spacer(),
              if (_captionText.isNotEmpty)
                TextButton(
                  onPressed: _saving ? null : _clearCaption,
                  child: const Text('CLEAR'),
                ),
            ],
          ),
          TextField(
            controller: _captionController,
            focusNode: _captionFocusNode,
            enabled: !_saving,
            minLines: 1,
            maxLines: 2,
            maxLength: 140,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(color: AppTheme.ink, fontSize: 13),
            decoration: const InputDecoration(
              hintText: 'Write something on the photo or border…',
              counterText: '',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
            ),
          ),
          const SizedBox(height: 9),
          const Text(
            'FONT',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: .8,
            ),
          ),
          const SizedBox(height: 5),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final font in polaroidCaptionFonts)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      label: Text(
                        font.label,
                        style: TextStyle(
                          fontFamily: font.family,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      selected: _captionFontId == font.id,
                      showCheckmark: false,
                      selectedColor: AppTheme.teal,
                      backgroundColor: AppTheme.surfaceRaised,
                      side: const BorderSide(color: AppTheme.line),
                      labelStyle: TextStyle(
                        color: _captionFontId == font.id
                            ? const Color(0xFF171425)
                            : AppTheme.ink,
                      ),
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _captionFontId = font.id),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                'COLOUR',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final color in polaroidCaptionColors)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: _colorSwatch(color),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              ChoiceChip(
                label: const Text(
                  'BOLD',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .6,
                  ),
                ),
                selected: _captionBold,
                showCheckmark: false,
                selectedColor: AppTheme.teal,
                backgroundColor: AppTheme.surfaceRaised,
                side: const BorderSide(color: AppTheme.line),
                labelStyle: TextStyle(
                  color: _captionBold ? const Color(0xFF171425) : AppTheme.ink,
                ),
                onSelected: _saving
                    ? null
                    : (value) => setState(() => _captionBold = value),
              ),
              const SizedBox(width: 8),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _saving
                    ? null
                    : () => setState(
                        () => _captionScale = (_captionScale - .01)
                            .clamp(.04, .16)
                            .toDouble(),
                      ),
                icon: const Icon(Icons.text_decrease_rounded, size: 18),
                color: AppTheme.ink,
                tooltip: 'Smaller caption',
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _saving
                    ? null
                    : () => setState(
                        () => _captionScale = (_captionScale + .01)
                            .clamp(.04, .16)
                            .toDouble(),
                      ),
                icon: const Icon(Icons.text_increase_rounded, size: 18),
                color: AppTheme.ink,
                tooltip: 'Larger caption',
              ),
              const Spacer(),
              const Flexible(
                child: Text(
                  'Drag the caption anywhere, including the white border.',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 9,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _colorSwatch(int value) {
    final selected = _captionColor == value;
    final color = Color(value);
    return GestureDetector(
      onTap: _saving ? null : () => setState(() => _captionColor = value),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? AppTheme.teal : AppTheme.line,
            width: selected ? 2.5 : 1,
          ),
          boxShadow: selected
              ? const [BoxShadow(color: AppTheme.teal, blurRadius: 6)]
              : null,
        ),
      ),
    );
  }

  Widget _savingOverlay() {
    return const Positioned.fill(
      child: ColoredBox(
        color: Color(0xB3000000),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppTheme.teal),
              SizedBox(height: 16),
              Text(
                'Framing your Polaroid…',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 5),
              Text(
                'Crop, frame, colour and caption are being baked in.',
                style: TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _applyCrop() async {
    if (_cropping || _saving) return;
    _captionFocusNode.unfocus();
    setState(() => _cropping = true);
    _cropController.crop();
  }

  void _onCropped(CropResult result) {
    if (!mounted) return;

    if (result is CropSuccess) {
      final decoded = img.decodeImage(result.croppedImage);
      if (decoded == null) {
        setState(() => _cropping = false);
        _showMessage('That crop could not be applied. Try again.');
        return;
      }
      setState(() {
        _photoBytes = result.croppedImage;
        _photoSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
        _usingCroppedPhoto = true;
        _cropping = false;
        _mode = _EditorMode.frame;
      });
      return;
    }

    if (result is CropFailure) {
      setState(() => _cropping = false);
      _showMessage('That crop could not be applied. Try again.');
    }
  }

  void _resetCrop() {
    setState(() {
      _photoBytes = _originalBytes;
      _photoSize = _originalSize;
      _usingCroppedPhoto = false;
      _mode = _EditorMode.frame;
    });
  }

  void _resetAdjustments() {
    setState(() {
      _brightness = 0;
      _contrast = 1;
      _saturation = 1;
      _vignette = 0;
    });
  }

  void _clearCaption() {
    _captionController.clear();
    _captionFocusNode.unfocus();
  }

  Future<void> _save() async {
    if (_saving || _cropping) return;
    _captionFocusNode.unfocus();
    setState(() => _saving = true);

    try {
      final saved = await _polaroid.savePolaroid(
        _photoBytes,
        edit: PolaroidEdit(
          brightness: _brightness,
          contrast: _contrast,
          saturation: _saturation,
          vignette: _vignette,
          borderLeftScale: _borderLeft,
          borderTopScale: _borderTop,
          borderRightScale: _borderRight,
          borderBottomScale: _borderBottom,
          caption: _captionText,
          captionX: _captionCenter.dx,
          captionY: _captionCenter.dy,
          captionScale: _captionScale,
          captionFont: _captionFontId,
          captionColor: _captionColor,
          captionBold: _captionBold,
        ),
      );
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await PolaroidGalleryService().recordSaved(
            user.uid,
            saved,
            caption: _captionText,
          );
          await OrbitWidgetSyncService.syncPolaroid(user);
          await OrbitWidgetBridge.refresh();
        } catch (_) {
          // The gallery copy is a widget convenience; the saved Polaroid is
          // already in the phone gallery and must not be lost if it fails.
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on PolaroidException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('That Polaroid could not be saved. Please try again.');
    }
  }

  /// Fits the photo plus its white frame inside the preview area using the same
  /// proportions the service uses when it generates the saved image.
  _PolaroidGeometry? _geometryFor(Size photo, Size bounds) {
    if (photo.width <= 0 ||
        photo.height <= 0 ||
        bounds.width <= 0 ||
        bounds.height <= 0) {
      return null;
    }

    final ratio = photo.width / photo.height;
    final leftScale = _borderLeft.clamp(
      polaroidMinBorderScale,
      polaroidMaxBorderScale,
    );
    final topScale = _borderTop.clamp(
      polaroidMinBorderScale,
      polaroidMaxBorderScale,
    );
    final rightScale = _borderRight.clamp(
      polaroidMinBorderScale,
      polaroidMaxBorderScale,
    );
    final bottomScale = _borderBottom.clamp(
      polaroidMinBorderScale,
      polaroidMaxBorderScale,
    );

    // Every border is a fraction of the displayed photo's shortest side.
    final double maxPhotoHeight;
    if (ratio <= 1) {
      maxPhotoHeight = math.min(
        bounds.width / (ratio * (1 + leftScale + rightScale)),
        bounds.height / (1 + (topScale + bottomScale) * ratio),
      );
    } else {
      maxPhotoHeight = math.min(
        bounds.width / (ratio + leftScale + rightScale),
        bounds.height / (1 + topScale + bottomScale),
      );
    }
    if (!maxPhotoHeight.isFinite || maxPhotoHeight <= 0) return null;

    final photoHeight = maxPhotoHeight;
    final photoWidth = photoHeight * ratio;
    final shortestSide = math.min(photoWidth, photoHeight);
    final borderLeft = shortestSide * leftScale;
    final borderTop = shortestSide * topScale;
    final borderRight = shortestSide * rightScale;
    final borderBottom = shortestSide * bottomScale;
    final fullWidth = photoWidth + borderLeft + borderRight;
    final fullHeight = photoHeight + borderTop + borderBottom;
    final left = (bounds.width - fullWidth) / 2;
    final top = (bounds.height - fullHeight) / 2;

    return _PolaroidGeometry(
      fullRect: Rect.fromLTWH(left, top, fullWidth, fullHeight),
      photoRect: Rect.fromLTWH(
        left + borderLeft,
        top + borderTop,
        photoWidth,
        photoHeight,
      ),
      photoRectInFrame: Rect.fromLTWH(
        borderLeft,
        borderTop,
        photoWidth,
        photoHeight,
      ),
    );
  }

  List<double> get _colorMatrix {
    final contrast = _contrast;
    final saturation = _saturation;
    final offset = (1 - contrast) * 128 + _brightness * 255;
    const red = .2126;
    const green = .7152;
    const blue = .0722;
    final inverse = 1 - saturation;

    return [
      contrast * (red * inverse + saturation),
      contrast * (green * inverse),
      contrast * (blue * inverse),
      0,
      offset,
      contrast * (red * inverse),
      contrast * (green * inverse + saturation),
      contrast * (blue * inverse),
      0,
      offset,
      contrast * (red * inverse),
      contrast * (green * inverse),
      contrast * (blue * inverse + saturation),
      0,
      offset,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  String _signedPercent(double value) {
    final percent = (value * 100).round();
    return percent > 0 ? '+$percent%' : '$percent%';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PolaroidGeometry {
  const _PolaroidGeometry({
    required this.fullRect,
    required this.photoRect,
    required this.photoRectInFrame,
  });

  final Rect fullRect;
  final Rect photoRect;
  final Rect photoRectInFrame;
}
