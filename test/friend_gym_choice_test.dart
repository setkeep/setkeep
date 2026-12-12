// The HTTP package is the existing Supabase test transport.
// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:setkeep/config/supabase_config.dart';
import 'package:setkeep/friends/friends_ui.dart';
import 'package:setkeep/gym/gym_repository.dart';
import 'package:setkeep/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'friend_snapshot_retry_test.dart' show login, ownerA;
import 'gym_integration_test.dart' show FakeGyms, storeA, storeB;

import 'friends_mvp_test.dart' show FakeFriends;

class _SharedGyms extends FakeFriends {
  _SharedGyms({this.multiple = false}) {
    accepted = true;
  }

  final bool multiple;

  @override
  Future<List<Map<String, dynamic>>> feed({String? owner}) async {
    final row = (await super.feed(owner: owner)).single;
    final morning = DateTime(2026, 10, 3, 11).toUtc().toIso8601String();
    return [
      {
        ...row,
        'performed_at': morning,
        'gym_name': 'Private input',
        'shared_gym_name': 'SETFIT 駅前店',
      },
      if (multiple)
        {
          ...row,
          'id': 'afternoon',
          'performed_at': DateTime(2026, 10, 3, 17).toUtc().toIso8601String(),
          'shared_gym_name': 'SETFIT 南口店',
        },
      if (multiple)
        {
          ...row,
          'id': 'evening',
          'performed_at': DateTime(2026, 10, 3, 20).toUtc().toIso8601String(),
          'gym_name': 'Private input',
        },
    ];
  }
}

void main() {
  test('private and legacy fields never become friend locations', () async {
    final repo = _SharedGyms();
    addTearDown(repo.client.dispose);
    final row = (await repo.feed()).single;
    expect(socialWorkout(row).gymName, 'SETFIT 駅前店');
    row.remove('shared_gym_name');
    expect(socialWorkout(row).gymName, isNull);
    row['shared_gym_name'] = '  ';
    expect(socialWorkout(row).gymName, isNull);
  });

  test('legacy workout does not acquire consent; owner reassignment and undo clear it', () {
    final older = WorkoutRecord(
      date: DateTime(2026, 12, 12),
      sets: const [],
      gymName: 'Private input',
      gymStoreId: 'gym-a',
      friendOwnerUserId: 'owner-a',
    );
    expect(WorkoutRecord.fromJson(older.toJson()).friendGymChoiceAt, isNull);
    final opted = WorkoutRecord.fromJson({
      ...older.toJson(),
      'friendGymChoiceAt': '2026-12-12T12:00:00.000Z',
      'friendGymChoiceStoreId': 'gym-a',
    });
    expect(opted.withFriendOwner('owner-a').friendGymChoiceStoreId, 'gym-a');
    expect(opted.withFriendOwner('owner-b').friendGymChoiceAt, isNull);
    expect(opted.withoutFriendGymChoice().friendGymChoiceStoreId, isNull);
    expect(opted.withoutFriendGymChoice().gymName, 'Private input');
  });

  testWidgets('friend card and single workout show the public gym below date', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _SharedGyms();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FriendsSection(history: const [], repository: repo),
        ),
      ),
    );
    await t.pumpAndSettle();
    final name = find.text('SETFIT 駅前店');
    expect(name, findsOneWidget);
    expect(
      t.getTopLeft(name).dy,
      greaterThan(t.getTopLeft(find.text('2026/10/3')).dy),
    );
    expect(find.text('Private input'), findsNothing);
    await t.tap(find.byKey(const ValueKey('friendCard-friend')));
    await t.pumpAndSettle();
    final heading = find.text('Workouts on 10/3');
    final summary = find.byKey(const Key('workoutDetailSummary'));
    await t.scrollUntilVisible(
      summary,
      130,
      scrollable: find.byType(Scrollable).first,
    );
    expect(name, findsOneWidget);
    expect(t.getTopLeft(name).dy, greaterThan(t.getTopLeft(heading).dy));
    expect(t.getTopLeft(name).dy, lessThan(t.getTopLeft(summary).dy));
  });

  testWidgets('same-day sessions keep labels with the corresponding workout', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _SharedGyms(multiple: true);
    await t.pumpWidget(
      MaterialApp(
        home: FriendActivityPage(
          repository: repo,
          owner: 'friend',
          selectedId: 'workout',
        ),
      ),
    );
    await t.pumpAndSettle();
    final summary = find.byKey(const Key('workoutDetailSummary'));
    final name = find.text('SETFIT 駅前店');
    final name2 = find.text('SETFIT 南口店');
    await t.scrollUntilVisible(
      name2,
      110,
      scrollable: find.byType(Scrollable).first,
    );
    expect(name, findsOneWidget);
    expect(name2, findsOneWidget);
    expect(find.text('Private input'), findsNothing);
    expect(t.getTopLeft(name).dy, greaterThan(t.getTopLeft(summary).dy));
    expect(
      t.getTopLeft(name2).dy,
      greaterThan(t.getTopLeft(find.byKey(const Key('friendLike-workout'))).dy),
    );
  });

  testWidgets(
    'saving opts in only by explicit tap and changing gym clears it',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      GymServices.override = FakeGyms()..saved = [storeA, storeB];
      final instance = await t.runAsync(() async {
        final supabase = await Supabase.initialize(
          url: 'http://127.0.0.1:1',
          publishableKey: 'synthetic',
          authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false,
            detectSessionInUri: false,
            localStorage: EmptyLocalStorage(),
          ),
          httpClient: MockClient(
            (request) async => http.Response(
              request.url.path.endsWith('/my_friend_gym_audience_since')
                  ? jsonEncode('2026-10-01T00:00:00Z')
                  : jsonEncode({
                      'user_id': ownerA,
                      'visibility': 'friends',
                      'sharing_consent_version': 1,
                      'friend_workout_gym_choice_version': 1,
                      'friend_gym_relationship_scope_version': 1,
                    }),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            ),
          ),
        );
        await login(supabase.client, ownerA);
        return supabase;
      });
      SupabaseConfig.initialized = true;
      addTearDown(() async {
        SupabaseConfig.initialized = false;
        GymServices.override = null;
        await instance?.dispose();
      });
      WorkoutRecord? saved;
      var workout = WorkoutRecord(
        date: DateTime(2026, 12, 11),
        gymName: storeA.displayName,
        gymStoreId: storeA.id,
        friendOwnerUserId: ownerA,
        sets: const [RecordedSet(weight: 20, reps: 10, completed: true)],
      );
      Future<void> show() async {
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: WorkoutPage(
              initialWorkout: workout,
              isEditing: true,
              onSave: (value) async => saved = value,
            ),
          ),
        );
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });
        await t.pumpAndSettle();
      }

      expect(Supabase.instance.client.auth.currentUser?.id, ownerA);
      final profile = await t.runAsync(() => configuredFriends()!.profile());
      expect(profile?['friend_workout_gym_choice_version'], 1);
      const key = Key('shareFriendGymSwitch');
      final switchFinder = find.byKey(key);
      await show();
      expect(t.widget<SwitchListTile>(switchFinder).value, false);
      await t.ensureVisible(switchFinder);
      await t.tap(switchFinder);
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(switchFinder).value, true);
      await t.tap(find.byKey(const Key('completeWorkoutButton')));
      await t.pumpAndSettle();
      expect(saved?.friendGymChoiceStoreId, storeA.id);
      workout = saved!;
      await show();
      expect(t.widget<SwitchListTile>(switchFinder).value, true);
      await t.tap(find.byKey(const Key('workoutGymButton')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('selectRegisteredPlaceb')));
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(switchFinder).value, false);
      await t.tap(find.byKey(const Key('completeWorkoutButton')));
      await t.pumpAndSettle();
      expect(saved?.gymStoreId, storeB.id);
      expect(saved?.friendGymChoiceStoreId, isNull);
      expect(
        saved!.friendGymChoiceAt!.isAfter(workout.friendGymChoiceAt!),
        true,
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
}
