import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../exercise_form_catalog.dart';

/// Device-local, account-partitioned supplements. Not a report, an evidence
/// receipt, a shared workout field, or part of the public equipment cache.
class PersonalGymExercises {
  static Future<void>? _writes;

  static String? get owner => SupabaseConfig.initialized
      ? Supabase.instance.client.auth.currentUser?.id
      : null;

  static String? placeKey({String? storeId, String? customPlaceId}) {
    if (customPlaceId != null && customPlaceId.isNotEmpty) {
      return 'custom:$customPlaceId';
    }
    if (storeId != null && storeId.isNotEmpty) return 'store:$storeId';
    return null;
  }

  static ExerciseFormDefinition? machineForm(String? exerciseId) {
    final form = ExerciseFormCatalog.canonicalDefinition(exerciseId);
    return form != null &&
            form.selectable &&
            const {
              'マシン',
              'ケーブル',
              'プレートロード',
              'スミスマシン',
              'ローマンチェア',
            }.contains(form.equipmentLabel)
        ? form
        : null;
  }

  static String _key(String? ownerId, String place) =>
      'personal_gym_exercises_v1_${base64Url.encode(utf8.encode(jsonEncode([ownerId, place])))}';

  static Future<Set<String>> read(String? ownerId, String place) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key(ownerId, place)) ?? const <String>[])
        .map(machineForm)
        .whereType<ExerciseFormDefinition>()
        .map((form) => form.exerciseId)
        .toSet();
  }

  static Future<Set<String>> add(
    String? ownerId,
    String place,
    Iterable<String> ids,
  ) => _update(ownerId, place, (current) {
    final newIds = ids
        .map(machineForm)
        .whereType<ExerciseFormDefinition>()
        .map((form) => form.exerciseId)
        .toSet()
        .difference(current);
    current.addAll(newIds);
    return newIds;
  });

  static Future<Set<String>> remove(String? ownerId, String place, String id) =>
      _update(ownerId, place, (current) {
        current.remove(ExerciseFormCatalog.canonicalId(id));
        return current;
      });

  static Future<Set<String>> _update(
    String? ownerId,
    String place,
    Set<String> Function(Set<String>) update,
  ) {
    final run = (_writes ?? Future<void>.value()).then((_) async {
      final current = await read(ownerId, place);
      final result = update(current);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(
        _key(ownerId, place),
        current.toList()..sort(),
      )) {
        throw StateError('Could not save personal gym exercises');
      }
      return result;
    });
    final queue = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _writes = queue;
    queue.whenComplete(() {
      if (identical(_writes, queue)) _writes = null;
    });
    return run;
  }
}

/// The personal section is separate from master counts and reports.
class PersonalGymExerciseSection extends StatefulWidget {
  const PersonalGymExerciseSection({
    super.key,
    required this.place,
    required this.masterIds,
    this.existingIds = const {},
    this.onAdd,
  });
  final String place;
  final Set<String> masterIds, existingIds;
  final Future<void> Function(Set<String>)? onAdd;

  @override
  State<PersonalGymExerciseSection> createState() =>
      _PersonalGymExerciseSectionState();
}

class _PersonalGymExerciseSectionState
    extends State<PersonalGymExerciseSection> {
  late String? _owner = PersonalGymExercises.owner;
  late Future<Set<String>> _entries = PersonalGymExercises.read(
    _owner,
    widget.place,
  );

  @override
  void didUpdateWidget(covariant PersonalGymExerciseSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_owner != PersonalGymExercises.owner ||
        oldWidget.place != widget.place) {
      _reload();
    }
  }

  void _reload() {
    _owner = PersonalGymExercises.owner;
    _entries = PersonalGymExercises.read(_owner, widget.place);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Set<String>>(
    future: _entries,
    builder: (context, snapshot) {
      if (_owner != PersonalGymExercises.owner ||
          snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      final known = widget.masterIds
          .map(ExerciseFormCatalog.canonicalId)
          .toSet();
      final rows =
          (snapshot.data ?? const <String>{})
              .difference(known)
              .map(PersonalGymExercises.machineForm)
              .whereType<ExerciseFormDefinition>()
              .toList()
            ..sort((a, b) => a.exerciseName.compareTo(b.exerciseName));
      if (rows.isEmpty) return const SizedBox.shrink();
      return Card(
        color: Colors.white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ListTile(
              title: Text('自分用に追加した種目'),
              subtitle: Text('この端末の自分用リストだけに表示されます'),
            ),
            for (final form in rows)
              ListTile(
                key: ValueKey('personalGymExercise${form.exerciseId}'),
                title: Text(form.exerciseName),
                subtitle: Text(form.equipmentLabel),
                onTap:
                    widget.onAdd == null ||
                        widget.existingIds.contains(form.exerciseId)
                    ? null
                    : () async {
                        if (_owner != PersonalGymExercises.owner) return;
                        await widget.onAdd!({form.exerciseId});
                        if (context.mounted) Navigator.pop(context);
                      },
                trailing: IconButton(
                  tooltip: '自分用リストから削除',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () async {
                    if (_owner != PersonalGymExercises.owner) return;
                    try {
                      await PersonalGymExercises.remove(
                        _owner,
                        widget.place,
                        form.exerciseId,
                      );
                      if (mounted) setState(_reload);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('自分用リストを更新できませんでした')),
                        );
                      }
                    }
                  },
                ),
              ),
          ],
        ),
      );
    },
  );
}
