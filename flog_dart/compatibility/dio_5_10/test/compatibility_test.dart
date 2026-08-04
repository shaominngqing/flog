import 'package:dio/dio.dart';
import 'package:flog_dart/flog_dart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Dio 5.10 keeps instrumentation and legacy migration surfaces', () {
    final original = Dio(BaseOptions(baseUrl: 'https://example.test'));
    final instrumented = instrumentDio(original);
    // ignore: deprecated_member_use
    final Dio legacy = FlogDio(baseUrl: 'https://legacy.example.test');

    expect(identical(instrumented, original), isTrue);
    expect(instrumented.options.baseUrl, 'https://example.test');
    expect(instrumented.interceptors, isA<Interceptors>());
    expect(instrumented.httpClientAdapter, isA<HttpClientAdapter>());
    expect(instrumented.transformer, isA<Transformer>());
    expect(instrumented.clone(), isA<Dio>());
    expect(legacy.options.baseUrl, 'https://legacy.example.test');
    expect(instrumented.sse, isA<Function>());
  });
}
