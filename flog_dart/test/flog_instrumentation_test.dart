import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flog_dart/flog_dart.dart';
import 'package:flog_dart/src/timing/timing_adapter.dart';

class _ProbeAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    await requestStream?.drain<void>();
    return ResponseBody.fromString(
      '{"ok":true}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        Headers.contentLengthHeader: ['11'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FailingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: 'query failed',
    );
  }

  @override
  void close({bool force = false}) {}
}

List<Map<String, dynamic>> _networkFrames() {
  return FlogStore.instance.snapshotForTesting
      .where((frame) => frame['type'] == 'net')
      .toList(growable: false);
}

void main() {
  setUp(() {
    FlogStore.instance.clear();
    FlogMockInterceptor.updateRules([]);
  });

  tearDownAll(() {
    FlogStore.instance.clear();
    FlogMockInterceptor.updateRules([]);
  });

  test('instrumentDio returns the same Dio and preserves business order', () {
    final dio = Dio();
    final business = InterceptorsWrapper();
    dio.interceptors.add(business);

    final first = instrumentDio(dio);
    final adapter = dio.httpClientAdapter;
    final second = FlogDioInstrumentation.install(dio);

    expect(identical(first, dio), isTrue);
    expect(identical(second, dio), isTrue);
    expect(dio.interceptors.whereType<FlogMockInterceptor>(), hasLength(1));
    expect(dio.interceptors.whereType<FlogHttpInterceptor>(), hasLength(1));
    expect(dio.interceptors.indexOf(business), greaterThan(1));
    expect(identical(dio.httpClientAdapter, adapter), isTrue);
    expect(dio.httpClientAdapter, isA<FlogTimingHttpClientAdapter>());
  });

  test('instrumentDio keeps the first HTTP configuration on re-install', () {
    final dio = Dio();
    instrumentDio(
      dio,
      config: const FlogHttpConfig(
        includeRequestBody: false,
        maxBodySize: 42,
      ),
    );
    instrumentDio(
      dio,
      config: const FlogHttpConfig(
        includeRequestBody: true,
        maxBodySize: 1024,
      ),
    );

    final http = dio.interceptors.whereType<FlogHttpInterceptor>().single;
    expect(http.includeRequestBody, isFalse);
    expect(http.maxBodySize, 42);
  });

  test('re-install restores flog ordering after interceptor mutation', () {
    final dio = Dio();
    final business = InterceptorsWrapper();
    instrumentDio(dio);
    dio.interceptors.insert(0, business);

    instrumentDio(dio);

    expect(dio.interceptors[0], isA<FlogMockInterceptor>());
    expect(dio.interceptors[1], isA<FlogHttpInterceptor>());
    expect(dio.interceptors.indexOf(business), greaterThan(1));
    expect(dio.interceptors.whereType<FlogMockInterceptor>(), hasLength(1));
    expect(dio.interceptors.whereType<FlogHttpInterceptor>(), hasLength(1));
  });

  test('re-install wraps a replacement adapter exactly once', () {
    final dio = Dio();
    instrumentDio(dio);
    final replacement = _ProbeAdapter();
    dio.httpClientAdapter = replacement;

    instrumentDio(dio);
    final wrapped = dio.httpClientAdapter;
    instrumentDio(dio);

    expect(wrapped, isA<FlogTimingHttpClientAdapter>());
    expect(identical(dio.httpClientAdapter, wrapped), isTrue);
  });

  test('instrumented Dio records native QUERY request and response', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    final adapter = _ProbeAdapter();
    dio.httpClientAdapter = adapter;
    instrumentDio(dio);

    var sendProgressEvents = 0;
    var receiveProgressEvents = 0;
    await dio.query<Map<String, dynamic>>(
      '/search',
      data: '{"filter":"active"}',
      queryParameters: {'page': 2},
      options: Options(headers: {'X-Test': 'query'}),
      onSendProgress: (_, __) => sendProgressEvents++,
      onReceiveProgress: (_, __) => receiveProgressEvents++,
    );

    expect(adapter.lastRequest?.method, 'QUERY');
    expect(adapter.lastRequest?.uri.queryParameters['page'], '2');
    expect(adapter.lastRequest?.data, '{"filter":"active"}');
    expect(adapter.lastRequest?.headers['X-Test'], 'query');
    expect(sendProgressEvents, greaterThan(0));
    expect(receiveProgressEvents, greaterThan(0));

    final frames = _networkFrames();
    expect(frames.map((frame) => frame['t']), ['req', 'res']);
    expect(frames.first['method'], 'QUERY');
    expect(frames.first['body'], '{"filter":"active"}');
    expect(frames.last['status'], 200);
    expect(frames.last['duration'], isA<int>());
  });

  test('QUERY mock rules match case-insensitively and retain the body',
      () async {
    FlogMockInterceptor.updateRules([
      FlogMockRule(
        urlPattern: '/search',
        method: 'query',
        statusCode: 299,
        responseBody: '{"mocked":true}',
        enabled: true,
      ),
    ]);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    final adapter = _ProbeAdapter();
    dio.httpClientAdapter = adapter;
    instrumentDio(dio);

    final response = await dio.query<Map<String, dynamic>>(
      '/search',
      data: 'query-body',
    );

    expect(response.statusCode, 299);
    expect(adapter.lastRequest, isNull,
        reason: 'A matching QUERY mock must not reach the adapter.');
    final frames = _networkFrames();
    expect(frames.map((frame) => frame['t']), ['req', 'res']);
    expect(frames.first['method'], 'QUERY');
    expect(frames.first['body'], 'query-body');
    expect(frames.last['mocked'], isTrue);
  });

  test('QUERY errors keep Dio semantics and emit the request body', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _FailingAdapter();
    instrumentDio(dio);

    await expectLater(
      dio.query('/search', data: 'query-body'),
      throwsA(isA<DioException>()),
    );

    final frames = _networkFrames();
    expect(frames.map((frame) => frame['t']), ['req', 'err']);
    expect(frames.first['method'], 'QUERY');
    expect(frames.first['body'], 'query-body');
    expect(frames.last['error'], contains('query failed'));
    expect(frames.last['duration'], isA<int>());
  });

  test('QUERY preserves Dio CancelToken semantics', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    final adapter = _ProbeAdapter();
    dio.httpClientAdapter = adapter;
    instrumentDio(dio);
    final cancelToken = CancelToken()..cancel('query cancelled');

    await expectLater(
      dio.query('/search', cancelToken: cancelToken),
      throwsA(
        isA<DioException>().having(
          (error) => error.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    expect(adapter.lastRequest, isNull);
  });

  test('QUERY replay keeps method, body, headers, and replay source', () async {
    final dio = Dio();
    final adapter = _ProbeAdapter();
    dio.httpClientAdapter = adapter;
    instrumentDio(dio);

    await FlogServer.instance.replayForTesting(
      method: 'QUERY',
      url: 'https://example.test/search?page=4',
      headers: {'X-Replay': 'yes'},
      body: 'replay-body',
    );

    expect(adapter.lastRequest?.method, 'QUERY');
    expect(adapter.lastRequest?.uri.queryParameters['page'], '4');
    expect(adapter.lastRequest?.headers['X-Replay'], 'yes');
    expect(adapter.lastRequest?.data, 'replay-body');

    final frames = _networkFrames();
    expect(frames.map((frame) => frame['t']), ['req', 'res']);
    expect(frames.first['method'], 'QUERY');
    expect(frames.first['body'], 'replay-body');
    expect(frames.first['source'], 'replay');
  });

  test('QUERY replay errors retain duration and replay source', () async {
    final dio = Dio();
    dio.httpClientAdapter = _FailingAdapter();
    instrumentDio(dio);

    await FlogServer.instance.replayForTesting(
      method: 'QUERY',
      url: 'https://example.test/search',
      headers: {'X-Replay': 'yes'},
      body: 'replay-body',
    );

    final frames = _networkFrames();
    expect(frames.map((frame) => frame['t']), ['req', 'err']);
    expect(frames.first['method'], 'QUERY');
    expect(frames.first['source'], 'replay');
    expect(frames.first['body'], 'replay-body');
    expect(frames.last['duration'], isA<int>());
    expect(frames.last['error'], contains('query failed'));
  });
}
