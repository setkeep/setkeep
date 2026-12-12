import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/design/family_theme.dart';
import 'package:setkeep/gym/gym_repository.dart';
import 'package:setkeep/gym/training_place_preference.dart';
import 'package:setkeep/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gym_integration_test.dart' show FakeGyms;

void main() {
  testWidgets(
    'My Page opens reference-sized training places and preserves actions',
    (t) async {
      const usual = GymStore(
        id: 'preview-a',
        chainName: 'KANEKIN FITNESS GYM',
        name: '松戸店',
        city: '松戸市',
      );
      const other = GymStore(
        id: 'preview-b',
        chainName: 'FIT-EASY',
        name: 'アクロスプラザ北柏店',
        city: '柏市',
      );
      final repo = FakeGyms()..saved = [usual, other];
      GymServices.override = repo;
      addTearDown(() => GymServices.override = null);
      SharedPreferences.setMockInitialValues({'profile_display_name': 'プレビュー'});
      await TrainingPlacePreference.save(TrainingPlace.store(usual));
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      final out = Platform.environment['SETKEEP_PLACE_PREVIEW'];
      if (out != null) {
        await t.runAsync(() async {
          await (FontLoader(
                'SetkeepNotoSansJP',
              )..addFont(rootBundle.load('assets/fonts/SetkeepNotoSansJP.ttf')))
              .load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ja'),
            supportedLocales: const [Locale('ja'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: familyTheme(),
            home: Scaffold(
              body: ProfilePage(
                selectedGym: null,
                history: const [],
                onSyncRequested: () async => 0,
                workoutTemplates: const [],
                bodyWeights: const [],
                onBackupImported: (_) async => 0,
                restTimerEnabled: true,
                restTimerSeconds: 90,
                completionCheckEnabled: true,
                workoutTimerEnabled: true,
                workoutDurationEnabled: true,
                onRestTimerEnabledChanged: (_) {},
                onRestTimerSecondsChanged: (_) {},
                onCompletionCheckEnabledChanged: (_) {},
                onWorkoutTimerEnabledChanged: (_) {},
                onWorkoutDurationEnabledChanged: (_) {},
                onCustomExercisesChanged: () {},
                onWorkoutTemplatesChanged: (_) async {},
                onSelectedGymChanged: (_) async {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final entry = find.byKey(const Key('registeredGymsButton'));
      await t.ensureVisible(entry);
      await t.tap(entry);
      await t.pumpAndSettle();
      final card = find.byKey(const Key('preferredTrainingPlaceCard'));
      final add = find.byKey(const Key('registerGymButton'));
      final home = find.byKey(const Key('trainingPlaceHome'));
      final setHome = find.byKey(const Key('defaultTrainingPlaceHome'));
      final setOther = find.byKey(const Key('defaultTrainingPlacepreview-b'));
      final check = find.byKey(const Key('preferredTrainingPlaceBadge'));
      final equipment = find.descendant(
        of: card,
        matching: find.text('設備を見る  ›'),
      );
      expect(t.getTopLeft(card).dx, closeTo(9.56, 1));
      expect(t.getSize(card).width, closeTo(371, 1));
      expect(t.getSize(add).width, closeTo(362, 2));
      expect(t.getSize(setOther).width, closeTo(137, 2));
      expect(t.getCenter(setHome).dy, closeTo(t.getCenter(home).dy, 1));
      expect(t.getCenter(check).dy, lessThan(t.getCenter(equipment).dy));
      expect(t.takeException(), isNull);

      if (out != null) {
        await t.runAsync(() async {
          final box =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await box.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(out).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.tap(equipment);
      await t.pumpAndSettle();
      expect(find.text(usual.displayName), findsWidgets);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(setOther);
      await t.pumpAndSettle();
      expect((await TrainingPlacePreference.load()).storeId, other.id);
      await t.tap(find.byKey(const Key('removeRegisteredGympreview-b')));
      await t.pumpAndSettle();
      await t.tap(find.text('利用場所から削除'));
      await t.pumpAndSettle();
      expect(repo.saved.map((gym) => gym.id), [usual.id]);
      expect((await TrainingPlacePreference.load()).isHome, isTrue);
      expect(t.takeException(), isNull);
    },
  );
}
