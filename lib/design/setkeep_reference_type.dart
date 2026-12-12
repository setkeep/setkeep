import 'package:flutter/material.dart';

/// Typography for the reference redesign screens, not the rest of the app.
abstract final class SetkeepReferenceType {
  static const family = 'SetkeepNotoSansJP';
  static const screenTitle = TextStyle(
    fontFamily: family,
    fontWeight: FontWeight.w900,
    fontVariations: [FontVariation('wght', 900)],
    fontSize: 23,
    height: 1.16,
    color: Color(0xFF101418),
  );
  static TextStyle heavy(double size) => screenTitle.copyWith(fontSize: size);
  static TextStyle strong(double size) => heavy(size).copyWith(
    fontWeight: FontWeight.w800,
    fontVariations: const [FontVariation('wght', 800)],
  );
  static TextStyle regular(
    double size, {
    Color color = const Color(0xFF535750),
  }) => TextStyle(
    fontFamily: family,
    color: color,
    fontVariations: const [FontVariation('wght', 400)],
    fontSize: size,
  );

  static final subpageTitle = heavy(20);

  static double headerHeight(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(20);
    return scaled <= 26 ? 60 : (scaled * 2.6).clamp(60, 140).toDouble();
  }
}

class SetkeepReferenceTypeScope extends StatelessWidget {
  const SetkeepReferenceTypeScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(
          fontFamily: SetkeepReferenceType.family,
        ),
        primaryTextTheme: theme.primaryTextTheme.apply(
          fontFamily: SetkeepReferenceType.family,
        ),
        appBarTheme: theme.appBarTheme.copyWith(
          titleTextStyle: SetkeepReferenceType.subpageTitle,
          toolbarHeight: SetkeepReferenceType.headerHeight(context),
        ),
      ),
      child: child,
    );
  }
}
