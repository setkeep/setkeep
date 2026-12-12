import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/design/family_theme.dart';
import 'package:setkeep/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  var fontsLoaded = false;
  Future<GlobalKey> open(
    WidgetTester t,
    double width, {
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 44);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    if (!fontsLoaded) {
      await t.runAsync(() async {
        await (FontLoader('SetkeepNotoSansJP')
              ..addFont(rootBundle.load('assets/fonts/SetkeepNotoSansJP.ttf')))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      fontsLoaded = true;
    }
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: familyTheme(),
          locale: const Locale('ja'),
          supportedLocales: const [Locale('ja'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: ProfilePage(
              selectedGym: null,
              history: const [],
              onSyncRequested: () async => 0,
              workoutTemplates: const [],
              bodyWeights: const [],
              onBackupImported: (_) async => 0,
              restTimerEnabled: true,
              restTimerSeconds: 60,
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
    final entry = find.byKey(const Key('backupDataManagementButton'));
    await t.scrollUntilVisible(
      entry,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(entry);
    await t.pumpAndSettle();
    await t.tap(entry);
    await t.pumpAndSettle();
    expect(find.byType(BackupDataManagementPage), findsOneWidget);
    return key;
  }

  for (final width in [390.0, 384.0, 320.0]) {
    testWidgets('backup reference proportions at ${width.toInt()} dp', (
      t,
    ) async {
      final key = await open(t, width, scale: width == 320 ? 2 : 1);
      final title = find.byKey(const Key('backupDataManagementTitle'));
      expect(t.widget<Text>(title).data, 'バックアップ・データ管理');
      expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
      expect(t.getRect(title).center.dx, closeTo(width / 2, 0.1));

      final local = t.getRect(find.byKey(const Key('localBackupSection')));
      final cloud = t.getRect(find.byKey(const Key('cloudBackupSection')));
      expect(local.left, closeTo(width * 0.05, 0.01));
      expect(local.right, closeTo(width * 0.95, 0.01));
      expect(cloud.left, local.left);
      expect(cloud.right, local.right);
      expect(cloud.top - local.bottom, 20);
      expect(find.byIcon(Icons.check_circle_outline_rounded), findsNWidgets(2));
      expect(find.text('機種変更や端末の紛失時でもデータを復元できる'), findsOneWidget);
      expect(find.text('複数の端末でデータを共有できる'), findsOneWidget);
      if (width >= 384) {
        for (final text in [
          'トレーニングデータをファイルに保存・共有',
          'バックアップファイルからデータを復元',
          '機種変更や端末の紛失時でもデータを復元できる',
        ]) {
          final paragraph = t.renderObject<RenderParagraph>(find.text(text));
          expect(
            paragraph.size.height,
            closeTo(paragraph.getMaxIntrinsicHeight(double.infinity), 0.1),
          );
        }
      }
      final button = find.byKey(const Key('cloudBackupButton'));
      expect(t.widget<FilledButton>(button).onPressed, isNull);
      expect(find.text('Premium限定・現在準備中'), findsOneWidget);
      expect(t.takeException(), isNull);

      final output = Platform.environment['SETKEEP_BACKUP_PREVIEW_FILE'];
      if (output == null || width != 384) return;
      await t.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File(output).writeAsBytes(png.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    });
  }
}
