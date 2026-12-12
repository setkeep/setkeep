import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/main.dart';
import 'package:setkeep/design/family_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/legal_consent_fixture.dart';
import 'support/signed_in_auth.dart';

const counts = {'背中': 4, '胸': 1, '肩': 2, '脚': 3};

void main() {
  var loaded = false;
  const appLinkEvents = MethodChannel('com.llfbandit.app_links/events');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinkEvents, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinkEvents, null);
  });
  for (final scenario in [(384.0, 1.0), (320.0, 2.0)]) {
    testWidgets('heatmap reference geometry and flip at $scenario', (t) async {
      final (width, scale) = scenario;
      t.view.physicalSize = Size(width, 844);
      t.view.devicePixelRatio = 1;
      t.view.padding = const FakeViewPadding(top: 32, bottom: 20);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPadding);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({
        'onboarding_completed': true,
        'legal_consent': acceptedLegalConsentJson,
        'workout_history': jsonEncode([
          WorkoutRecord(
            date: DateTime.now(),
            sets: [
              for (final entry in counts.entries)
                for (var i = 0; i < entry.value; i++)
                  RecordedSet(
                    exerciseName: 'サンプル ${entry.key}',
                    bodyPart: entry.key,
                    weight: 32.5,
                    reps: 10,
                    completed: true,
                  ),
            ],
          ).toJson(),
        ]),
      });
      if (!loaded) {
        await t.runAsync(() async {
          await (FontLoader(
                'SetkeepNotoSansJP',
              )..addFont(rootBundle.load('assets/fonts/SetkeepNotoSansJP.ttf')))
              .load();
          await (FontLoader(
                '.SF Pro Display',
              )..addFont(rootBundle.load('assets/fonts/SetkeepNotoSansJP.ttf')))
              .load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
        loaded = true;
      }
      final composite = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: composite,
          child: scale == 1
              ? const SetkeepApp(auth: SignedInTestAuth())
              : MaterialApp(
                  theme: familyTheme(),
                  locale: const Locale('ja'),
                  supportedLocales: const [Locale('ja')],
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  home: Scaffold(
                    body: BodyMapPage(
                      history: decodeWorkoutHistory(
                        (await SharedPreferences.getInstance()).getString(
                          'workout_history',
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      );
      await t.pumpAndSettle();
      if (scale == 1) {
        await t.tap(find.byKey(const ValueKey('selectedTab2')));
        await t.pumpAndSettle();
      }

      final panel = t.getRect(find.byKey(const Key('muscleModel3D')));
      expect(panel.left, closeTo(width * .03, .01));
      expect(panel.right, closeTo(width * .97, .01));
      final rule = t.getRect(find.byKey(const Key('heatmapSummaryRule')));
      expect(rule.width, lessThan(panel.width * .7));
      final frame = find.byKey(const Key('muscleMannequinFrame'));
      final viewport = t.getRect(frame);
      expect(viewport.left, panel.left);
      expect(viewport.right, panel.right);
      expect(viewport.bottom, panel.bottom);
      if (scale == 1) {
        expect(panel.height / panel.width, closeTo(.93, .03));
        expect(
          find.byKey(const Key('muscleCount胸')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('muscleCount腕')).hitTestable(),
          findsOneWidget,
        );
      }
      expect(find.text('10セット'), findsOneWidget);
      expect(find.text('3,250kg'), findsOneWidget);
      expect(t.getSemantics(frame).value, '正面');

      final dir = Platform.environment['SETKEEP_HEATMAP_PREVIEW_DIR'];
      Future<void> capture(String angle) async {
        if (dir == null || scale != 1) return;
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 180)),
        );
        await t.pumpAndSettle();
        await t.runAsync(() async {
          final boundary =
              composite.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final actual = await boundary.toImage(pixelRatio: 2);
          final codec = await ui.instantiateImageCodec(
            await File('$dir/$angle.png').readAsBytes(),
          );
          final model = (await codec.getNextFrame()).image;
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          canvas.drawImage(actual, Offset.zero, Paint());
          final dest = Rect.fromLTRB(
            viewport.left * 2,
            viewport.top * 2,
            viewport.right * 2,
            viewport.bottom * 2,
          );
          canvas.save();
          final clip = Rect.fromLTRB(
            panel.left * 2,
            panel.top * 2,
            panel.right * 2,
            panel.bottom * 2,
          );
          canvas.clipRRect(
            RRect.fromRectAndRadius(clip, const Radius.circular(36)),
          );
          canvas.drawRect(dest, Paint()..color = const Color(0xFF090C0E));
          canvas.drawImageRect(
            model,
            Offset.zero & Size(model.width.toDouble(), model.height.toDouble()),
            dest,
            Paint()..filterQuality = FilterQuality.high,
          );
          canvas.restore();
          final picture = recorder.endRecording();
          final result = await picture.toImage(actual.width, actual.height);
          try {
            final bytes = (await result.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await File('$dir/SETKEEP_筋肉ヒートマップ_$angle.png')
                .writeAsBytes(bytes.buffer.asUint8List());
          } finally {
            result.dispose();
            picture.dispose();
            model.dispose();
            codec.dispose();
            actual.dispose();
          }
        });
      }

      await capture('front');
      await t.tapAt(Offset(viewport.center.dx, viewport.top + 40));
      await t.pumpAndSettle();
      expect(t.getSemantics(frame).value, '背面');
      await capture('back');
      await t.tapAt(Offset(viewport.center.dx, viewport.top + 40));
      await t.pumpAndSettle();
      expect(t.getSemantics(frame).value, '正面');
      expect(t.takeException(), isNull);
    });
  }
}
