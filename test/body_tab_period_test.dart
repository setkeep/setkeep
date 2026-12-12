import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/main.dart';
import 'package:setkeep/muscle_targets.dart';

void main() {
  for (final scenario in [
    (width: 390.0, scale: 1.0, locale: const Locale('ja'), oneRow: true),
    (width: 320.0, scale: 1.0, locale: const Locale('ja'), oneRow: false),
    (width: 320.0, scale: 2.0, locale: const Locale('en'), oneRow: false),
  ]) {
    testWidgets('heatmap period sizes and spacing remain stable at $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = Size(scenario.width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          locale: scenario.locale,
          supportedLocales: const [Locale('ja'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scenario.scale)),
            child: child!,
          ),
          home: const Scaffold(body: BodyMapPage(history: [])),
        ),
      );
      await tester.pumpAndSettle();
      final buttons = [
        for (final period in MuscleMapPeriod.values)
          find.byKey(Key('musclePeriod${period.name}')),
      ];
      final initial = buttons.map(tester.getRect).toList();
      final painted = [
        for (final button in buttons)
          find.descendant(of: button, matching: find.byType(Ink)),
      ];
      final inkSizes = painted.map(tester.getSize).toList();
      expect(inkSizes.toSet(), hasLength(1));
      final first = initial.first;
      for (final rect in initial) {
        expect(rect.width, closeTo(first.width, 0.01));
        expect(rect.height, closeTo(first.height, 0.01));
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));
      }
      if (scenario.oneRow) {
        expect(initial.map((rect) => rect.top).toSet(), hasLength(1));
      }
      for (var i = 1; i < initial.length; i++) {
        final current = initial[i];
        final previous = initial[i - 1];
        if (current.top == previous.top) {
          expect(current.left - previous.right, closeTo(6, 0.01));
        } else {
          expect(current.top - previous.bottom, closeTo(6, 0.01));
          expect(current.left, closeTo(first.left, 0.01));
        }
      }
      for (var i = 0; i < buttons.length; i++) {
        await tester.tap(buttons[i]);
        await tester.pumpAndSettle();
        expect(buttons.map(tester.getRect).toList(), initial);
        expect(painted.map(tester.getSize).toList(), inkSizes);
        for (var j = 0; j < buttons.length; j++) {
          expect(tester.widget<ChoiceChip>(buttons[j]).selected, j == i);
          final mark = find.descendant(
            of: buttons[j],
            matching: find.byIcon(Icons.check),
          );
          expect(mark, j == i ? findsOneWidget : findsNothing);
          final label = find.descendant(
            of: buttons[j],
            matching: find.byType(Text),
          );
          final labelRect = tester.getRect(label);
          final contentRect = j == i
              ? labelRect.expandToInclude(tester.getRect(mark))
              : labelRect;
          expect(contentRect.center.dx, closeTo(initial[j].center.dx, .1));
          expect(contentRect.center.dy, closeTo(initial[j].center.dy, .1));
        }
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets(
    'all five periods recalculate counts and normalized model scores',
    (tester) async {
      final now = DateTime.now();
      final history = [
        for (final day in [15, 60, 120, 240])
          WorkoutRecord(
            date: now.subtract(Duration(days: day)),
            sets: [
              for (var i = 0; i < day; i++)
                RecordedSet(
                  exerciseName: 'QA',
                  bodyPart: '胸',
                  weight: 20,
                  reps: 10,
                  completed: true,
                ),
              for (var i = 0; i < day ~/ 3; i++)
                RecordedSet(
                  exerciseName: 'QA',
                  bodyPart: '脚',
                  weight: 20,
                  reps: 10,
                  completed: true,
                ),
              RecordedSet(
                exerciseName: 'ignored',
                bodyPart: '腕',
                weight: 20,
                reps: 10,
                completed: false,
              ),
            ],
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: BodyMapPage(history: history)),
        ),
      );
      for (final period in MuscleMapPeriod.values) {
        final chip = find.byKey(Key('musclePeriod${period.name}'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        final model = tester.widget<MuscleMannequinView>(
          find.byType(MuscleMannequinView),
        );
        final counts = bodyPartSetCounts(history, period, now: now);
        expect(model.fallbackBodyPartCounts, counts);
        expect(
          model.scores[MuscleRegion.pectoralisMajor],
          period == MuscleMapPeriod.week ? 0 : 1,
        );
        expect(
          model.scores[MuscleRegion.quadriceps],
          period == MuscleMapPeriod.week ? 0 : 1 / 3,
        );
        expect(model.scores[MuscleRegion.triceps], 0);
      }
    },
  );
}
