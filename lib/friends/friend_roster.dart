import 'shared_workout_date.dart';

/// An accepted relationship and only the shared workout visible to the viewer.
class FriendRosterEntry {
  const FriendRosterEntry({
    required this.userId,
    this.displayName,
    this.avatarPath,
    this.workout,
    this.updatedAt,
    this.workoutsFailed = false,
  });

  final String userId;
  final String? displayName;
  final String? avatarPath;
  final Map<String, dynamic>? workout;
  final DateTime? updatedAt;
  final bool workoutsFailed;
}

/// Training cards follow their displayed civil training day, newest first.
/// Update time only breaks same-day ties; missing records remain last.
List<FriendRosterEntry> friendRosterEntries({
  required String viewer,
  required List<Map<String, dynamic>> connections,
  required List<Map<String, dynamic>> workouts,
  required bool updateTimesAvailable,
  bool workoutsFailed = false,
}) {
  final accepted = <String, Map<String, dynamic>>{};
  for (final connection in connections) {
    if (connection['status'] != 'accepted') continue;
    final other = connection['requester'] == viewer
        ? connection['recipient']
        : connection['recipient'] == viewer
        ? connection['requester']
        : null;
    if (other is String && other.isNotEmpty && other != viewer) {
      accepted.putIfAbsent(other, () => connection);
    }
  }
  DateTime? updated(Map<String, dynamic> row) => updateTimesAvailable
      ? DateTime.tryParse(row['updated_at'] as String? ?? '')
      : null;
  DateTime? day(Map<String, dynamic> row) {
    try {
      final value = sharedWorkoutDate(row);
      return DateTime(value.year, value.month, value.day);
    } catch (_) {
      return null;
    }
  }

  int compareRows(Map<String, dynamic> a, Map<String, dynamic> b) {
    final aDay = day(a), bDay = day(b);
    if (aDay != null && bDay != null) {
      final result = bDay.compareTo(aDay);
      if (result != 0) return result;
    } else if (aDay != null || bDay != null) {
      return aDay != null ? -1 : 1;
    }
    final aTime = updated(a), bTime = updated(b);
    if (aTime != null && bTime != null) {
      final result = bTime.compareTo(aTime);
      if (result != 0) return result;
    } else if (aTime != null || bTime != null) {
      return aTime != null ? -1 : 1;
    }
    return 0;
  }

  final shared = <String, Map<String, dynamic>>{};
  // Pick the newest displayed training day even in multi-row responses.
  final sorted = [...workouts]
    ..sort((a, b) {
      final result = compareRows(a, b);
      return result != 0
          ? result
          : (b['id'] as String? ?? '').compareTo(a['id'] as String? ?? '');
    });
  if (!workoutsFailed) {
    for (final row in sorted) {
      final owner = row['user_id'];
      if (owner is String && accepted.containsKey(owner)) {
        shared.putIfAbsent(owner, () => row);
      }
    }
  }
  final entries = [
    for (final connection in accepted.entries)
      FriendRosterEntry(
        userId: connection.key,
        displayName: connection.value['friend_name'] as String?,
        avatarPath: connection.value['avatar_path'] as String?,
        workout: shared[connection.key],
        updatedAt: shared[connection.key] == null
            ? null
            : updated(shared[connection.key]!),
        workoutsFailed: workoutsFailed,
      ),
  ];
  int group(FriendRosterEntry entry) => entry.workout != null
      ? 1
      : entry.workoutsFailed
      ? 2
      : 3;
  entries.sort((a, b) {
    final rank = group(a).compareTo(group(b));
    if (rank != 0) return rank;
    if (a.workout != null && b.workout != null) {
      final time = compareRows(a.workout!, b.workout!);
      if (time != 0) return time;
    }
    return a.userId.compareTo(b.userId);
  });
  return entries;
}
