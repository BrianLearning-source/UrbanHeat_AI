import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _pdfChannel = MethodChannel('urbanheat/pdf_saver');

/// Saves [bytes] as [fileName] in the system temp directory on non-web
/// platforms. On Android, saves to Download/UrbanHeat through MediaStore.
Future<String> downloadPdfBytes(Uint8List bytes, String fileName) async {
  if (Platform.isAndroid) {
    final path = await _pdfChannel.invokeMethod<String>('savePdf', {
      'bytes': bytes,
      'fileName': fileName,
    });
    if (path == null || path.isEmpty) {
      throw StateError('Cannot save PDF to Download/UrbanHeat.');
    }
    return path;
  }
  final file = File('${Directory.systemTemp.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
