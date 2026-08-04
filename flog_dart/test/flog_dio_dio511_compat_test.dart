import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flog_dart/flog_dart.dart';

class _QueryProbeAdapter implements HttpClientAdapter {
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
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
  test('Dio 5.11 QUERY convenience methods remain available', () async {
    final FlogDio dio = FlogDio(baseUrl: 'https://example.test');
    final adapter = _QueryProbeAdapter();
    dio.httpClientAdapter = adapter;

    await dio.query<Map<String, dynamic>>(
      '/search',
      data: '{"filter":"active"}',
      queryParameters: {'page': 2},
      options: Options(headers: {'X-Test': 'query'}),
    );

    expect(adapter.request?.method, 'QUERY');
    expect(adapter.request?.queryParameters['page'], 2);
    expect(adapter.request?.data, '{"filter":"active"}');
    expect(adapter.request?.headers['X-Test'], 'query');
  });

  test('Dio 5.11 queryUri convenience method remains available', () async {
    final FlogDio dio = FlogDio();
    final adapter = _QueryProbeAdapter();
    dio.httpClientAdapter = adapter;

    final uri = Uri.parse('https://example.test/search?page=3');
    await dio.queryUri(uri, data: 'body');

    expect(adapter.request?.method, 'QUERY');
    expect(adapter.request?.uri, uri);
    expect(adapter.request?.data, 'body');
  });
}
