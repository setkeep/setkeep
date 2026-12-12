import '../design/setkeep_reference_type.dart';
import '../design/workout_month_calendar.dart';

import 'dart:async';

import 'package:share_plus/share_plus.dart';

import '../profile/profile_preference.dart';
import 'friend_avatar.dart';
import 'friend_avatar_preview.dart';
import 'friend_invite.dart';
import 'friend_comment_inbox.dart';
import 'workout_comments.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../main.dart'
    show
        WorkoutRecord,
        WorkoutDetailExerciseCard,
        WorkoutDetailSummary,
        BodyMapPage,
        ExerciseRecordTypeUi;
import 'friends_repository.dart';
import 'friend_roster.dart';
import 'shared_workout_date.dart';

FriendsRepository? configuredFriends() =>
    SupabaseConfig.initialized &&
        Supabase.instance.client.auth.currentUser != null
    ? FriendsRepository(Supabase.instance.client)
    : null;

WorkoutRecord socialWorkout(Map<String, dynamic> row) =>
    WorkoutRecord.fromJson({
      'date': sharedWorkoutDate(row).toIso8601String(),
      'durationSeconds': row['duration_seconds'],
      'gymName': _sharedGymName(row['shared_gym_name']),
      'sets': row['sets'],
    });

String? _sharedGymName(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

class _FriendGymName extends StatelessWidget {
  const _FriendGymName(this.name);
  final String name;

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFF101418);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(Icons.location_on_outlined, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFC7F36B).withValues(alpha: .42),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                child: Text(
                  name,
                  style: SetkeepReferenceType.regular(11, color: color),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String friendName(Map<String, dynamic> row) =>
    (row['friend_profiles'] as Map?)?['display_name'] as String? ?? 'Friend';
String dateLabel(WorkoutRecord w) =>
    '${w.date.toLocal().year}/${w.date.toLocal().month}/${w.date.toLocal().day}';
bool english(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'en';
String label(BuildContext context, String ja, String en) =>
    english(context) ? en : ja;

List<Map<String, dynamic>> latestFriendWorkouts(
  List<Map<String, dynamic>> rows,
) {
  final sorted = [...rows]
    ..sort(
      (a, b) =>
          DateTime.parse(b['performed_at'] as String)
              .compareTo(DateTime.parse(a['performed_at'] as String)),
    );
  final seen = <String>{};
  return [
    for (final row in sorted)
      if (seen.add(row['user_id'] as String)) row,
  ];
}

class FriendsRefresh {
  static final _listeners = <Future<void> Function()>{};
  static void listen(Future<void> Function() callback) =>
      _listeners.add(callback);
  static void unlisten(Future<void> Function() callback) =>
      _listeners.remove(callback);
  static Future<void> refresh() async =>
      Future.wait(_listeners.map((callback) => callback()));
}

class FriendsSection extends StatefulWidget {
  const FriendsSection({
    super.key,
    required this.history,
    this.repository,
    this.historyReady = true,
    this.refreshToken = 0,
  });
  final List<WorkoutRecord> history;
  final FriendsRepository? repository;
  final bool historyReady;
  final int refreshToken;
  @override
  State<FriendsSection> createState() => _FriendsSectionState();
}

class _FriendsSectionState extends State<FriendsSection>
    with WidgetsBindingObserver {
  late final FriendsRepository? repo = widget.repository ?? configuredFriends();
  List<FriendRosterEntry> entries = [];
  final _cardsKey = GlobalKey();
  double _placeholderExtent = 0;
  bool loading = true;
  bool failed = false;
  int refreshGeneration = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FriendsRefresh._listeners.add(refresh);
    ProfilePreference.changes.addListener(_profileChanged);
    refresh();
  }

  void _profileChanged() => refresh();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FriendsRefresh._listeners.remove(refresh);
    ProfilePreference.changes.removeListener(_profileChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(FriendsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.history != widget.history ||
        oldWidget.historyReady != widget.historyReady ||
        oldWidget.refreshToken != widget.refreshToken) {
      refresh();
    }
  }

  Future<void> refresh() async {
    final generation = ++refreshGeneration;
    final box = _cardsKey.currentContext?.findRenderObject();
    if (!loading && box is RenderBox && box.hasSize) {
      _placeholderExtent = box.size.height;
    }
    if (mounted) {
      setState(() {
        entries = [];
        loading = true;
        failed = false;
      });
    }
    try {
      await repo?.ensureProfile(
        await ProfilePreference.load(owner: repo?.userId),
      );
      final result = await repo?.roster() ?? <FriendRosterEntry>[];
      if (mounted && generation == refreshGeneration) {
        setState(() {
          entries = result;
          failed = false;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted && generation == refreshGeneration) {
        setState(() {
          entries = [];
          failed = true;
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label(context, 'トレーニング記録', 'Workout records'),
              style: SetkeepReferenceType.heavy(17),
            ),
          ),
          FilledButton.icon(
            key: const Key('friendManagementButton'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFC7F36B),
              foregroundColor: const Color(0xFF101820),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            icon: const Icon(Icons.people_alt_rounded, size: 19),
            label: Text(
              label(context, '追加と管理', 'Add & manage'),
              style: SetkeepReferenceType.strong(14),
            ),
            onPressed: repo == null
                ? null
                : () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FriendsSettingsPage(
                          repository: repo!,
                          history: widget.history,
                        ),
                      ),
                    );
                    await refresh();
                  },
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (loading)
        Column(
          children: [
            const LinearProgressIndicator(),
            SizedBox(height: _placeholderExtent),
          ],
        )
      else if (failed)
        TextButton(
          onPressed: refresh,
          child: Text(
            label(context, '読み込めませんでした。再試行', 'Could not load. Retry'),
          ),
        )
      else if (entries.isEmpty)
        Text(
          label(
            context,
            repo == null ? 'ログインするとフレンドを利用できます' : 'フレンドはまだいません',
            repo == null ? 'Sign in to use friends' : 'No friends yet',
          ),
        ),
      if (entries.any((entry) => entry.workoutsFailed))
        TextButton(
          onPressed: refresh,
          child: Text(
            label(context, '読み込めませんでした。再試行', 'Could not load. Retry'),
          ),
        ),
      Column(
        key: _cardsKey,
        children: [
          for (final entry in entries)
            Builder(
              builder: (context) {
                final row = entry.workout;
                final workout = row == null ? null : socialWorkout(row);
                return Card(
                  key: ValueKey('friendCard-${entry.userId}'),
                  color: Colors.white,
                  elevation: 0,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  clipBehavior: Clip.antiAlias,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    leading: FriendAvatar(
                      repository: repo,
                      path: entry.avatarPath,
                      radius: 27,
                    ),
                    title: Text(
                      entry.displayName?.trim().isNotEmpty == true
                          ? entry.displayName!
                          : label(context, 'フレンド', 'Friend'),
                      style: SetkeepReferenceType.heavy(16),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: workout == null
                          ? Text(
                              entry.workoutsFailed
                                  ? label(
                                      context,
                                      '共有記録を読み込めませんでした',
                                      'Could not load shared workouts',
                                    )
                                  : label(
                                      context,
                                      '共有された記録はまだありません',
                                      'No shared workouts yet',
                                    ),
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.calendar_today_outlined,
                                      size: 14,
                                    ),
                                    Text(
                                      dateLabel(workout),
                                      style: SetkeepReferenceType.regular(13),
                                    ),
                                    Text(
                                      '${workout.sets.where((set) => set.recordType.usesSets).length}${label(context, 'セット', ' sets')}',
                                      style: SetkeepReferenceType.regular(13),
                                    ),
                                    if (repo?.commentsEnabled == true)
                                      Text(
                                        '${label(context, 'コメント', 'Comments')} ${(row?['friend_comments'] as List?)?.length ?? 0}',
                                        style: SetkeepReferenceType.regular(12),
                                      ),
                                  ],
                                ),
                                if (workout.gymName case final name?)
                                  _FriendGymName(name),
                              ],
                            ),
                    ),
                    trailing: row == null
                        ? null
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: row == null
                        ? null
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => FriendActivityPage(
                                  repository: repo!,
                                  owner: entry.userId,
                                  selectedId: row['id'] as String,
                                ),
                              ),
                            );
                            if (mounted) await refresh();
                          },
                  ),
                );
              },
            ),
        ],
      ),
    ],
  );
}

class FriendsSettingsPage extends StatefulWidget {
  const FriendsSettingsPage({
    super.key,
    required this.repository,
    required this.history,
    this.initialInvite,
  });
  final FriendsRepository repository;
  final List<WorkoutRecord> history;
  final String? initialInvite;
  @override
  State<FriendsSettingsPage> createState() => _FriendsSettingsPageState();
}

class _FriendsSettingsPageState extends State<FriendsSettingsPage>
    with WidgetsBindingObserver {
  final code = TextEditingController();
  late final String _viewer = widget.repository.userId;
  StreamSubscription<dynamic>? _auth;
  bool get _sameViewer {
    try {
      return widget.repository.userId == _viewer;
    } catch (_) {
      return false;
    }
  }

  String displayName = ProfilePreference.defaultDisplayName;
  String? invite;
  Map<String, dynamic>? preview;
  List<Map<String, dynamic>> connections = [];
  bool busy = false;
  bool loaded = false;
  @override
  void initState() {
    super.initState();
    code.text = widget.initialInvite ?? '';
    WidgetsBinding.instance.addObserver(this);
    _auth = widget.repository.client.auth.onAuthStateChange.listen(
      (_) => run(load),
    );
    run(load);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) run(load);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth?.cancel();
    code.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!_sameViewer) throw StateError('Account changed');
    final profile = await widget.repository.ensureProfile(
      await ProfilePreference.load(owner: widget.repository.userId),
    );
    final items = await widget.repository.connections();
    final ownCode = await widget.repository.myInviteCode();
    if (!_sameViewer) throw StateError('Account changed');
    if (!mounted) return;
    setState(() {
      displayName = profile['display_name'] as String;
      invite = ownCode;
      connections = items;
      loaded = true;
    });
    if (widget.initialInvite != null &&
        preview == null &&
        widget.repository.supportsProfileInvites) {
      final result = await widget.repository.invitePreview(
        widget.initialInvite!,
      );
      if (!_sameViewer) throw StateError('Account changed');
      if (mounted) setState(() => preview = result);
    }
  }

  void message(String ja, String en) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(label(context, ja, en))));
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() => busy = true);
    try {
      if (!_sameViewer) throw StateError('Account changed');
      await action();
    } catch (_) {
      if (!_sameViewer && mounted) {
        setState(() {
          invite = null;
          connections = [];
          preview = null;
          loaded = false;
        });
      }
      message(
        '操作できませんでした。接続・入力を確認して再試行してください',
        'Could not complete. Check connection and input, then retry',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool?> consent(String ja, String en, {required bool withGym}) =>
      showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(label(context, ja, en)),
          content: Text(
            label(
              context,
              withGym
                  ? '相互承認したフレンドに記録の日時・種目・セット・所要時間を共有します。承認した時刻より後の新しい記録には、登録済み店舗の名前も表示します。承認前のジム名・自宅・カスタム場所・メモ・体重は公開しません。'
                  : '相互承認したフレンドと、このアカウントで記録したトレーニングの日時・種目・セット・所要時間を共有します。以前から端末にある記録は自動で追加共有しません。場所・メモ・体重は共有しません。',
              withGym
                  ? 'Mutually approved friends can see workout dates, exercises, sets and duration. Listed gym names are shown only on new workouts recorded after approval. Earlier gym names, home, custom places, notes and body weight are not shared.'
                  : 'Share this account’s workout dates, exercises, sets and duration with mutually approved friends. Earlier records on this device are not automatically added. Locations, notes and body weight stay private.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(label(context, 'キャンセル', 'Cancel')),
            ),
            FilledButton(
              key: const Key('consentFriendsSharing'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(label(context, '確認して続ける', 'Confirm and continue')),
            ),
          ],
        ),
      );
  Future<void> connect(
    Future<void> Function(bool) action,
    String ja,
    String en,
  ) async {
    final withGym = widget.repository.supportsGymRelationshipScope;
    if (await consent(ja, en, withGym: withGym) != true || !mounted) return;
    await run(() async {
      await widget.repository.acknowledgeMutualSharing();
      if (!_sameViewer) throw StateError('Account changed');
      await action(withGym);
      await widget.repository.publish(
        widget.history.map((w) => w.toJson()).toList(),
      );
      await load();
    });
  }

  Future<void> request() async {
    final value = FriendInviteLink.parse(code.text);
    if (value == null) {
      message('有効な招待コード・リンクを入力してください', 'Enter a valid invite code or link');
      return;
    }
    if (value == invite) {
      message('自分の招待コードは使えません', 'You cannot use your own invite code');
      return;
    }
    Map<String, dynamic>? target;
    if (widget.repository.supportsProfileInvites) {
      await run(() async {
        target = await widget.repository.invitePreview(value);
      });
      if (target == null || !mounted) return;
    }
    if (target?['status'] != null) {
      message(
        'この相手とは申請中またはフレンド登録済みです',
        'You already have a pending request or connection',
      );
      return;
    }
    final friend = target?['display_name'] as String?;
    await connect(
      (withGym) async {
        if (withGym) {
          await widget.repository.requestWithGymScope(value);
        } else {
          await widget.repository.request(value);
        }
        await FriendInviteStore.consume(value);
        code.clear();
        if (mounted) setState(() => preview = null);
      },
      friend == null ? '招待コードの相手にフレンド申請' : '$friend にフレンド申請',
      friend == null
          ? 'Send a friend request using this invite code'
          : 'Send a friend request to $friend',
    );
  }

  ({String menu, String title, String prompt, String confirm}) _removeCopy(
    BuildContext context,
    Map<String, dynamic> item,
  ) {
    final name = item['friend_name'];
    if (item['status'] == 'accepted') {
      return (
        menu: label(context, '解除', 'Remove'),
        title: label(context, 'フレンド解除', 'Remove friend'),
        prompt: label(
          context,
          '$name とのフレンド関係を解除しますか？',
          'Remove $name from your friends?',
        ),
        confirm: label(context, '解除する', 'Remove'),
      );
    }
    if (item['requester'] == widget.repository.userId) {
      return (
        menu: label(context, '申請を取り消す', 'Cancel request'),
        title: label(context, 'フレンド申請の取り消し', 'Cancel friend request'),
        prompt: label(
          context,
          '$name へのフレンド申請を取り消しますか？',
          'Cancel your friend request to $name?',
        ),
        confirm: label(context, '取り消す', 'Cancel request'),
      );
    }
    return (
      menu: label(context, '申請を拒否する', 'Decline request'),
      title: label(context, 'フレンド申請の拒否', 'Decline friend request'),
      prompt: label(
        context,
        '$name からのフレンド申請を拒否しますか？',
        'Decline the friend request from $name?',
      ),
      confirm: label(context, '拒否する', 'Decline'),
    );
  }

  Future<void> remove(Map<String, dynamic> item) async {
    final copy = _removeCopy(context, item);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(copy.title),
        content: Text(copy.prompt),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(label(context, 'キャンセル', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.confirm),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await run(() async {
        await widget.repository.remove(item['id'] as String);
        await load();
      });
    }
  }

  Widget card({required Widget child, Color? color}) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: color ?? Colors.white,
      borderRadius: BorderRadius.circular(24),
    ),
    child: child,
  );
  Widget heading(String ja, String en) =>
      Text(label(context, ja, en), style: SetkeepReferenceType.heavy(20));
  @override
  Widget build(BuildContext context) {
    final shortCode = invite != null && invite!.length == 8;
    final approved = connections
        .where((c) => c['status'] == 'accepted')
        .toList();
    final pending = connections
        .where((c) => c['status'] != 'accepted')
        .toList();
    return SetkeepReferenceTypeScope(
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F5F0),
        appBar: AppBar(
          centerTitle: true,
          title: Text(
            label(context, 'フレンド管理', 'Manage friends'),
            style: SetkeepReferenceType.subpageTitle,
          ),
        ),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => run(load),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                if (busy) const LinearProgressIndicator(),
                card(
                  color: const Color(0xFFC7F36B),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading('フレンドを招待', 'Invite a friend'),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF101820),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          onPressed: busy || invite == null
                              ? null
                              : () async {
                                  final box =
                                      context.findRenderObject() as RenderBox?;
                                  try {
                                    await SharePlus.instance.share(
                                      ShareParams(
                                        text:
                                            'SETKEEP\n${FriendInviteLink.url(invite!)}',
                                        sharePositionOrigin: box == null
                                            ? null
                                            : box.localToGlobal(Offset.zero) &
                                                  box.size,
                                      ),
                                    );
                                  } catch (_) {
                                    message(
                                      '招待を共有できませんでした',
                                      'Could not share invite',
                                    );
                                  }
                                },
                          icon: const Icon(Icons.ios_share),
                          label: Text(
                            label(context, '招待リンクを共有', 'Share invite link'),
                            style: SetkeepReferenceType.regular(
                              13,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      if (!FriendInviteLink.supportsPublicLinks) ...[
                        const SizedBox(height: 8),
                        Text(
                          label(
                            context,
                            '現在はインストール済みのアプリで開くリンクです。HTTPS招待ページは準備中です。',
                            'This link opens an installed app. The HTTPS invite page is being prepared.',
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                      const Divider(height: 28),
                      Text(label(context, 'あなたの招待コード', 'Your invite code')),
                      if (shortCode)
                        Wrap(
                          spacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SelectableText(
                              invite!,
                              style: SetkeepReferenceType.heavy(24)
                                  .copyWith(letterSpacing: 1),
                            ),
                            TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: invite!),
                                      );
                                      message('コピーしました', 'Copied');
                                    },
                              icon: const Icon(Icons.copy),
                              label: Text(label(context, 'コピー', 'Copy')),
                            ),
                          ],
                        )
                      else
                        Text(
                          label(
                            context,
                            '短い招待コードはサーバー更新後に利用できます。リンクで招待してください。',
                            'Short invite codes need the server update. Share the link instead.',
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading('コードから追加', 'Add by code'),
                      const SizedBox(height: 12),
                      TextField(
                        controller: code,
                        enabled: !busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => setState(() => preview = null),
                        decoration: InputDecoration(
                          hintStyle: SetkeepReferenceType.regular(14),
                          hintText: label(
                            context,
                            '招待コード・リンクを入力',
                            'Enter invite code or link',
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      if (preview != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            label(
                              context,
                              '招待相手：${preview!['display_name']}',
                              'Invited by ${preview!['display_name']}',
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF101820),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          onPressed: busy || !loaded ? null : request,
                          child: Text(
                            label(context, 'フレンド申請', 'Send request'),
                            style: SetkeepReferenceType.regular(
                              13,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                for (final group in [pending, approved])
                  if (group.isNotEmpty || identical(group, approved)) ...[
                    card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          heading(
                            identical(group, approved)
                                ? 'フレンド ${group.length}'
                                : '申請 ${group.length}',
                            identical(group, approved)
                                ? 'Friends ${group.length}'
                                : 'Requests ${group.length}',
                          ),
                          const Divider(height: 24),
                          if (group.isEmpty)
                            Text(
                              label(context, 'フレンドはまだいません', 'No friends yet'),
                            ),
                          for (final item in group)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  FriendAvatar(
                                    repository: widget.repository,
                                    path: item['avatar_path'] as String?,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item['friend_name'] as String,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          label(
                                            context,
                                            item['status'] == 'accepted'
                                                ? '承認済み'
                                                : '承認待ち',
                                            item['status'] == 'accepted'
                                                ? 'Approved'
                                                : 'Pending',
                                          ),
                                          style: const TextStyle(
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (item['status'] == 'pending' &&
                                      item['recipient'] ==
                                          widget.repository.userId)
                                    IconButton(
                                      tooltip: label(context, '承認', 'Accept'),
                                      icon: const Icon(Icons.check),
                                      onPressed: busy
                                          ? null
                                          : () => connect(
                                              (withGym) => withGym
                                                  ? widget.repository
                                                        .acceptWithGymScope(
                                                          item['id'] as String,
                                                        )
                                                  : widget.repository.accept(
                                                      item['id'] as String,
                                                    ),
                                              '${item['friend_name']} の申請を承認',
                                              'Accept ${item['friend_name']}',
                                            ),
                                    ),
                                  PopupMenuButton<String>(
                                    tooltip: label(context, 'その他', 'More'),
                                    enabled: !busy,
                                    onSelected: (_) => remove(item),
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'remove',
                                        child: Text(
                                          _removeCopy(context, item).menu,
                                        ),
                                      ),
                                    ],
                                    icon: const Icon(Icons.more_horiz),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FriendActivityPage extends StatefulWidget {
  const FriendActivityPage({
    super.key,
    required this.repository,
    required this.owner,
    required this.selectedId,
    this.commentNotificationId,
    this.notificationRepository,
    this.onCommentViewed,
  });
  final FriendsRepository repository;
  final String owner;
  final String selectedId;
  final String? commentNotificationId;
  final FriendCommentInboxRepository? notificationRepository;
  final Future<void> Function()? onCommentViewed;
  @override
  State<FriendActivityPage> createState() => _FriendActivityPageState();
}

class _FriendActivityPageState extends State<FriendActivityPage>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>> rows = [];
  List<Map<String, dynamic>> comments = [];
  bool busy = false;
  Map<String, dynamic>? selected;
  Map<String, List<Map<String, dynamic>>> dayLikerPhotos = {};
  bool _notificationOpened = false;
  DateTime _visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selectedDay;
  bool _calendarInitialized = false;
  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  void _moveMonth(int amount) => setState(() {
    _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + amount);
    _selectedDay = null;
    selected = null;
    comments = [];
  });
  late final String _viewer = widget.repository.userId;
  StreamSubscription<dynamic>? _auth;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _auth = widget.repository.client.auth.onAuthStateChange.listen(
      (_) => run(load),
    );
    run(load);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) run(load);
  }

  Future<void> load() async {
    if (widget.repository.userId != _viewer) {
      if (mounted) {
        setState(() {
          rows = [];
          comments = [];
          selected = null;
        });
      }
      return;
    }
    if (widget.repository.commentsEnabled &&
        widget.commentNotificationId != null) {
      final notifications =
          await (widget.notificationRepository ??
                  FriendCommentInboxRepository(widget.repository))
              .comments();
      if (!notifications.any(
        (row) => row['id'] == widget.commentNotificationId,
      )) {
        if (mounted) {
          setState(() {
            rows = [];
            comments = [];
            selected = null;
          });
        }
        return;
      }
    }
    // Daily totals require the complete visible history, not a feed page plus
    // a selected-row fallback that can omit other records from the same day.
    final result = await widget.repository.history(owner: widget.owner);
    final selectedId =
        selected?['id'] ?? (_calendarInitialized ? null : widget.selectedId);
    final matches = result.where((row) => row['id'] == selectedId);
    final current = matches.isEmpty ? null : matches.first;
    final messages = current == null || !widget.repository.commentsEnabled
        ? <Map<String, dynamic>>[]
        : await widget.repository.comments(current['id'] as String);
    final day = _calendarInitialized
        ? _selectedDay
        : (current == null ? null : socialWorkout(current).date.toLocal());
    final photos = <String, List<Map<String, dynamic>>>{};
    if (day != null) {
      await Future.wait(
        result
            .where((row) => _sameDay(socialWorkout(row).date.toLocal(), day))
            .map((row) async {
              final id = row['id'] as String;
              try {
                photos[id] = await widget.repository.likerAvatars(id);
              } catch (_) {
                photos[id] = [];
              }
            }),
      );
    }
    if (widget.repository.userId != _viewer) return;
    if (mounted) {
      setState(() {
        rows = result;
        selected = current;
        comments = messages;
        dayLikerPhotos = photos;
        if (!_calendarInitialized) {
          final date = current == null
              ? null
              : socialWorkout(current).date.toLocal();
          if (date != null) {
            _visibleMonth = DateTime(date.year, date.month);
            _selectedDay = DateTime(date.year, date.month, date.day);
          }
          _calendarInitialized = true;
        }
      });
      if (widget.repository.commentsEnabled &&
          widget.commentNotificationId != null &&
          current != null &&
          !_notificationOpened) {
        _notificationOpened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(openComments(current, modal: false));
        });
      }
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() {
          rows = [];
          selected = null;
          comments = [];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              label(
                context,
                '読み込み・操作に失敗しました。再試行してください',
                'Could not load or complete action. Retry',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openComments(
    Map<String, dynamic> row, {
    bool modal = true,
  }) async {
    if (!widget.repository.commentsEnabled) return;
    final page = WorkoutCommentsPage(
      repository: widget.repository,
      workoutId: row['id'] as String,
      ownerId: widget.owner,
      commentNotificationId: !modal && row['id'] == widget.selectedId
          ? widget.commentNotificationId
          : null,
      notificationRepository: widget.notificationRepository,
      onCommentViewed: widget.onCommentViewed,
      sheetPresentation: modal,
    );
    if (modal) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) => FractionallySizedBox(
          heightFactor: MediaQuery.viewInsetsOf(sheetContext).bottom > 0
              ? 1
              : .83,
          child: page,
        ),
      );
    } else {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => page));
    }
    if (mounted) await run(load);
  }

  ButtonStyle _recordReactionStyle() => TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 48),
    maximumSize: const Size(double.infinity, double.infinity),
    textStyle: SetkeepReferenceType.strong(13),
  );

  List<Widget> _dayRecordDetails(
    Map<String, dynamic> row, {
    required bool showGym,
  }) {
    final workout = socialWorkout(row);
    final id = row['id'] as String;
    final likes = (row['friend_likes'] as List?) ?? [];
    final liked = likes.any(
      (like) => like['user_id'] == widget.repository.userId,
    );
    final commentCount = row['id'] == selected?['id']
        ? comments.length
        : ((row['friend_comments'] as List?) ?? []).length;
    return [
      if (showGym && workout.gymName != null) _FriendGymName(workout.gymName!),
      for (final group in workout.exerciseGroups.values)
        WorkoutDetailExerciseCard(sets: group, showCompletionChecks: false),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: TextButton.icon(
                  key: ValueKey('friendLike-$id'),
                  style: _recordReactionStyle(),
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          await widget.repository.like(id, !liked);
                          await load();
                        }),
                  icon: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: liked ? const Color(0xFFC7F36B) : null,
                  ),
                  label: Text(
                    '${label(context, 'いいね', 'Like')} ${likes.length}',
                    softWrap: false,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              LikeAvatarStrip(
                repository: widget.repository,
                likes: dayLikerPhotos[id] ?? [],
              ),
            ],
          ),
          if (widget.repository.commentsEnabled)
            TextButton.icon(
              key: ValueKey('openWorkoutComments-$id'),
              style: _recordReactionStyle(),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
              label: Text(
                '${label(context, 'コメント', 'Comments')} $commentCount',
                softWrap: false,
              ),
              onPressed: busy ? null : () => openComments(row),
            ),
        ],
      ),
      const SizedBox(height: 22),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final shownRows = _selectedDay == null
        ? <Map<String, dynamic>>[]
        : rows
              .where(
                (r) => _sameDay(socialWorkout(r).date.toLocal(), _selectedDay!),
              )
              .toList();
    final dayWorkouts = shownRows.map(socialWorkout).toList();
    // Display-only aggregation. Original records and social action IDs stay intact.
    final dayWorkout = dayWorkouts.isEmpty
        ? null
        : WorkoutRecord(
            date: _selectedDay!,
            sets: dayWorkouts.expand((workout) => workout.sets).toList(),
            durationSeconds: dayWorkouts.fold<int>(
              0,
              (total, workout) =>
                  total +
                  (workout.durationSeconds > 0 ? workout.durationSeconds : 0),
            ),
          );
    return SetkeepReferenceTypeScope(
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F5F1),
        appBar: AppBar(
          centerTitle: true,
          scrolledUnderElevation: 0,
          title: Text(
            label(context, 'フレンドの記録', 'Friend’s record'),
            style: SetkeepReferenceType.subpageTitle,
          ),
        ),
        body: SafeArea(
          top: false,
          child: RefreshIndicator(
            onRefresh: () => run(load),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                if (busy) const LinearProgressIndicator(),
                if (!busy && rows.isEmpty)
                  Text(label(context, '公開トレーニングはありません', 'No visible workouts')),
                if (rows.isNotEmpty)
                  Row(
                    children: [
                      FriendProfilePhoto(
                        radius: 34,
                        onClosed: () => run(load),
                        repository: widget.repository,
                        owner: widget.owner,
                        path:
                            (rows.first['friend_profiles']
                                    as Map?)?['avatar_path']
                                as String?,
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              friendName(rows.first),
                              style: SetkeepReferenceType.heavy(21),
                            ),
                            const SizedBox(height: 4),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => Scaffold(
                                    appBar: AppBar(
                                      title: Text(friendName(rows.first)),
                                    ),
                                    body: BodyMapPage(
                                      history: rows.map(socialWorkout).toList(),
                                    ),
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.accessibility_new, size: 17),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      label(
                                        context,
                                        '筋肉ヒートマップ',
                                        'Muscle heatmap',
                                      ),
                                      style: SetkeepReferenceType.strong(13),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    IconButton(
                      tooltip: label(context, '前の月', 'Previous month'),
                      onPressed: busy ? null : () => _moveMonth(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Text(
                        label(
                          context,
                          '${_visibleMonth.year}年 ${_visibleMonth.month}月',
                          '${_visibleMonth.year}/${_visibleMonth.month}',
                        ),
                        textAlign: TextAlign.center,
                        style: SetkeepReferenceType.heavy(21),
                      ),
                    ),
                    IconButton(
                      tooltip: label(context, '次の月', 'Next month'),
                      onPressed: busy ? null : () => _moveMonth(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                WorkoutMonthCalendar(
                  referenceTypography: true,
                  visibleMonth: _visibleMonth,
                  selectedDay: _selectedDay,
                  recordedDates: rows.map(
                    (r) => socialWorkout(r).date.toLocal(),
                  ),
                  onSelectDay: (date, _) {
                    if (busy) return;
                    setState(() {
                      _selectedDay = date;
                      selected = null;
                      comments = [];
                    });
                    run(load);
                  },
                ),
                const SizedBox(height: 22),
                Text(
                  _selectedDay == null
                      ? label(context, '日付を選択してください', 'Select a day')
                      : label(
                          context,
                          '${_selectedDay!.month}月${_selectedDay!.day}日の記録',
                          'Workouts on ${_selectedDay!.month}/${_selectedDay!.day}',
                        ),
                  style: SetkeepReferenceType.heavy(17),
                ),
                if (_selectedDay != null && shownRows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        label(
                          context,
                          'この日の記録はありません',
                          'No workouts on this day',
                        ),
                      ),
                    ),
                  ),
                if (dayWorkout != null) ...[
                  if (dayWorkouts.length == 1 &&
                      dayWorkouts.single.gymName != null)
                    _FriendGymName(dayWorkouts.single.gymName!),
                  const SizedBox(height: 10),
                  WorkoutDetailSummary(
                    workout: dayWorkout,
                    alwaysShowDuration: true,
                  ),
                  const SizedBox(height: 22),
                  for (final row in shownRows)
                    ..._dayRecordDetails(row, showGym: dayWorkouts.length > 1),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
