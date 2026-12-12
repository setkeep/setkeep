import '../design/setkeep_reference_type.dart';

import 'package:flutter/material.dart';

import '../main.dart' show WorkoutRecord;
import 'friends_repository.dart';
import 'friends_ui.dart';

/// Reuses the same authorized feed and management/detail routes as Home.
class FriendsTabPage extends StatelessWidget {
  const FriendsTabPage({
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
  Widget build(BuildContext context) => SetkeepReferenceTypeScope(
    child: Scaffold(
      backgroundColor: const Color(0xFFF5F5F1),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(
          label(context, 'フレンド', 'Friends'),
          style: SetkeepReferenceType.heavy(22),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: FriendsRefresh.refresh,
        child: ListView(
          key: const PageStorageKey('friendsTabScroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
          children: [
            FriendsSection(
              key: ValueKey(repository?.userId ?? configuredFriends()?.userId),
              repository: repository,
              history: history,
              historyReady: historyReady,
              refreshToken: refreshToken,
            ),
          ],
        ),
      ),
    ),
  );
}
