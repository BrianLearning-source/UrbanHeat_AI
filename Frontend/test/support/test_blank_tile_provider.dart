import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';

class TestBlankTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(TileCoordinates coordinates, TileLayer options) =>
      _BlankImageProvider();
}

const String testBlankTileUrlTemplate =
    'https://test.invalid/tiles/{z}/{x}/{y}.png';

class _BlankImageProvider extends ImageProvider<_BlankImageProvider> {
  static ui.Image? _image;
  static Future<ui.Image>? _pending;

  @override
  Future<_BlankImageProvider> obtainKey(ImageConfiguration configuration) async => this;

  @override
  ImageStreamCompleter loadImage(_BlankImageProvider key, ImageDecoderCallback decode) {
    return OneFrameImageStreamCompleter(_load());
  }

  static Future<ImageInfo> _load() async {
    _image ??= await (_pending ??= _create());
    return ImageInfo(image: _image!, scale: 1);
  }

  static Future<ui.Image> _create() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 1, 1), ui.Paint()..color = const ui.Color(0x00000000));
    final picture = recorder.endRecording();
    final image = await picture.toImage(1, 1);
    picture.dispose();
    return image;
  }
}
