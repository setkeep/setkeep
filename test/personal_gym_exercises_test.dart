import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/gym/gym_pages.dart';
import 'package:setkeep/gym/gym_repository.dart';
import 'package:setkeep/gym/personal_gym_exercises.dart';
import 'package:setkeep/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gym_integration_test.dart' show FakeGyms, storeA, storeB;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkoutUiPreference.completionCheckEnabled = false;
    WorkoutUiPreference.workoutTimerEnabled = false;
    WorkoutUiPreference.workoutDurationEnabled = false;
    RestTimerPreference.enabled = false;
  });
  tearDown(() {
    GymServices.override = null;
    WorkoutUiPreference.completionCheckEnabled = true;
    WorkoutUiPreference.workoutTimerEnabled = true;
    WorkoutUiPreference.workoutDurationEnabled = true;
    RestTimerPreference.enabled = true;
  });

  test(
    'private supplement is isolated by profile, branch and definition',
    () async {
      expect(PersonalGymExercises.placeKey(), isNull);
      const machine = 'lat_pulldown';
      final changes = await Future.wait([
        PersonalGymExercises.add('user-a', 'store:a', [
          machine,
          'dumbbell_curl',
          'invented',
        ]),
        PersonalGymExercises.add('user-a', 'store:a', [machine]),
      ]);
      expect(changes, [
        {machine},
        <String>{},
      ]);
      expect(await PersonalGymExercises.read('user-a', 'store:a'), {machine});
      expect(await PersonalGymExercises.read('user-b', 'store:a'), isEmpty);
      expect(await PersonalGymExercises.read(null, 'store:a'), isEmpty);
      expect(await PersonalGymExercises.read('user-a', 'store:b'), isEmpty);
      expect(await PersonalGymExercises.read('user-a', 'custom:a'), isEmpty);
      await PersonalGymExercises.remove('user-a', 'store:a', machine);
      expect(await PersonalGymExercises.read('user-a', 'store:a'), isEmpty);
    },
  );

  for (final switchBranch in [false, true]) {
    testWidgets('select from all and save at branch; switch=$switchBranch', (
      t,
    ) async {
      final repo = FakeGyms()..saved = [storeA, storeB];
      GymServices.override = repo;
      WorkoutRecord? saved;
      await t.pumpWidget(
        MaterialApp(
          home: WorkoutPage(
            gymName: '自宅',
            onSave: (record) async {
              saved = record;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String key) async {
        final found = find.byKey(Key(key));
        await Scrollable.ensureVisible(t.element(found), alignment: 0.45);
        await t.tap(found);
        await t.pumpAndSettle();
      }

      await tap('workoutGymButton');
      await tap('selectRegisteredPlacea');
      await tap('addExerciseButton');
      await t.enterText(
        find.byKey(const Key('exerciseSearchField')),
        'ラットプルダウン',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await tap('selectExerciselat_pulldown');
      await tap('addSelectedExercises');
      expect(await PersonalGymExercises.read(null, 'store:a'), isEmpty);
      if (switchBranch) {
        t
            .widget<ListTile>(find.byKey(const Key('workoutGymButton')))
            .onTap!
            .call();
        await t.pumpAndSettle();
        await tap('selectRegisteredPlaceb');
      }
      await tap('completeWorkoutButton');
      for (var i = 0; i < 25 && find.text('トレーニング完了').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 80));
      }
      expect(find.text('トレーニング完了'), findsOneWidget);
      expect(saved?.gymStoreId, switchBranch ? 'b' : 'a');
      expect(saved?.sets.single.exerciseId, 'lat_pulldown');
      expect(
        await PersonalGymExercises.read(null, 'store:a'),
        switchBranch ? isEmpty : {'lat_pulldown'},
      );
      expect(await PersonalGymExercises.read(null, 'store:b'), isEmpty);
      expect(repo.reports, isEmpty);
      await t.pumpWidget(
        MaterialApp(home: GymStoreEquipmentPage(store: storeA)),
      );
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('personalGymExerciselat_pulldown')),
        switchBranch ? findsNothing : findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }
}
