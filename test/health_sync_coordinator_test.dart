import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/health_sync_coordinator.dart';

void main() {
  const coordinator = HealthSyncCoordinator();

  test('parallel health sync preserves the complete snapshot', () async {
    final snapshot = await coordinator.loadParallel(
      user: () async => <String, dynamic>{'id': 'user-1'},
      logs: () async => <Map<String, dynamic>>[
        <String, dynamic>{'id': 'log-1'},
      ],
      schedules: () async => <Map<String, dynamic>>[
        <String, dynamic>{'id': 'schedule-1'},
      ],
      recoverySessions: () async => <Map<String, dynamic>>[
        <String, dynamic>{'id': 'therapy-1'},
      ],
      motionSessions: () async => <Map<String, dynamic>>[],
      medicationEvents: () async => <Map<String, dynamic>>[
        <String, dynamic>{'id': 'medication-1'},
      ],
    );

    expect(snapshot.user?['id'], 'user-1');
    expect(snapshot.logs.single['id'], 'log-1');
    expect(snapshot.schedules.single['id'], 'schedule-1');
    expect(snapshot.recoverySessions.single['id'], 'therapy-1');
    expect(snapshot.medicationEvents.single['id'], 'medication-1');
  });

  test('every request starts before the first one finishes', () async {
    final release = Completer<void>();
    final started = <String>[];
    Future<T> request<T>(String name, T value) async {
      started.add(name);
      await release.future;
      return value;
    }

    Future<List<Map<String, dynamic>>> records(String name) =>
        request(name, <Map<String, dynamic>>[]);

    final snapshot = coordinator.loadParallel(
      user: () => request<Map<String, dynamic>?>('user', null),
      logs: () => records('logs'),
      schedules: () => records('schedules'),
      recoverySessions: () => records('practice'),
      medicationEvents: () => records('doses'),
      motionSessions: () => records('motion'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(started, hasLength(6));

    release.complete();
    expect((await snapshot).user, isNull);
  });
}
