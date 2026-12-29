import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/exercise_form_catalog.dart';
import 'package:setkeep/main.dart';
import 'package:setkeep/muscle_targets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'exercise_catalog_cleanup_test.dart' show oldSet, workout, picker;

const _expected = <String, String>{
  'wide_grip_bench_press': 'weightReps',
  'reverse_grip_bench_press': 'weightReps',
  'barbell_floor_press': 'weightReps',
  'smith_close_grip_bench_press': 'weightReps',
  'single_arm_dumbbell_chest_press': 'weightReps',
  'cable_bench_press': 'weightReps',
  'neutral_grip_dumbbell_bench_press': 'weightReps',
  'wide_grip_lat_pulldown': 'weightReps',
  'yates_row': 'weightReps',
  'single_arm_landmine_row': 'weightReps',
  'smith_bent_over_row': 'weightReps',
  'barbell_pullover': 'weightReps',
  'wide_grip_pull_up': 'bodyweightReps',
  'neutral_grip_pull_up': 'bodyweightReps',
  'standing_dumbbell_shoulder_press': 'weightReps',
  'z_press': 'weightReps',
  'dumbbell_push_press': 'weightReps',
  'barbell_front_raise': 'weightReps',
  'cuban_press': 'weightReps',
  'cable_reverse_curl': 'weightReps',
  'ez_bar_reverse_preacher_curl': 'weightReps',
  'decline_dumbbell_skull_crusher': 'weightReps',
  'bodyweight_squat': 'bodyweightReps',
  'barbell_pause_squat': 'weightReps',
  'barbell_box_squat': 'weightReps',
  'zercher_squat': 'weightReps',
  'sissy_squat': 'bodyweightReps',
  'pistol_squat': 'bodyweightReps',
  'reverse_hack_squat': 'weightReps',
  'cossack_squat': 'bodyweightReps',
  'deficit_deadlift': 'weightReps',
  'barbell_stiff_leg_deadlift': 'weightReps',
  'barbell_reverse_lunge': 'weightReps',
  'dumbbell_lateral_lunge': 'weightReps',
  'b_stance_hip_thrust': 'weightReps',
  'single_leg_glute_bridge': 'bodyweightReps',
  'tibialis_raise': 'bodyweightReps',
  'power_clean': 'weightReps',
  'hang_clean': 'weightReps',
  'barbell_clean_and_jerk': 'weightReps',
  'barbell_snatch': 'weightReps',
  'kettlebell_swing': 'weightReps',
  'kettlebell_turkish_get_up': 'weightReps',
  'box_jump': 'bodyweightReps',
  'burpee': 'bodyweightReps',
  'mountain_climber': 'bodyweightReps',
  'toes_to_bar': 'bodyweightReps',
  'bear_crawl': 'cardio',
  'devil_press': 'weightReps',
  'barbell_thruster': 'weightReps',
  'jumping_jack': 'bodyweightReps',
  'shadow_boxing': 'cardio',
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomExercisePreference.exercises = [];
  });
  test('52 independently authored identities are selectable and media pending', () {
    expect(_expected, hasLength(52));
    final knownRegions = MuscleRegion.values.map((r) => r.name).toSet();
    for (final item in _expected.entries) {
      final id = item.key;
      final form = ExerciseFormCatalog.byId[id]!;
      expect(form.selectable, isTrue, reason: id);
      expect(form.canonicalExerciseId, isNull, reason: id);
      expect(form.status, 'planned', reason: id);
      expect(form.assetPath, isNull, reason: id);
      expect(form.available, isFalse, reason: id);
      expect(form.isPreview, isFalse, reason: id);
      expect(form.recordType, item.value, reason: id);
      expect(form.primaryMuscles, isNotEmpty, reason: id);
      expect({...form.primaryMuscles, ...form.secondaryMuscles}
          .every(knownRegions.contains), isTrue, reason: id);
      expect(form.primaryMuscles.toSet().intersection(form.secondaryMuscles.toSet()), isEmpty);
      expect(ExerciseFormCatalog.forName(form.exerciseName)?.exerciseId, id);
      final template = exerciseTemplates.singleWhere((e) => e.exerciseId == id);
      expect(template.matchesQuery(form.exerciseName), isTrue, reason: id);
      expect(template.matchesQuery(form.englishName!), isTrue, reason: id);
      expect(template.recordType, ExerciseRecordType.fromName(item.value), reason: id);
      expect(form.loadMode, switch (item.value) {
        'weightReps' => 'external',
        'bodyweightReps' => 'bodyweight',
        _ => 'none',
      });
      if (item.value == 'cardio') {
        expect(form.recordFields, ['duration'], reason: id);
      }
    }
    expect(ExerciseFormCatalog.byId['band_lateral_raise'], isNull);
    expect(ExerciseFormCatalog.byId['tibialis_raise']!.primaryMuscles, ['calves']);
    expect(MuscleRegion.calves.meshNames, contains('tibialis_anterior_l'));
  });

  test('representative related movements keep history and PR identities separate', () {
    const related = [
      ['bench_press', 'wide_grip_bench_press', 'reverse_grip_bench_press'],
      ['lat_pulldown', 'mag_wide', 'wide_grip_lat_pulldown'],
      ['dumbbell_shoulder_press', 'standing_dumbbell_shoulder_press', 'dumbbell_push_press'],
      ['meadows_row', 't_bar_row', 'single_arm_landmine_row'],
      ['romanian_deadlift', 'deficit_deadlift', 'barbell_stiff_leg_deadlift'],
    ];
    for (final ids in related) {
      final oldOnly = workout([oldSet(ids.first, '以前の記録', weight: 63)]);
      for (final id in ids.skip(1)) {
        final form = ExerciseFormCatalog.byId[id]!;
        expect(latestSetsForExercise([oldOnly], form.exerciseName, exerciseId: id), isEmpty);
      }
      final record = workout([
        for (var i = 0; i < ids.length; i++) oldSet(ids[i], '記録', weight: (i+1)*10.0),
      ]);
      final copy = WorkoutRecord.fromJson(jsonDecode(jsonEncode(record.toJson())));
      expect(copy.toJson(), record.toJson());
      expect(copy.exerciseGroups, hasLength(ids.length));
      for (var i=0;i<ids.length;i++) {
        final form=ExerciseFormCatalog.byId[ids[i]]!;
        final sets=latestSetsForExercise([copy], form.exerciseName, exerciseId: ids[i]);
        expect(sets.single.weight, (i+1)*10.0);
      }
    }
  });

  test('bodyweight reps and duration-only activities validate without load or distance', () {
    for (final id in ['burpee', 'jumping_jack', 'tibialis_raise']) {
      final form = ExerciseFormCatalog.byId[id]!;
      final set = RecordedSet(exerciseId: id, exerciseName: form.exerciseName,
        bodyPart: form.category, recordType: ExerciseRecordType.bodyweightReps,
        weight: 0, reps: 12, completed: true);
      expect(set.hasRequiredValues, isTrue);
      expect(RecordedSet.fromJson(set.toJson()).toJson(), set.toJson());
    }
    for (final id in ['bear_crawl', 'shadow_boxing']) {
      final form = ExerciseFormCatalog.byId[id]!;
      final set = RecordedSet(exerciseId: id, exerciseName: form.exerciseName,
        bodyPart: form.category, recordType: ExerciseRecordType.cardio,
        weight: 0, reps: 0, durationSeconds: 60, completed: true);
      expect(set.hasRequiredValues, isTrue);
      expect(RecordedSet.fromJson(set.toJson()).toJson(), set.toJson());
    }
  });

  testWidgets('new unique variant names are found in actual picker', (t) async {
    await t.pumpWidget(picker());
    await t.pumpAndSettle();
    for (final id in [
      'wide_grip_bench_press', 'standing_dumbbell_shoulder_press',
      'tibialis_raise', 'shadow_boxing',
    ]) {
      await t.enterText(find.byKey(const Key('exerciseSearchField')),
        ExerciseFormCatalog.byId[id]!.exerciseName);
      await t.pumpAndSettle();
      expect(find.byKey(Key('selectExercise$id')), findsOneWidget);
    }
    expect(t.takeException(), isNull);
  });
}
