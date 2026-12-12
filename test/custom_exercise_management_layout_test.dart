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

const referenceExamples = [
  ExerciseTemplate(
    exerciseId: 'custom-preview1',
    name: 'テスト',
    bodyPart: '胸',
    equipment: 'マシン',
    startWeight: 10,
    startReps: 10,
  ),
  ExerciseTemplate(
    exerciseId: 'custom-preview2',
    name: 'ケーブルフライ',
    bodyPart: '胸',
    equipment: 'ケーブル',
    startWeight: 15,
    startReps: 12,
  ),
  ExerciseTemplate(
    exerciseId: 'custom-preview3',
    name: 'ブルガリアンスクワット',
    bodyPart: '脚',
    equipment: 'ダンベル',
    startWeight: 8,
    startReps: 10,
  ),
];
const galaxyExample = ExerciseTemplate(
  exerciseId: 'custom-preview4',
  name: 'スタンディング チェストプレス',
  bodyPart: '胸',
  equipment: 'プレートロード',
  startWeight: 60,
  startReps: 10,
);

void main() {
  var loaded = false;
  Future<GlobalKey> enter(
    WidgetTester t,
    double width,
    List<ExerciseTemplate> exercises, {
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    CustomExercisePreference.exercises = exercises;
    addTearDown(() => CustomExercisePreference.exercises = []);
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 44);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    if (!loaded) {
      await t.runAsync(() async {
        await (FontLoader('SetkeepNotoSansJP')
              ..addFont(rootBundle.load('assets/fonts/SetkeepNotoSansJP.ttf')))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      loaded = true;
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
          home: TrainingSettingsPage(
            completionCheckEnabled: true,
            workoutTimerEnabled: true,
            workoutDurationEnabled: true,
            restTimerEnabled: true,
            restTimerSeconds: 60,
            workoutTemplates: const [],
            onCompletionCheckEnabledChanged: (_) {},
            onWorkoutTimerEnabledChanged: (_) {},
            onWorkoutDurationEnabledChanged: (_) {},
            onRestTimerEnabledChanged: (_) {},
            onRestTimerSecondsChanged: (_) {},
            onWorkoutTemplatesChanged: (_) async {},
            onCustomExercisesChanged: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final nav = find.byKey(const Key('customExerciseManagementButton'));
    await t.scrollUntilVisible(
      nav,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(nav);
    await t.pumpAndSettle();
    await t.tap(nav);
    await t.pumpAndSettle();
    expect(find.byType(CustomExerciseManagementPage), findsOneWidget);
    return key;
  }

  Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
    final path = Platform.environment['SETKEEP_CUSTOM_EXERCISE_PREVIEW_DIR'];
    if (path == null) return;
    await t.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File('$path/$name.png').writeAsBytes(png.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  testWidgets('reference exercises in the actual management route', (t) async {
    final key = await enter(t, 390, referenceExamples);
    final cards = List.generate(
      3,
      (i) => t.getRect(find.byKey(Key('customExercise$i'))),
    );
    expect(cards.map((card) => card.height), everyElement(67));
    expect(cards[0].left, 12);
    expect(cards[0].width, 366);
    expect(cards[1].top - cards[0].bottom, 8);
    expect(cards[2].top - cards[1].bottom, 8);
    expect(t.getCenter(find.byTooltip('テストを編集')).dy, cards[0].center.dy);
    expect(t.getCenter(find.byTooltip('テストを削除')).dy, cards[0].center.dy);
    await capture(t, key, 'SETKEEP_カスタム種目管理_見本3種目');
    expect(t.takeException(), isNull);
  });

  testWidgets('Galaxy long exercise in the actual management route', (t) async {
    final key = await enter(t, 384, [galaxyExample]);
    final title = find.byKey(const Key('customExerciseManagementTitle'));
    final titleText = t.widget<Text>(title);
    expect(titleText.data, 'カスタム種目管理');
    expect(titleText.overflow, isNot(TextOverflow.ellipsis));
    expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
    expect(
      t.getRect(title).right,
      lessThanOrEqualTo(
        t.getTopLeft(find.byKey(const Key('addCustomExerciseButton'))).dx,
      ),
    );
    final nameStart = find.text('スタンディング');
    final nameEnd = find.text('チェストプレス');
    expect(t.getTopLeft(nameStart).dx, t.getTopLeft(nameEnd).dx);
    expect(t.getTopLeft(nameStart).dy, lessThan(t.getTopLeft(nameEnd).dy));
    final equipment = find.text('プレートロード');
    final reps = find.text('60kg × 10回');
    final equipmentBox = t.renderObject<RenderParagraph>(equipment);
    final repsBox = t.renderObject<RenderParagraph>(reps);
    expect(
      equipmentBox.size.height,
      closeTo(equipmentBox.getMaxIntrinsicHeight(double.infinity), 0.1),
    );
    expect(
      repsBox.size.height,
      closeTo(repsBox.getMaxIntrinsicHeight(double.infinity), 0.1),
    );
    await capture(t, key, 'SETKEEP_カスタム種目管理_Galaxyの長い種目');
    expect(t.takeException(), isNull);
  });

  testWidgets('large text at 320 keeps the title above the add button', (
    t,
  ) async {
    await enter(t, 320, [galaxyExample], scale: 2);
    final title = find.byKey(const Key('customExerciseManagementTitle'));
    final button = find.byKey(const Key('addCustomExerciseButton'));
    expect(t.getRect(title).bottom, lessThan(t.getRect(button).top));
    expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
    expect(button.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
