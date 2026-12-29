import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/exercise_form_catalog.dart';
import 'package:setkeep/exercise_media.dart';
import 'package:setkeep/talktofit_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('three exact candidates agree with build manifest and existing media', () {
    final manifest = jsonDecode(
      File('tool/talktofit_preview/samples.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final rows = manifest['samples'] as List<dynamic>;
    expect(TalkToFitPreviewCatalog.samples.length, 3);
    for (final row in rows) {
      final sample = TalkToFitPreviewCatalog.forExerciseId(row['exerciseId']);
      expect(sample, isNotNull);
      expect(sample!.clipId, row['clipId']);
      expect(ExerciseFormCatalog.byId[sample.exerciseId], isNotNull);
    }
    expect(ExerciseMediaCatalog.entries.length, 121);
    expect(
      ExerciseMediaCatalog.forExerciseId('bench_press')!.provider,
      'vital_animations',
    );
    expect(
      ExerciseMediaCatalog.forExerciseId('wall_sit')!.provider,
      'setkeep_original',
    );
    expect(
      ExerciseMediaCatalog.forExerciseId('plate_loaded_bench_press'),
      isNull,
    );
    for (final excluded in [
      'split_squat',
      'plate_loaded_standing_shoulder_press',
      'plate_loaded_chest_press',
      'smith_bench_press',
      'ベンチプレス',
      'barbell-bench-press',
      null,
    ]) {
      expect(TalkToFitPreviewCatalog.forExerciseId(excluded), isNull);
    }
  });

  testWidgets('disabled flag hides opt-in and does not look for an asset', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TalkToFitPreviewButton(
            exerciseId: 'bench_press',
            exerciseTitle: 'ベンチプレス',
            enabled: false,
            assetAvailable: (_) async {
              calls++;
              return true;
            },
          ),
        ),
      ),
    );
    expect(calls, 0);
    expect(find.byKey(const Key('talkToFitPreviewButton')), findsNothing);
  });

  testWidgets('missing local HTML hides preview instead of replacing video', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TalkToFitPreviewButton(
            exerciseId: 'wall_sit',
            exerciseTitle: 'ウォールシット',
            enabled: true,
            assetAvailable: (_) async => false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('talkToFitPreviewButton')), findsNothing);
  });

  testWidgets('only staged exact candidate exposes the preview button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TalkToFitPreviewButton(
            exerciseId: 'wall_sit',
            exerciseTitle: 'ウォールシット',
            enabled: true,
            assetAvailable: (_) async => true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('talkToFitPreviewButton')), findsOneWidget);
  });
}
