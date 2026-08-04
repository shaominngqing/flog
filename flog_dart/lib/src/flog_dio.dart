import 'package:dio/dio.dart';

import 'flog_dio_sse.dart';
import 'flog_instrumentation.dart';
import 'flog_net.dart' show flogEnabled;

// Keep the old internal import path stable for applications that imported
// FlogHttpConfig from package:flog_dart/src/flog_dio.dart.
export 'flog_dio_sse.dart' show SseResponse;
export 'flog_instrumentation.dart' show FlogHttpConfig;

/// Deprecated compatibility constructor for the pre-0.11 FlogDio API.
///
/// New code should create its own Dio and call [instrumentDio]. This is an
/// extension type over the real Dio instance, so every method in the caller's
/// Dio version remains available without a hand-written delegate. Extension
/// types are erased at runtime; `runtimeType` is the underlying Dio type.
@Deprecated(
  'Use instrumentDio(Dio(...)) so the real Dio API remains available. '
  'FlogDio compatibility will be removed in flog_dart 1.0.',
)
extension type FlogDio._(Dio _inner) implements Dio {
  /// Creates an instrumented Dio using the legacy constructor shape.
  factory FlogDio({
    String? baseUrl,
    FlogHttpConfig? flogConfig,
    BaseOptions? options,
  }) {
    final dio = Dio(options ?? BaseOptions(baseUrl: baseUrl ?? ''));
    if (baseUrl != null && options == null) {
      dio.options.baseUrl = baseUrl;
    }
    instrumentDio(dio, config: flogConfig);
    return FlogDio._(dio);
  }

  /// Sends an HTTP request and returns a parsed SSE stream.
  Future<SseResponse> sse(
    String path, {
    String method = 'GET',
    dynamic data,
    Options? options,
    Map<String, dynamic>? queryParameters,
  }) {
    return flogSse(
      _inner,
      path,
      method: method,
      data: data,
      options: options,
      queryParameters: queryParameters,
    );
  }

  /// Preserve the old setter behavior while callers migrate to
  /// `instrumentDio(dio)` for real Dio instances.
  set httpClientAdapter(HttpClientAdapter value) {
    _inner.httpClientAdapter = value;
    if (flogEnabled) {
      instrumentDio(_inner);
    }
  }

  /// Clones the underlying Dio and re-establishes the instrumentation boundary.
  Dio clone({
    BaseOptions? options,
    Interceptors? interceptors,
    HttpClientAdapter? httpClientAdapter,
    Transformer? transformer,
  }) {
    final clone = _inner.clone(
      options: options,
      interceptors: interceptors,
      httpClientAdapter: httpClientAdapter,
      transformer: transformer,
    );
    return instrumentDio(clone);
  }
}
