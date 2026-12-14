import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setkeep/design/family_theme.dart';
import 'package:setkeep/main.dart';

void main() {
  testWidgets(
    'Galaxy start label stays complete on one line at large text sizes',
    (tester) async {
      await tester.runAsync(() async {
        await (FontLoader('SetkeepNotoSansJP')
              ..addFont(rootBundle.load('assets/fonts/SetkeepNotoSansJP.ttf')))
            .load();
      });
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var taps = 0;
      for (final width in [320.0, 360.0, 393.0]) {
        for (final scale in [1.0, 1.3, 1.6]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpWidget(
            MaterialApp(
              theme: familyTheme().copyWith(platform: TargetPlatform.android),
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 800),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: StartWorkoutCard(onPressed: () => taps++),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final label = find.text('トレーニングを始める');
          final text = tester.widget<Text>(label);
          final ink = tester.widget<Ink>(
            find.ancestor(of: label, matching: find.byType(Ink)).first,
          );
          final gradient =
              (ink.decoration! as BoxDecoration).gradient! as LinearGradient;
          expect(gradient.colors.first, const Color(0xFF111820));
          expect(gradient.colors.last, const Color(0xFFC7EA79));
          expect(text.maxLines, 1);
          expect(text.softWrap, isFalse);
          expect(
            tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
            isFalse,
          );
          final rect = tester.getRect(label);
          final play = tester.getRect(find.byType(CircleAvatar));
          expect(rect.right, lessThanOrEqualTo(play.left));
          expect(rect.left, greaterThanOrEqualTo(20));
          expect(tester.takeException(), isNull);
        }
      }
      await tester.tap(find.byKey(const Key('startWorkoutButton')));
      expect(taps, 1);
    },
  );
}
