// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:setkeep/config/supabase_config.dart';
import 'package:setkeep/friends/friends_repository.dart';
import 'package:setkeep/friends/friends_ui.dart';
import 'package:setkeep/gym/gym_repository.dart';
import 'package:setkeep/gym/training_place_preference.dart';
import 'package:setkeep/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'friend_snapshot_retry_test.dart' show login, ownerA, ownerB;
import 'friends_mvp_test.dart' show FakeFriends;
import 'gym_integration_test.dart' show FakeGyms, storeA;

class _ScopeSettingsFixture extends FakeFriends {
  int acceptedWithScope = 0;
  int existingScope = 0;

  @override
  bool get supportsGymRelationshipScope => true;

  @override
  Future<void> acceptWithGymScope(String id) async {
    acceptedWithScope++;
    accepted = true;
  }

  @override
  Future<void> acknowledgeExistingGymScope() async {
    existingScope++;
  }
}

void main() {
  test(
    'closed beta sends only authorized local records and fixed home kind',
    () async {
      Object? submitted;
      final client = SupabaseClient(
        'http://127.0.0.1:1',
        'synthetic',
        httpClient: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/sync_own_closed_beta_gyms')) {
            submitted = jsonDecode(request.body);
          }
          return http.Response(
            path.endsWith('/own_closed_beta_gym_targets')
                ? jsonEncode([
                    for (final id in ['official', 'home', 'manual', 'other'])
                      {'client_id': id},
                  ])
                : '3',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      await login(client, ownerA);
      await FriendsRepository(client).syncClosedBetaGymHistory([
        {
          'date': 'official',
          'friendOwnerUserId': ownerA,
          'gymStoreId': 'branch',
          'gymName': 'private free text',
        },
        {'date': 'home', 'friendOwnerUserId': ownerA, 'gymName': '自宅'},
        {
          'date': 'manual',
          'friendOwnerUserId': ownerA,
          'gymName': 'private address',
          'customPlaceId': 'private',
        },
        {
          'date': 'other',
          'friendOwnerUserId': ownerB,
          'gymStoreId': 'must-not-send',
        },
        {
          'date': 'not-shared',
          'friendOwnerUserId': ownerA,
          'gymStoreId': 'must-not-send',
        },
      ]);
      expect(submitted, {
        'expected_owner': ownerA,
        'entries': [
          {'client_id': 'official', 'store_id': 'branch', 'home': false},
          {'client_id': 'home', 'store_id': null, 'home': true},
          {'client_id': 'manual', 'store_id': null, 'home': false},
        ],
      });
    },
  );

  testWidgets(
    'using the actual friend settings approval discloses gym cutoff before sending',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final fake = _ScopeSettingsFixture();
      t.view.physicalSize = const Size(450, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: FriendsSettingsPage(repository: fake, history: const []),
        ),
      );
      await t.pumpAndSettle();
      expect(fake.acceptedWithScope, 0);
      expect(find.byType(AlertDialog), findsNothing);
      await t.tap(find.byTooltip('Accept'));
      await t.pumpAndSettle();
      expect(find.textContaining('after approval'), findsOneWidget);
      expect(fake.acceptedWithScope, 0);
      await t.tap(find.byKey(const Key('consentFriendsSharing')));
      await t.pumpAndSettle();
      expect(fake.acceptedWithScope, 1);
      expect(fake.existingScope, 0);
      expect(find.byKey(const Key('existingFriendGymScope')), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'existing friends show no extra choice and stay private by default',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final fake = _ScopeSettingsFixture()..accepted = true;
      t.view.physicalSize = const Size(450, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final control = find.byKey(const Key('existingFriendGymScope'));
      await t.pumpWidget(
        MaterialApp(
          home: FriendsSettingsPage(repository: fake, history: const []),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.existingScope, 0);
      expect(control, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );

  test(
    'real repository ignores legacy gym field and uses only scoped response',
    () async {
      var capability = false;
      var permit = false;
      final client = SupabaseClient(
        'http://127.0.0.1:1',
        'synthetic',
        httpClient: MockClient((request) async {
          final path = request.url.path;
          final Object result;
          if (path.endsWith('/friend_profiles')) {
            result = [
              if (capability)
                {'friend_gym_relationship_scope_version': 1}
              else
                {'display_name': 'Synthetic'},
            ];
          } else if (path.endsWith('/visible_friend_workout_gyms')) {
            expect(jsonDecode(request.body)['workout_ids'], ['older', 'newer']);
            result = [
              if (permit) {'workout_id': 'newer', 'gym_name': 'Canonical gym'},
              {'workout_id': 'unknown', 'gym_name': 'Other gym'},
            ];
          } else {
            result = [
              {
                'id': 'older',
                'user_id': ownerB,
                'shared_gym_name': 'Do not use',
              },
              {
                'id': 'newer',
                'user_id': ownerB,
                'shared_gym_name': 'Do not use',
              },
            ];
          }
          return http.Response(
            jsonEncode(result),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      await login(client, ownerA);
      final repo = FriendsRepository(client);
      expect(
        (await repo.feed(owner: ownerB))
            .every((item) => !item.containsKey('shared_gym_name')),
        isTrue,
      );
      capability = true;
      await repo.profile();
      expect(
        (await repo.feed(owner: ownerB))
            .every((item) => !item.containsKey('shared_gym_name')),
        isTrue,
      );
      permit = true;
      final current = await repo.feed(owner: ownerB);
      expect(current.first.containsKey('shared_gym_name'), isFalse);
      expect(current.last['shared_gym_name'], 'Canonical gym');
    },
  );

  testWidgets(
    'actual workout form defaults to public gym only after a supported approval',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      GymServices.override = FakeGyms()..saved = [storeA];
      DateTime? cutoff = DateTime.now()
          .subtract(const Duration(days: 2))
          .toUtc();
      final supabase = (await t.runAsync(() async {
        final instance = await Supabase.initialize(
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
                  ? jsonEncode(cutoff?.toIso8601String())
                  : jsonEncode({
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
        await login(instance.client, ownerA);
        return instance;
      }))!;
      SupabaseConfig.initialized = true;
      addTearDown(() async {
        SupabaseConfig.initialized = false;
        GymServices.override = null;
        await supabase.dispose();
      });
      t.view.physicalSize = const Size(420, 1300);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      WorkoutRecord? saved;
      final toggle = find.byKey(const Key('shareFriendGymSwitch'));
      Future<void> settle() async {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pumpAndSettle();
      }

      Future<void> show({TrainingPlace? place, bool past = false}) async {
        saved = null;
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: WorkoutPage(
              initialPlace: place ?? TrainingPlace.store(storeA),
              isEditing: past,
              resumeDraft: false,
              initialWorkout: WorkoutRecord(
                date: past
                    ? DateTime.now().subtract(const Duration(days: 5))
                    : DateTime.now(),
                gymName: storeA.displayName,
                gymStoreId: storeA.id,
                friendOwnerUserId: ownerA,
                sets: const [
                  RecordedSet(weight: 20, reps: 10, completed: true),
                ],
              ),
              onSave: (record) async => saved = record,
            ),
          ),
        );
        await settle();
      }

      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.tap(finder);
        await settle();
      }

      Future<WorkoutRecord> save({bool past = false}) async {
        if (!past) await tap(find.byKey(const Key('toggleSet0_1')));
        await tap(find.byKey(const Key('completeWorkoutButton')));
        return saved!;
      }

      await show();
      expect(t.widget<SwitchListTile>(toggle).value, isTrue);
      expect((await save()).friendGymChoiceStoreId, storeA.id);
      await show();
      await tap(toggle);
      expect((await save()).friendGymChoiceStoreId, isNull);

      await show(past: true);
      expect(toggle, findsNothing);
      expect((await save(past: true)).friendGymChoiceAt, isNull);
      await show(place: const TrainingPlace.home());
      expect(toggle, findsNothing);
      expect((await save()).friendGymChoiceAt, isNull);
      await show(place: const TrainingPlace.manual('Private gym'));
      expect(toggle, findsNothing);
      expect((await save()).friendGymChoiceAt, isNull);

      await show();
      expect(t.widget<SwitchListTile>(toggle).value, isTrue);
      cutoff = null;
      expect(
        (await save()).friendGymChoiceStoreId,
        isNull,
        reason: 'revocation is checked before automatic save',
      );
      await show();
      expect(toggle, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
}
