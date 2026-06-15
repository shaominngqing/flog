import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import 'package:flog_dart/src/lifecycle_restart_policy.dart';

void main() {
  group('FlogLifecycleRestartPolicy', () {
    test('resumed_without_prior_paused_does_not_restart', () {
      final policy = FlogLifecycleRestartPolicy();

      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: false,
        ),
        isFalse,
      );
    });

    test('inactive_then_resumed_does_not_restart', () {
      final policy = FlogLifecycleRestartPolicy();

      expect(
        policy.shouldRestart(
          AppLifecycleState.inactive,
          hasConnectedClients: false,
        ),
        isFalse,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: false,
        ),
        isFalse,
      );
    });

    test('paused_then_resumed_restarts_once_when_no_client_is_connected', () {
      final policy = FlogLifecycleRestartPolicy();

      expect(
        policy.shouldRestart(
          AppLifecycleState.paused,
          hasConnectedClients: false,
        ),
        isFalse,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: false,
        ),
        isTrue,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: false,
        ),
        isFalse,
      );
    });

    test('paused_then_resumed_does_not_restart_while_client_is_connected', () {
      final policy = FlogLifecycleRestartPolicy();

      expect(
        policy.shouldRestart(
          AppLifecycleState.paused,
          hasConnectedClients: true,
        ),
        isFalse,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: true,
        ),
        isFalse,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: false,
        ),
        isFalse,
      );
    });

    test('paused_survives_intermediate_inactive_until_resumed', () {
      final policy = FlogLifecycleRestartPolicy();

      expect(
        policy.shouldRestart(
          AppLifecycleState.paused,
          hasConnectedClients: false,
        ),
        isFalse,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.inactive,
          hasConnectedClients: false,
        ),
        isFalse,
      );
      expect(
        policy.shouldRestart(
          AppLifecycleState.resumed,
          hasConnectedClients: false,
        ),
        isTrue,
      );
    });
  });
}
