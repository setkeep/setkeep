import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/friends/friend_roster.dart';

Map<String, dynamic> connection(String id, {String status = 'accepted'}) => {
  'requester': 'me',
  'recipient': id,
  'status': status,
  'friend_name': id,
};
Map<String, dynamic> workout(String owner, String id, {String? updated}) => {
  'user_id': owner, 'id': id, 'updated_at': updated,
  // Deliberately unrelated to update time.
  'performed_at': owner == 'a'
      ? '2026-01-01T00:00:00Z'
      : '2026-12-01T00:00:00Z',
};

void main() {
  List<FriendRosterEntry> roster(
    List<Map<String, dynamic>> rows, {
    bool updates = true,
    bool failed = false,
  }) => friendRosterEntries(
    viewer: 'me',
    connections: [
      connection('c'),
      connection('b'),
      connection('a'),
      connection('pending', status: 'pending'),
      {'requester': 'outsider', 'recipient': 'stranger', 'status': 'accepted'},
    ],
    workouts: rows,
    updateTimesAvailable: updates,
    workoutsFailed: failed,
  );
  test(
    'screenshot dates descend despite mixed update times and older edits',
    () {
      final rows = [
        {
          'user_id': 'a',
          'id': 'a7',
          'performed_at': '2026-11-07T00:00:00Z',
          'updated_at': '2026-11-15T00:00:00Z',
        },
        {'user_id': 'b', 'id': 'b5', 'performed_at': '2026-11-05T00:00:00Z'},
        {'user_id': 'c', 'id': 'c14', 'performed_at': '2026-11-14T00:00:00Z'},
        {
          'user_id': 'c',
          'id': 'c5',
          'performed_at': '2026-11-05T00:00:00Z',
          'updated_at': '2026-11-16T00:00:00Z',
        },
      ];
      for (final updates in [true, false]) {
        final result = friendRosterEntries(
          viewer: 'me',
          connections: [
            connection('a'),
            connection('b'),
            connection('c'),
            connection('empty'),
          ],
          workouts: rows,
          updateTimesAvailable: updates,
        );
        expect(result.map((e) => e.userId), ['c', 'a', 'b', 'empty']);
        expect(result.first.workout!['id'], 'c14');
        expect(result.last.workout, isNull);
      }
    },
  );
  test('card order uses displayed client civil day rather than UTC date', () {
    final result = roster([
      {
        'user_id': 'a',
        'id': 'a',
        'client_id': '2026-11-14T00:30:00+09:00',
        'performed_at': '2026-11-13T15:30:00Z',
      },
      {
        'user_id': 'b',
        'id': 'b',
        'client_id': '2026-11-13T23:30:00-08:00',
        'performed_at': '2026-11-14T07:30:00Z',
      },
    ]);
    expect(result.map((e) => e.userId), ['a', 'b', 'c']);
  });
  test('all accepted friends survive zero visible records, stable across responses', () {
    expect(roster([]).map((e) => e.userId), ['a', 'b', 'c']);
    expect(
      roster([]).every((e) => e.workout == null && !e.workoutsFailed),
      true,
    );
  });
  test(
    'orders by training day rather than content update; blanks come last',
    () {
      final entries = roster([
        workout('a', 'a', updated: '2026-11-02T10:00:00Z'),
        workout('b', 'b', updated: '2026-11-01T10:00:00Z'),
        workout('pending', 'hidden', updated: '2026-12-01T10:00:00Z'),
      ]);
      expect(entries.map((e) => e.userId), ['b', 'a', 'c']);
      expect(entries.last.workout, isNull);
    },
  );
  test('same timestamps and unknown timestamps use stable identity, not feed order', () {
    final same = '2026-11-02T10:00:00Z';
    final rows = [
      workout('b', 'b', updated: same),
      workout('a', 'a', updated: same),
    ];
    expect(roster(rows).map((e) => e.userId), ['b', 'a', 'c']);
    expect(roster(rows.reversed.toList()).map((e) => e.userId), [
      'b',
      'a',
      'c',
    ]);
    expect(
      roster(rows, updates: false).every((e) => e.updatedAt == null),
      true,
    );
    expect(roster([workout('b', 'b')], updates: false).map((e) => e.userId), [
      'b',
      'a',
      'c',
    ]);
  });
  test('failed reads never claim empty or retain old shared records', () {
    final entries = roster([workout('a', 'old')], failed: true);
    expect(entries.every((e) => e.workoutsFailed && e.workout == null), true);
  });
  test('missing profile keeps relationship; removed or unauthorized owners do not appear', () {
    final entries = friendRosterEntries(
      viewer: 'me',
      connections: [
        {
          'requester': 'missing-profile',
          'recipient': 'me',
          'status': 'accepted',
        },
      ],
      workouts: [workout('removed', 'stale')],
      updateTimesAvailable: true,
    );
    expect(entries.single.userId, 'missing-profile');
    expect(entries.single.displayName, isNull);
    expect(entries.single.workout, isNull);
  });
  test(
    'deletion or revoked sharing clears workout but retains accepted friend',
    () {
      expect(roster([workout('a', 'record')]).first.workout, isNotNull);
      expect(roster([]).first.workout, isNull);
    },
  );
}
