import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class ApiConfig {
  const ApiConfig._();

  static const String androidEmulatorUrl = 'http://10.0.2.2:8000';
  static const String localhostUrl = 'http://127.0.0.1:8000';

  static String? _override;

  static void setBaseUrlForTesting(String value) => _override = value;

  static void clearOverride() => _override = null;

  static String get baseUrl {
    final configured = dotenv.env['URBANHEAT_API_BASE_URL']?.trim() ?? '';
    final value = configured.isNotEmpty
        ? configured
        : _override ??
            (kIsWeb || defaultTargetPlatform != TargetPlatform.android
                ? localhostUrl
                : androidEmulatorUrl);
    return value.replaceAll(RegExp(r'/+$'), '');
  }

  static Uri uri(String path) => Uri.parse('$baseUrl$path');
}
