import 'dart:async';

import 'sse/byte_decoder.dart';
import 'sse/event.dart';
import 'sse/line_decoder.dart';
import 'sse/reporter.dart';

/// Re-export [SseEvent] from its v0.7 import path.
///
/// In v0.8 the canonical source of truth for `SseEvent` moved to
/// `package:flog_dart/src/sse/event.dart`. Existing code that imports it
/// via `package:flog_dart/src/flog_sse_parser.dart` (or via the top-level
/// `package:flog_dart/flog_dart.dart` re-export) continues to work
/// unchanged.
export 'sse/event.dart' show SseEvent;

/// v0.7-compatible SSE parser facade.
///
/// In v0.8 this class is a **thin composition shim** over the three
/// independent stream transformers:
///
/// ```
/// bytes  → SseByteDecoder → SseLineDecoder → FlogSseReporter → events
/// ```
///
/// New code SHOULD switch to either:
///
/// * `byteStream.transform(...).transform(...).transform(...)` directly,
///   for full control over error handling and optional stages; or
/// * `Dio.sse` on an instrumented Dio, which returns an [SseResponse] exposing both a legacy
///   `Stream<String>` and a typed `Stream<SseEvent>`.
///
/// This shim is preserved so 0.7.x callers compile and run identically on
/// 0.8.0. It will be removed in v1.0.
class FlogSseParser {
  FlogSseParser._();

  /// Wrap a raw byte stream and emit `data` payloads only.
  ///
  /// Filters the OpenAI-style `[DONE]` terminator event — any [SseEvent]
  /// with `data == '[DONE]'` is dropped before reaching the caller.
  ///
  /// Equivalent to:
  ///
  /// ```dart
  /// byteStream
  ///   .transform(const SseByteDecoder())
  ///   .transform(const SseLineDecoder())
  ///   .transform(FlogSseReporter(url: url, method: method))
  ///   .where((e) => e.data != '[DONE]')
  ///   .map((e) => e.data);
  /// ```
  static Stream<String> wrap(
    Stream<List<int>> byteStream,
    {required String url, String method = 'GET'}
  ) {
    return wrapTyped(byteStream, url: url, method: method)
        .where((e) => e.data != '[DONE]')
        .map((e) => e.data);
  }

  /// Wrap a raw byte stream and emit typed [SseEvent] values.
  ///
  /// Does NOT filter `[DONE]`; the caller can inspect `event`, `id`, and
  /// `retry` fields as-is.
  static Stream<SseEvent> wrapTyped(
    Stream<List<int>> byteStream,
    {required String url, String method = 'GET'}
  ) {
    return byteStream
        .transform(const SseByteDecoder())
        .transform(const SseLineDecoder())
        .transform(FlogSseReporter(url: url, method: method));
  }
}
