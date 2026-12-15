import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;

/// A camera photo that has been made upright and is ready for editing.
class PreparedPolaroid {
  const PreparedPolaroid({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;

  ui.Size get size => ui.Size(width.toDouble(), height.toDouble());
}

/// A caption typeface the user can pick in the editor.
class PolaroidCaptionFont {
  const PolaroidCaptionFont(
    this.id,
    this.label, {
    this.family,
    this.variableWeight = false,
  });

  final String id;
  final String label;
  final String? family;

  /// Caveat ships as a variable font, so its weight is selected through a
  /// variation instead of a separate bold file.
  final bool variableWeight;
}

/// Fonts bundled with the app, plus two platform families that are always
/// available. Comic Neue and Caveat are the casual, hand-written options.
const List<PolaroidCaptionFont> polaroidCaptionFonts = [
  PolaroidCaptionFont('classic', 'Classic'),
  PolaroidCaptionFont('comic', 'Comic', family: 'ComicNeue'),
  PolaroidCaptionFont(
    'script',
    'Script',
    family: 'Caveat',
    variableWeight: true,
  ),
  PolaroidCaptionFont('serif', 'Serif', family: 'serif'),
  PolaroidCaptionFont('type', 'Type', family: 'monospace'),
];

PolaroidCaptionFont polaroidCaptionFontById(String id) {
  for (final font in polaroidCaptionFonts) {
    if (font.id == id) return font;
  }
  return polaroidCaptionFonts.first;
}

/// Caption ink colours, ordered light to bright.
const List<int> polaroidCaptionColors = [
  0xFFFFFFFF,
  0xFF15151C,
  0xFFFFF1D6,
  0xFFFFD166,
  0xFFFF8FB1,
  0xFFFF6F61,
  0xFF74C0FC,
  0xFF9BE564,
];

/// Smallest and largest white border, as a fraction of the photo's short edge.
/// Each side is controlled independently, so any side can be removed or made
/// much thicker than the others.
const double polaroidMinBorderScale = 0;
const double polaroidMaxBorderScale = .35;
const double polaroidDefaultBorderScale = .045;

/// The classic Polaroid look: equal top/left/right, with a tall bottom edge.
const double polaroidDefaultBottomBorderScale = .225;

/// Width of one side of the white frame, in the same pixels as [shortestSide].
double polaroidFrameWidth(double shortestSide, double borderScale) {
  final scale = borderScale.clamp(
    polaroidMinBorderScale,
    polaroidMaxBorderScale,
  );
  return shortestSide * scale;
}

/// The editable parts of a Polaroid.
class PolaroidEdit {
  const PolaroidEdit({
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.vignette = 0,
    this.borderLeftScale = polaroidDefaultBorderScale,
    this.borderTopScale = polaroidDefaultBorderScale,
    this.borderRightScale = polaroidDefaultBorderScale,
    this.borderBottomScale = polaroidDefaultBottomBorderScale,
    this.caption = '',
    this.captionX = .5,
    this.captionY = .9,
    this.captionScale = .075,
    this.captionFont = 'classic',
    this.captionColor = 0xFF15151C,
    this.captionBold = true,
  });

  /// Range: -0.5 to 0.5, where 0 is unchanged.
  final double brightness;

  /// Range: 0.5 to 1.6, where 1 is unchanged.
  final double contrast;

  /// Range: 0 to 2, where 1 is unchanged.
  final double saturation;

  /// Range: 0 to 1, where 0 is no vignette.
  final double vignette;

  /// White border width on each side, relative to the photo's shortest side.
  /// Every edge can be sized independently.
  final double borderLeftScale;
  final double borderTopScale;
  final double borderRightScale;
  final double borderBottomScale;

  final String caption;

  /// Caption centre within the whole Polaroid, normalized from 0 to 1.
  /// Values outside the photo area therefore land on the white border.
  final double captionX;
  final double captionY;

  /// Caption font size relative to the photo width.
  final double captionScale;

  final String captionFont;
  final int captionColor;
  final bool captionBold;

  bool get hasColorChanges =>
      brightness != 0 || contrast != 1 || saturation != 1;

  bool get hasCaption => caption.trim().isNotEmpty;
}

/// Creates Polaroid-style photos and saves them to the device gallery.
class PolaroidCameraService {
  const PolaroidCameraService();

  /// The largest edge kept while the photo is being edited.
  static const int _maxEditEdge = 2400;

  /// The largest edge of the saved photo, in pixels.
  static const int _maxSavedEdge = 2400;

  /// Makes a camera capture upright and reasonably sized before the editor
  /// opens. Keeping this step in one place means crops, previews and captions
  /// all use the same orientation and aspect ratio.
  PreparedPolaroid preparePhoto(Uint8List sourceBytes) {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const PolaroidException('That photo could not be read.');
    }

    var photo = img.bakeOrientation(decoded);
    photo = _resizeToMaxEdge(photo, _maxEditEdge);
    return PreparedPolaroid(
      bytes: Uint8List.fromList(img.encodeJpg(photo, quality: 96)),
      width: photo.width,
      height: photo.height,
    );
  }

  /// Builds a white Polaroid frame around [sourceBytes].
  ///
  /// Each of the four edges is sized independently. The frame always follows
  /// the photo's own aspect ratio, so cropping changes the frame's proportions
  /// instead of stretching the photo.
  Future<Uint8List> buildPolaroid(
    Uint8List sourceBytes, {
    PolaroidEdit edit = const PolaroidEdit(),
  }) async {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const PolaroidException('That photo could not be read.');
    }

    var photo = img.bakeOrientation(decoded);
    photo = _resizeToMaxEdge(photo, _maxSavedEdge);

    if (edit.hasColorChanges) {
      photo = img.adjustColor(
        photo,
        brightness: (1 + edit.brightness).clamp(.25, 2).toDouble(),
        contrast: edit.contrast.clamp(.5, 1.6).toDouble(),
        saturation: edit.saturation.clamp(0, 2).toDouble(),
      );
    }

    if (edit.vignette > 0) {
      photo = img.vignette(
        photo,
        start: .35,
        end: 1,
        amount: edit.vignette.clamp(0, 1).toDouble(),
      );
    }

    return _frameAndCaption(photo, edit);
  }

  /// Builds the Polaroid and writes it to the phone gallery.
  ///
  /// Returns the finished bytes so callers can show a preview.
  Future<Uint8List> savePolaroid(
    Uint8List sourceBytes, {
    PolaroidEdit edit = const PolaroidEdit(),
  }) async {
    final polaroid = await buildPolaroid(sourceBytes, edit: edit);
    final stamp = DateTime.now();
    final name =
        'orbit_polaroid_'
        '${stamp.year}${_two(stamp.month)}${_two(stamp.day)}_'
        '${_two(stamp.hour)}${_two(stamp.minute)}${_two(stamp.second)}';

    try {
      await Gal.putImageBytes(polaroid, name: name);
    } on GalException catch (error) {
      throw PolaroidException(_saveMessage(error));
    }
    return polaroid;
  }

  Future<Uint8List> _frameAndCaption(img.Image photo, PolaroidEdit edit) async {
    final shortestSide = math.min<int>(photo.width, photo.height).toDouble();
    final left = _borderPixels(shortestSide, edit.borderLeftScale);
    final top = _borderPixels(shortestSide, edit.borderTopScale);
    final right = _borderPixels(shortestSide, edit.borderRightScale);
    final bottom = _borderPixels(shortestSide, edit.borderBottomScale);
    final width = photo.width + left + right;
    final height = photo.height + top + bottom;

    final encoded = img.encodePng(photo);
    final codec = await ui.instantiateImageCodec(encoded);
    final frameInfo = await codec.getNextFrame();
    final photoImage = frameInfo.image;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    canvas.drawImage(
      photoImage,
      ui.Offset(left.toDouble(), top.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );

    if (edit.hasCaption) {
      _paintCaption(canvas, photo, left, top, right, bottom, edit);
    }

    final picture = recorder.endRecording();
    final rendered = await picture.toImage(width, height);
    final bytes = await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);

    photoImage.dispose();
    picture.dispose();
    rendered.dispose();

    if (bytes == null) {
      throw const PolaroidException('This Polaroid could not be saved.');
    }

    final output = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: bytes.buffer,
      bytesOffset: bytes.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    return Uint8List.fromList(img.encodeJpg(output, quality: 92));
  }

  void _paintCaption(
    ui.Canvas canvas,
    img.Image photo,
    int left,
    int top,
    int right,
    int bottom,
    PolaroidEdit edit,
  ) {
    final width = photo.width + left + right;
    final height = photo.height + top + bottom;
    final fontSize = math.min(
      math.max(14.0, photo.width * edit.captionScale),
      height * .2,
    );
    final painter = TextPainter(
      text: TextSpan(
        text: edit.caption.trim(),
        style: polaroidCaptionStyle(
          fontSize,
          fontId: edit.captionFont,
          color: edit.captionColor,
          bold: edit.captionBold,
        ),
      ),
      textAlign: ui.TextAlign.center,
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: width * .82);

    final centerX = edit.captionX.clamp(0, 1) * width;
    final centerY = edit.captionY.clamp(0, 1) * height;
    final captionLeft = (centerX - painter.width / 2)
        .clamp(0.0, math.max(0.0, width - painter.width))
        .toDouble();
    final captionTop = (centerY - painter.height / 2)
        .clamp(0.0, math.max(0.0, height - painter.height))
        .toDouble();

    painter.paint(canvas, ui.Offset(captionLeft, captionTop));
  }

  int _borderPixels(double shortestSide, double scale) {
    final clamped = scale.clamp(polaroidMinBorderScale, polaroidMaxBorderScale);
    if (clamped <= 0) return 0;
    return math.max(1, (shortestSide * clamped).round());
  }

  img.Image _resizeToMaxEdge(img.Image photo, int maxEdge) {
    final longestEdge = math.max(photo.width, photo.height);
    if (longestEdge <= maxEdge) return photo;

    final scale = maxEdge / longestEdge;
    return img.copyResize(
      photo,
      width: math.max(1, (photo.width * scale).round()),
      height: math.max(1, (photo.height * scale).round()),
      interpolation: img.Interpolation.linear,
    );
  }

  String _saveMessage(GalException error) {
    switch (error.type) {
      case GalExceptionType.permissionDenied:
        return 'Gallery access was denied. Allow it in your phone settings and try again.';
      case GalExceptionType.notEnoughSpace:
        return 'There is not enough space to save this Polaroid.';
      case GalExceptionType.notSupportedFormat:
      case GalExceptionType.unexpected:
        return 'This Polaroid could not be saved to your gallery.';
    }
  }

  String _two(int value) => value.toString().padLeft(2, '0');
}

/// The drawn caption style used by both the live preview and the saved image.
TextStyle polaroidCaptionStyle(
  double fontSize, {
  String fontId = 'classic',
  int color = 0xFF15151C,
  bool bold = true,
}) {
  final font = polaroidCaptionFontById(fontId);

  return TextStyle(
    color: ui.Color(color),
    fontFamily: font.family,
    fontSize: fontSize,
    fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
    fontVariations: font.variableWeight
        ? [ui.FontVariation('wght', bold ? 700 : 400)]
        : null,
    height: 1.12,
  );
}

class PolaroidException implements Exception {
  const PolaroidException(this.message);

  final String message;

  @override
  String toString() => message;
}
