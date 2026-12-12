import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/design/family_theme.dart';
import 'package:setkeep/design/setkeep_navigation.dart';
import 'package:setkeep/friends/friends_tab_page.dart';
import 'package:setkeep/friends/friends_ui.dart';
import 'package:setkeep/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'friends_mvp_test.dart' show FakeFriends;

class _ReferenceFriends extends FakeFriends {
  static const ids = ['a', 'b', 'c'];
  static bool get approvalMock =>
      Platform.environment['SETKEEP_APPROVAL_MOCK'] == '1';
  static List<String> get visibleIds => approvalMock ? ['a', 'c'] : ids;
  static String? name(String id) =>
      approvalMock ? {'a': '承認後の記録', 'c': '承認前の記録'}[id] : _names[id];
  @override
  Future<List<Map<String, dynamic>>> connections() async => [
    for (final id in visibleIds)
      {
        'id': 'entry-$id',
        'requester': 'me',
        'recipient': id,
        'status': 'accepted',
        'friend_name': name(id),
      },
  ];
  static const _names = {'a': 'サンプルA', 'b': 'サンプルB', 'c': 'サンプルC'};
  final savedSets = <RecordedSet>[
    for (final weight in [39.0, 59.0, 59.0, 59.0])
      RecordedSet(
        exerciseName: 'ラットプルダウン MAGグリップ ミディアム',
        bodyPart: '背中',
        equipment: 'マシン',
        weight: weight,
        reps: 10,
        completed: true,
      ),
    for (var i = 0; i < 3; i++)
      const RecordedSet(
        exerciseName: 'T バーロー',
        bodyPart: '背中',
        equipment: 'フリーウェイト',
        weight: 30,
        reps: 10,
        completed: true,
      ),
    for (var i = 0; i < 3; i++)
      const RecordedSet(
        exerciseName: 'アシストチンニング',
        bodyPart: '背中',
        equipment: 'マシン',
        recordType: ExerciseRecordType.assistedReps,
        weight: 30,
        reps: 10,
        completed: true,
      ),
  ];

  Map<String, dynamic> _row(String owner, DateTime date, {String? id}) => {
    'id': id ?? 'first-$owner',
    'user_id': owner,
    'performed_at': date.toUtc().toIso8601String(),
    'duration_seconds': 3120,
    'sets': savedSets.map((set) => set.toJson()).toList(),
    'friend_profiles': {'display_name': name(owner)},
    if (owner != 'c')
      'shared_gym_name': owner == 'a' ? 'サンプルフィットネス 松戸店' : 'サンプルジム 馬橋店',
    if (owner == 'c') 'gym_name': '非公開の場所',
    'friend_comments': [],
    'friend_likes': [
      {'user_id': 'friend-liker'},
    ],
  };

  @override
  Future<List<Map<String, dynamic>>> feed({String? owner}) async =>
      owner == null
      ? [
          for (final (i, name) in visibleIds.indexed)
            _row(name, DateTime(2026, 10, 30 - i, 12)),
        ]
      : [
          _row(owner, DateTime(2026, 10, 30, 12)),
          for (final day in [
            3,
            6,
            8,
            10,
            11,
            12,
            14,
            16,
            20,
            21,
            23,
            24,
            27,
            29,
          ])
            _row(owner, DateTime(2026, 10, day, 12), id: 'record-$day'),
        ];
}

void main() {
  testWidgets('friend visual reference and privacy in the actual routes', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.runAsync(() async {
      for (final entry in const {
        'SetkeepNotoSansJP': 'assets/fonts/SetkeepNotoSansJP.ttf',
        'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
      }.entries) {
        await (FontLoader(
          entry.key,
        )..addFont(rootBundle.load(entry.value))).load();
      }
    });

    final repository = _ReferenceFriends();
    final theme = familyTheme();
    final surface = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: surface,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ja'),
          supportedLocales: const [Locale('ja'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'SetkeepNotoSansJP'),
          ),
          home: Scaffold(
            body: FriendsTabPage(history: const [], repository: repository),
            bottomNavigationBar: SetkeepNavigation(
              selectedIndex: 3,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    Future<void> capture(String title) async {
      final output = Platform.environment['FRIEND_REFERENCE_QA_DIR'];
      if (output == null) return;
      await t.runAsync(() async {
        final boundary =
            surface.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(output).create(recursive: true);
        await File('$output/$title.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    expect(find.text('追加と管理'), findsOneWidget);
    expect(t.getTopLeft(find.byKey(const ValueKey('friendCard-a'))).dx, 14);
    expect(find.text('非公開の場所'), findsNothing);
    expect(find.text('サンプルフィットネス 松戸店'), findsOneWidget);
    final gymChip = find.ancestor(
      of: find.text('サンプルフィットネス 松戸店'),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color ==
                const Color(0xFFC7F36B).withValues(alpha: .42),
      ),
    );
    expect(gymChip, findsOneWidget);
    if (_ReferenceFriends.approvalMock) {
      expect(find.text('承認前の記録'), findsOneWidget);
      expect(find.text('承認後の記録'), findsOneWidget);
      await capture('SETKEEP_ジム名表示_承認前後');
      return;
    }
    expect(find.text('コメント 0'), findsNWidgets(3));
    await capture('01_フレンド一覧');

    await t.tap(find.byKey(const Key('friendManagementButton')));
    await t.pumpAndSettle();
    expect(find.text('フレンド管理'), findsOneWidget);
    expect(find.text('フレンド 3'), findsOneWidget);
    await capture('02_フレンド管理');
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();

    await t.tap(find.text('サンプルA'));
    await t.pumpAndSettle();
    expect(find.text('フレンドの記録'), findsOneWidget);
    expect(find.text('筋肉ヒートマップ'), findsOneWidget);
    expect(find.byKey(const Key('monthlyCalendar')), findsOneWidget);
    expect(find.text('10月30日の記録'), findsOneWidget);
    await capture('03_フレンドの記録月間');

    final title = find.text('ラットプルダウン MAGグリップ ミディアム');
    await t.scrollUntilVisible(
      title,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      t.element(find.byType(WorkoutDetailExerciseCard).first),
    );
    await t.pumpAndSettle();
    expect(find.text('補助 30 kg'), findsWidgets);
    expect(find.text('39 kg'), findsOneWidget);
    await capture('04_フレンドの記録種目');

    final comments = find.byKey(const ValueKey('openWorkoutComments-first-a'));
    await t.scrollUntilVisible(
      comments,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(comments);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('closeFriendWorkoutComments')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
