/// Lifecycle restart policy for the embedded flog WebSocket server.
///
/// Mobile suspend/resume can leave app-owned sockets stale, but resume must
/// not tear down an active flog client that is still connected.
library;

import 'package:flutter/widgets.dart' show AppLifecycleState;

class FlogLifecycleRestartPolicy {
  bool _sawPaused = false;

  bool shouldRestart(
    AppLifecycleState state, {
    required bool hasConnectedClients,
  }) {
    if (state == AppLifecycleState.paused) {
      _sawPaused = true;
      return false;
    }

    if (state == AppLifecycleState.resumed) {
      final shouldRestart = _sawPaused && !hasConnectedClients;
      _sawPaused = false;
      return shouldRestart;
    }

    return false;
  }
}
