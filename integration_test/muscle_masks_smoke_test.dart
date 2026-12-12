// Dedicated simulator-only fixture: no authentication, preferences, or network.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:setkeep/exercise_form_catalog.dart';
import 'package:setkeep/main.dart';
import 'package:setkeep/muscle_targets.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('native target masks and video-less detail survive reopening', (
    tester,
  ) async {
    Future<void> show(Widget child) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(debugShowCheckedModeBanner: false, home: child),
      );
      await tester.pump();
    }

    Future<void> captureRedMask(String name) async {
      var redPixels = 0;
      for (var attempt = 0; attempt < 15; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        binding.scheduleFrame();
        await tester.pump();
        final png = await binding.takeScreenshot(name);
        final codec = await ui.instantiateImageCodec(Uint8List.fromList(png));
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final rect = tester.getRect(
          find.byKey(const ValueKey('body-tab-continuous')),
        );
        final scale =
            image.width /
            (tester.view.physicalSize.width / tester.view.devicePixelRatio);
        redPixels = 0;
        for (
          var y = (rect.top * scale).ceil().clamp(0, image.height - 1);
          y < (rect.bottom * scale).floor().clamp(0, image.height);
          y += 3
        ) {
          for (
            var x = (rect.left * scale).ceil().clamp(0, image.width - 1);
            x < (rect.right * scale).floor().clamp(0, image.width);
            x += 3
          ) {
            final index = (y * image.width + x) * 4;
            final r = data.getUint8(index),
                g = data.getUint8(index + 1),
                b = data.getUint8(index + 2);
            if (r > 80 && r > g * 1.3 && r > b * 1.3) redPixels++;
          }
        }
        image.dispose();
        codec.dispose();
        if (redPixels > 20) break;
      }
      expect(
        redPixels,
        greaterThan(20),
        reason: '$name must show real native target pixels',
      );
      expect(tester.takeException(), isNull);
      debugPrint('QA_NATIVE_MASK $name redSamples=$redPixels');
    }

    for (final region in [
      MuscleRegion.lateralDeltoid,
      MuscleRegion.erectorSpinae,
    ]) {
      await show(
        Scaffold(
          body: Center(
            child: SizedBox(
              height: 520,
              child: MuscleMannequinView(scores: {region: 1}),
            ),
          ),
        ),
      );
      if (region == MuscleRegion.lateralDeltoid) {
        await captureRedMask('lateral_front');
      }
      await tester.tap(find.byKey(const Key('muscleMannequinFrame')));
      await tester.pump();
      await captureRedMask('${region.name}_back');
    }
    for (var reopen = 0; reopen < 2; reopen++) {
      final form = ExerciseFormCatalog.byId['dy_row']!;
      await show(
        ExerciseMuscleDetailPage(exercise: ExerciseTemplate.fromForm(form)),
      );
      expect(find.byKey(const Key('exerciseMuscleModel3D')), findsOneWidget);
      expect(find.byKey(const Key('exerciseFormUnavailable')), findsNothing);
      await captureRedMask('video_less_dy_row_$reopen');
    }
  });
}
