import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flog_dart/flog_dart.dart';
import 'package:flutter_test/flutter_test.dart';

class _QueryAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await requestStream?.drain<void>();
    return ResponseBody.fromString(
      '{"ok":true}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('Dio 5.11 exposes QUERY through the real and legacy static types',
      () async {
    final adapter = _QueryAdapter();
    final original = Dio(BaseOptions(baseUrl: 'https://example.test'));
    original.httpClientAdapter = adapter;
    final dio = instrumentDio(original);

    await dio.query<Map<String, dynamic>>(
      '/search',
      data: 'body',
      queryParameters: {'page': 2},
    );

    await dio.queryUri<Map<String, dynamic>>(
      Uri.parse('https://example.test/search?page=2'),
      data: 'uri-body',
    );

    // ignore: deprecated_member_use
    final FlogDio legacy = FlogDio();
    legacy.httpClientAdapter = adapter;
    await legacy.queryUri<Map<String, dynamic>>(
      Uri.parse('https://example.test/search?page=3'),
      data: 'legacy-body',
    );

    expect(adapter.requests.map((request) => request.method), [
      'QUERY',
      'QUERY',
      'QUERY',
    ]);
    expect(adapter.requests.first.data, 'body');
    expect(adapter.requests[1].data, 'uri-body');
    expect(adapter.requests.last.data, 'legacy-body');
  });
}
