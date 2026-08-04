import 'package:dio/dio.dart';

import 'flog_http_interceptor.dart';
import 'flog_mock_interceptor.dart';
import 'flog_net.dart' show flogEnabled;
import 'flog_server.dart';
import 'timing/timing_adapter.dart';

/// Configuration for flog's automatic HTTP instrumentation.
class FlogHttpConfig {
  /// Whether to include request headers in log output.
  final bool includeRequestHeaders;

  /// Whether to include response headers in log output.
  final bool includeResponseHeaders;

  /// Whether to include request body in log output.
  final bool includeRequestBody;

  /// Whether to include response body in log output.
  final bool includeResponseBody;

  /// Maximum body size in bytes to log. Bodies exceeding this are truncated.
  final int maxBodySize;

  /// Optional filter predicate. When provided, only matching requests are logged.
  final FlogHttpFilter? filter;

  /// Creates a configuration with sensible defaults.
  const FlogHttpConfig({
    this.includeRequestHeaders = true,
    this.includeResponseHeaders = true,
    this.includeRequestBody = true,
    this.includeResponseBody = true,
    this.maxBodySize = 10 * 1024 * 1024,
    this.filter,
  });
}

/// Installs flog's network instrumentation on [dio] and returns [dio].
///
/// The caller retains the complete Dio API and the concrete runtime instance,
/// including methods introduced by newer Dio releases. Installation is
/// idempotent: repeated calls keep one mock interceptor, one HTTP interceptor,
/// one timing adapter, and the ordering `Mock -> HTTP -> business`.
///
/// If the Dio instance was already instrumented, its existing HTTP interceptor
/// configuration is retained. Pass configuration only on the first install.
/// Configure the adapter before installation. If application code later replaces
/// `httpClientAdapter`, call [instrumentDio] again to wrap the new adapter.
Dio instrumentDio(
  Dio dio, {
  FlogHttpConfig? config,
}) {
  if (!flogEnabled) return dio;

  final existingMock = dio.interceptors.whereType<FlogMockInterceptor>();
  final mock =
      existingMock.isEmpty ? FlogMockInterceptor() : existingMock.first;

  final existingHttp = dio.interceptors.whereType<FlogHttpInterceptor>();
  final http = existingHttp.isEmpty
      ? _httpInterceptor(config ?? const FlogHttpConfig())
      : existingHttp.first;

  final businessInterceptors = dio.interceptors
      .where((interceptor) =>
          interceptor is! FlogMockInterceptor &&
          interceptor is! FlogHttpInterceptor)
      .toList(growable: false);

  dio.interceptors
    ..clear(keepImplyContentTypeInterceptor: false)
    ..add(mock)
    ..add(http)
    ..addAll(businessInterceptors);

  if (dio.httpClientAdapter is! FlogTimingHttpClientAdapter) {
    dio.httpClientAdapter = FlogTimingHttpClientAdapter.wrap(
      dio.httpClientAdapter,
      source: 'flog_adapter',
    );
  }

  FlogServer.instance.registerDio(dio);
  return dio;
}

/// Namespace form for callers that prefer an explicit instrumentation type.
class FlogDioInstrumentation {
  FlogDioInstrumentation._();

  /// Installs flog instrumentation and returns the same Dio instance.
  static Dio install(Dio dio, {FlogHttpConfig? config}) =>
      instrumentDio(dio, config: config);
}

FlogHttpInterceptor _httpInterceptor(FlogHttpConfig config) {
  return FlogHttpInterceptor(
    includeRequestHeaders: config.includeRequestHeaders,
    includeResponseHeaders: config.includeResponseHeaders,
    includeRequestBody: config.includeRequestBody,
    includeResponseBody: config.includeResponseBody,
    maxBodySize: config.maxBodySize,
    filter: config.filter,
  );
}
