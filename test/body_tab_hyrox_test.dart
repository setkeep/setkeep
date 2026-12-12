import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/body_tab_colors.dart';
import 'package:setkeep/exercise_form_catalog.dart';
import 'package:setkeep/main.dart';
import 'package:setkeep/muscle_targets.dart';

void main() {
  final stations = ExerciseFormCatalog.entries
      .where((form) => form.category == 'HYROX')
      .toList();
  test('all eight HYROX stations use the exact catalog muscle masks', () {
    expect(stations, hasLength(8));
    for (final station in stations) {
      expect(station.primaryMuscles, isNotEmpty, reason: station.exerciseId);
      expect(station.secondaryMuscles, isNotEmpty, reason: station.exerciseId);
      final byId = bodyTabRelativeIntensities(
        {},
        hyrox: [(id: station.exerciseId, name: 'stale display name')],
      );
      final byLegacyName = bodyTabRelativeIntensities(
        {},
        hyrox: [(id: null, name: station.exerciseName)],
      );
      expect(byLegacyName, byId, reason: station.exerciseId);
      for (final muscle in MuscleRegion.values) {
        final expected = station.primaryMuscles.contains(muscle.name)
            ? 1.0
            : station.secondaryMuscles.contains(muscle.name)
            ? .35
            : .0;
        expect(
          byId[muscle],
          closeTo(expected, 1e-10),
          reason: '${station.exerciseId} / ${muscle.name}',
        );
        expect(
          bodyTabMaterialColor(byId[muscle]!),
          bodyTabMaterialColor(expected),
        );
      }
    }
  });

  test('unknown or non-HYROX forms do not add color to strength records', () {
    const counts = {'胸': 2, '肩': 1, '有酸素': 27};
    final baseline = bodyTabRelativeIntensities(counts);
    final combined = bodyTabRelativeIntensities(
      counts,
      hyrox: const [
        (id: 'custom', name: 'ウォールボール'),
        (id: null, name: 'ベンチプレス'),
        (id: null, name: 'not an exercise'),
      ],
    );
    expect(combined, baseline);
    expect(combined[MuscleRegion.pectoralisMajor], 1);
    expect(combined[MuscleRegion.anteriorDeltoid], .5);
    expect(combined[MuscleRegion.quadriceps], 0);
  });

  testWidgets('BodyMapPage uses only finished HYROX within the viewed period', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 1250);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    RecordedSet record(
      String id, {
      bool completed = true,
      double distance = .07,
      int reps = 0,
    }) {
      final form = ExerciseFormCatalog.byId[id]!;
      return RecordedSet(
        exerciseId: id,
        exerciseName: form.exerciseName,
        bodyPart: form.category,
        recordType: ExerciseRecordType.fromName(form.recordType),
        distanceKm: distance,
        durationSeconds: 72,
        weight: 6,
        reps: reps,
        completed: completed,
      );
    }

    final now = DateTime.now();
    final history = [
      WorkoutRecord(
        date: now.subtract(const Duration(days: 1)),
        sets: [
          const RecordedSet(weight: 75, reps: 8, completed: true),
          record('hyrox_ski_erg', distance: 9),
          record('hyrox_sled_push', completed: false),
        ],
      ),
      WorkoutRecord(
        date: now.subtract(const Duration(days: 16)),
        sets: [record('hyrox_wall_ball', reps: 100)],
      ),
      WorkoutRecord(
        date: now.subtract(const Duration(days: 400)),
        sets: [record('hyrox_sled_push')],
      ),
    ];
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        supportedLocales: const [Locale('ja')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: BodyMapPage(history: history)),
      ),
    );
    await t.pumpAndSettle();
    Map<MuscleRegion, double> scores() =>
        t.widget<MuscleMannequinView>(find.byType(MuscleMannequinView)).scores;
    String? count(String name) =>
        t.widget<Text>(find.byKey(Key('muscleCount$name'))).data;

    expect(scores()[MuscleRegion.latissimusDorsi], 1);
    expect(scores()[MuscleRegion.triceps], 1);
    expect(scores()[MuscleRegion.pectoralisMajor], 1);
    expect(scores()[MuscleRegion.rectusAbdominis], .35);
    expect(scores()[MuscleRegion.gluteus], .35);
    expect(scores()[MuscleRegion.quadriceps], 0);
    expect(scores()[MuscleRegion.calves], 0);
    expect(count('胸'), '1セット');
    expect(count('背中'), '0セット');
    expect(count('脚'), '0セット');
    expect(count('有酸素'), '0 km');
    final modelCard = find.byKey(const Key('muscleModel3D'));
    expect(
      find.descendant(of: modelCard, matching: find.text('1セット')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: modelCard, matching: find.text('600kg')),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('musclePeriodmonth')));
    await t.pumpAndSettle();
    expect(scores()[MuscleRegion.quadriceps], greaterThan(0));
    expect(scores()[MuscleRegion.anteriorDeltoid], greaterThan(0));
    expect(scores()[MuscleRegion.calves], 0);
    expect(count('脚'), '0セット');
    expect(
      find.descendant(of: modelCard, matching: find.text('2セット')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: modelCard, matching: find.text('1,200kg')),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('musclePeriodyear')));
    await t.pumpAndSettle();
    expect(scores()[MuscleRegion.calves], 0);
    expect(t.takeException(), isNull);
  });
}
