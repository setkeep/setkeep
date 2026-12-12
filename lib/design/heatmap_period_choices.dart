import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'setkeep_reference_type.dart';

/// Uniform period hit targets with centered text or a centered checked group.
class HeatmapPeriodChoices extends StatelessWidget {
  const HeatmapPeriodChoices({
    super.key,
    required this.labels,
    required this.optionKeys,
    required this.selected,
    required this.onSelected,
  }) : assert(labels.length == 5),
       assert(optionKeys.length == labels.length);

  final List<String> labels;
  final List<Key> optionKeys;
  final int selected;
  final ValueChanged<int> onSelected;

  static const _gap = 6.0;
  static const _checkSize = 15.0;
  static const _labelGap = 2.0;
  static const _horizontalPadding = 2.0;
  static const _labelInsets = _checkSize + _labelGap + _horizontalPadding * 2;

  @override
  Widget build(BuildContext context) {
    final style = SetkeepReferenceType.strong(12);
    final scaler = MediaQuery.textScalerOf(context);
    final maximumLines = labels.map((label) => label.length).reduce(math.max);
    final direction = Directionality.of(context);
    final locale = Localizations.localeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        Size measure(String label, double width) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: style),
            textDirection: direction,
            textScaler: scaler,
            locale: locale,
          )..layout(maxWidth: width);
          final size = painter.size;
          painter.dispose();
          return size;
        }

        final maximumLabelWidth = labels
            .map((label) => measure(label, double.infinity).width)
            .reduce(math.max);
        double widthFor(int columns) =>
            (constraints.maxWidth - (columns - 1) * _gap) / columns;

        // The usual screen keeps one line. At large text scales or for long
        // translations, wrap the chips rather than shrinking the user's font.
        final columns = [5, 3, 2].firstWhere(
          (c) => widthFor(c) >= math.max(48, maximumLabelWidth + _labelInsets),
          orElse: () => 1,
        );
        final width = widthFor(columns);
        final textWidth = math.max(1.0, width - _labelInsets);
        final height = math.max(
          48.0,
          labels
                  .map((label) => measure(label, textWidth).height)
                  .reduce(math.max) +
              20,
        );
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final (index, label) in labels.indexed)
              SizedBox(
                width: width,
                height: height,
                child: ChoiceChip(
                  key: optionKeys[index],
                  showCheckmark: false,
                  label: SizedBox(
                    // RawChip centres its visual surface inside its hit box.
                    // Fix the label box as well, so the painted pills are equal.
                    width: width - _horizontalPadding * 2,
                    height: height - 16,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (selected == index) ...[
                          const Icon(
                            Icons.check,
                            size: _checkSize,
                            color: Color(0xFF101820),
                          ),
                          const SizedBox(width: _labelGap),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            softWrap: true,
                            maxLines: maximumLines,
                          ),
                        ),
                      ],
                    ),
                  ),
                  labelStyle: style,
                  padding: EdgeInsets.zero,
                  labelPadding: const EdgeInsets.symmetric(
                    horizontal: _horizontalPadding,
                  ),
                  selectedColor: const Color(0xFFDBF7A0),
                  selected: selected == index,
                  onSelected: (_) => onSelected(index),
                ),
              ),
          ],
        );
      },
    );
  }
}
