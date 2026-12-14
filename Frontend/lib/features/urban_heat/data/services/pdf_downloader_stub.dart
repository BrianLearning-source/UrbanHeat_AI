import 'dart:io';
import 'dart:typed_data';

/// Saves [bytes] as [fileName] in the system temp directory on non-web platforms.
Future<String> downloadPdfBytes(Uint8List bytes, String fileName) async {
  final file = File('${Directory.systemTemp.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
