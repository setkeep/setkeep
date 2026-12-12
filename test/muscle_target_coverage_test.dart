import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/exercise_form_catalog.dart';
import 'package:setkeep/muscle_targets.dart';

void main() {
  test('legacy side raise names keep the same lateral target', () {
    final profile = muscleProfileForExercise('サイドレイズ', '肩');
    expect(profile.primary, [MuscleRegion.lateralDeltoid]);
    expect(profile.secondary, [MuscleRegion.trapezius]);
  });

  test('catalog primary and secondary targets never silently disappear', () {
    final known = MuscleRegion.values.map((region) => region.name).toSet();
    for (final form in ExerciseFormCatalog.byId.values) {
      expect(known, containsAll(form.primaryMuscles), reason: form.exerciseId);
      expect(
        known,
        containsAll(form.secondaryMuscles),
        reason: form.exerciseId,
      );
      final profile = muscleProfileForExercise(
        form.exerciseName,
        form.category,
        exerciseId: form.exerciseId,
      );
      expect(
        profile.primary.map((region) => region.name).toSet(),
        form.primaryMuscles.toSet(),
        reason: form.exerciseId,
      );
      expect(
        profile.secondary.map((region) => region.name).toSet(),
        form.secondaryMuscles.toSet(),
        reason: form.exerciseId,
      );
    }
  });
}
