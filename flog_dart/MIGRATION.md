# flog_dart migration guide

## 0.10.x to 0.11.0

### Recommended Dio integration

Instrument the Dio instance your application already owns:

```dart
final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));

dio.interceptors.add(AuthInterceptor());
instrumentDio(
  dio,
  config: const FlogHttpConfig(maxBodySize: 10 * 1024 * 1024),
);
```

`instrumentDio` returns the identical Dio object. It installs one
`FlogMockInterceptor`, one `FlogHttpInterceptor`, one
`FlogTimingHttpClientAdapter`, and replay registration. Calling it again is
safe: flog keeps `Mock -> HTTP logging -> business interceptors` order without
duplicating components. The configuration from the first installation wins.
Configure custom adapters before the first call. If application code later
replaces `httpClientAdapter` or reorders interceptors, call `instrumentDio(dio)`
again to restore the single timing wrapper and flog ordering.

Because the variable remains the real Dio type, all APIs from the resolved Dio
version remain available. With Dio 5.11 this includes native HTTP QUERY:

```dart
final response = await dio.query<Map<String, dynamic>>(
  '/search',
  data: {'filter': 'active'},
  queryParameters: {'page': 2},
  options: Options(headers: {'X-Search-Version': '2'}),
  cancelToken: cancelToken,
  onSendProgress: onSendProgress,
  onReceiveProgress: onReceiveProgress,
);
```

SSE remains available on the real Dio through the exported extension:

```dart
final sse = await dio.sse('/events');
```

### Existing FlogDio code

The old constructor remains source-compatible during the deprecation period:

```dart
final FlogDio flogDio = FlogDio(baseUrl: 'https://api.example.com');
final Dio dio = flogDio;
```

`FlogDio` is now an extension type represented by Dio. It preserves the legacy
constructor, Dio assignment, `sse`, `options`, `httpClientAdapter`,
`transformer`, `interceptors`, and instrumented `clone` paths without manually
implementing every Dio member. Extension types are erased at runtime, so
`runtimeType` and runtime type checks observe the underlying Dio implementation,
not a distinct `FlogDio` wrapper class.

Move new and existing code to `instrumentDio(Dio(...))`. The compatibility
facade is planned for removal in flog_dart 1.0.

### Why the main API is not an extension type

The primary boundary is a function returning real Dio rather than an extension
type because it preserves the caller's runtime identity and exact Dio static
type, works naturally with dependency injection, and requires no maintenance
when Dio adds methods. An extension type also raises the SDK floor to Dart 3.3
and has erased runtime semantics that can surprise code relying on
`runtimeType` or reflection-like checks. It is useful only as the temporary
source-compatibility facade for the former `FlogDio` class.

### Supported versions

flog_dart 0.11.0 supports and tests Dio 5.10.0 and 5.11.0. Its declared range
is `>=5.10.0 <6.0.0`; the Dart SDK minimum is 3.3.0 and Flutter minimum is
3.19.0. Dio 4 is no longer declared because the current implementation uses
Dio 5 APIs and was never validated against Dio 4.
