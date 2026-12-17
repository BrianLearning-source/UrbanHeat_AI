import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/core/navigation/internal_route.dart';

void main() {
  test('accepts safe internal routes', () {
    expect(sanitizeInternalRoute('/urban-heat'), '/urban-heat');
    expect(sanitizeInternalRoute('/notifications?id=1'), '/notifications?id=1');
    expect(sanitizeInternalRoute('  /planning  '), '/planning');
  });

  test('rejects missing, blank, absolute, and external routes', () {
    expect(sanitizeInternalRoute(null), isNull);
    expect(sanitizeInternalRoute('   '), isNull);
    expect(sanitizeInternalRoute('https://example.com'), isNull);
    expect(sanitizeInternalRoute('http://example.com/path'), isNull);
    expect(sanitizeInternalRoute('//evil.example/path'), isNull);
    expect(sanitizeInternalRoute('urban-heat'), isNull);
  });
}
