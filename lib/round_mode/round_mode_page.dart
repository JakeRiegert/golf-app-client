import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../slow_load.dart';
import 'games_tab.dart';
import 'group_scorecard_tab.dart';
import 'leaderboard_tab.dart';
import 'rm_model.dart';
import 'rm_theme.dart';
import 'scorecard_tab.dart';

// Round mode: the full-screen experience for the round being played. Swipeable tabs along the top (Scorecard for your
// group, Leaderboard for the whole field, Games for skins, matches and team points). Back returns to where you came from.
// Someone with no group in the round (a spectator) gets the Leaderboard and Games tabs only.

Future<void> openRoundMode(BuildContext context, {required String tournamentId, required String roundId, required String uid, required bool isAdmin}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RoundModePage(tournamentId: tournamentId, roundId: roundId, uid: uid, isAdmin: isAdmin)));

class RoundModePage extends StatefulWidget {
  const RoundModePage({super.key, required this.tournamentId, required this.roundId, required this.uid, required this.isAdmin});

  final String tournamentId;
  final String roundId;
  final String uid;
  final bool isAdmin;

  @override
  State<RoundModePage> createState() => _RoundModePageState();
}

class _RoundModePageState extends State<RoundModePage> {
  late final DocumentReference<Map<String, dynamic>> _round =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId);
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _roundDoc = _round.snapshots();
  late Stream<QuerySnapshot<Map<String, dynamic>>> _groups = _round.collection('groups').orderBy('order').snapshots();

  // Starts the two streams again, for the loading spinner that has waited too long.
  void _reload() => setState(() {
        _roundDoc = _round.snapshots();
        _groups = _round.collection('groups').orderBy('order').snapshots();
      });
  // How the SCORECARD tab sends you to a hole on the HOLE tab.
  final HoleJump _jump = HoleJump();

  @override
  void dispose() {
    _jump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: roundModeTheme(),
      child: Builder(
        builder: (context) {
          final rm = context.rm;
          return Scaffold(
            backgroundColor: rm.bg,
            body: SafeArea(
              child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: _roundDoc,
                builder: (context, roundSnap) {
                  final round = roundSnap.data?.data();
                  if (roundSnap.hasError) return _Message(back: true, text: '${roundSnap.error}');
                  if (round == null) return roundSnap.connectionState == ConnectionState.waiting ? SlowLoad(onRetry: _reload) : const _Message(back: true, text: 'This round no longer exists.');
                  return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: _groups,
                    builder: (context, groupSnap) {
                      final groups = groupSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                      final inRound = groups.any((g) => (g.data()['playerIds'] as List).contains(widget.uid));
                      final canScore = inRound || (widget.isAdmin && groups.isNotEmpty);
                      final tabs = [if (canScore) ...['HOLE', 'SCORECARD'], 'LEADERBOARD', 'GAMES'];
                      return DefaultTabController(
                        key: ValueKey(tabs.length),
                        length: tabs.length,
                        initialIndex: canScore && round['status'] != 'finalized' ? 0 : (canScore ? 2 : 0),
                        child: Builder(
                          builder: (tabContext) => Column(
                          children: [
                            _Header(round: round),
                            _Tabs(labels: tabs),
                            Expanded(
                              child: TabBarView(
                                children: [
                                  if (canScore)
                                    HoleTab(tournamentId: widget.tournamentId, roundId: widget.roundId, round: round, groups: groups, uid: widget.uid, isAdmin: widget.isAdmin, jump: _jump),
                                  if (canScore)
                                    GroupScorecardTab(
                                      tournamentId: widget.tournamentId,
                                      roundId: widget.roundId,
                                      round: round,
                                      groups: groups,
                                      uid: widget.uid,
                                      isAdmin: widget.isAdmin,
                                      onOpenHole: (hole, groupId) {
                                        _jump.jump(hole, groupId);
                                        DefaultTabController.of(tabContext).animateTo(0);
                                      },
                                    ),
                                  LeaderboardTab(tournamentId: widget.tournamentId, roundId: widget.roundId, round: round, uid: widget.uid),
                                  GamesTab(tournamentId: widget.tournamentId, roundId: widget.roundId, round: round, uid: widget.uid, isAdmin: widget.isAdmin, inRound: inRound),
                                ],
                              ),
                            ),
                          ],
                        ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.back, required this.text});
  final bool back;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_ios_new)),
      Padding(padding: const EdgeInsets.all(24), child: Text(text, style: TextStyle(color: context.rm.muted))),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.round});
  final Map<String, dynamic> round;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final name = round['name'];
    final title = name is String && name.isNotEmpty ? name : 'Round ${round['number'] ?? ''}'.trim();
    final course = (round['course'] as Map?)?['name'];
    final first = (round['firstHole'] as num?)?.toInt() ?? 1;
    final planned = (round['holesPlanned'] as num?)?.toInt() ?? 18;
    final status = round['status'] as String? ?? 'scheduled';
    final sub = [if (course is String && course.isNotEmpty) course, holesLine(first, planned)].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
      child: Row(
        children: [
          IconButton(key: const ValueKey('back'), onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_ios_new, color: rm.text, size: 20)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 17, fontWeight: FontWeight.w800)),
                Text(sub, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.muted, fontSize: 12)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(999)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (status == 'live') ...[Container(width: 8, height: 8, decoration: BoxDecoration(color: rm.live, shape: BoxShape.circle)), const SizedBox(width: 6)],
                Text(switch (status) { 'live' => 'LIVE', 'finalized' => 'FINAL', 'cancelled' => 'CANCELLED', _ => 'SCHEDULED' }, style: TextStyle(color: rm.text, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.labels});
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: rm.line))),
      child: TabBar(
        isScrollable: false,
        dividerColor: Colors.transparent,
        indicatorColor: rm.score,
        indicatorWeight: 3,
        labelColor: rm.score,
        unselectedLabelColor: rm.muted,
        labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
        unselectedLabelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
        labelPadding: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        tabs: [for (final l in labels) Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(l, maxLines: 1, softWrap: false)))],
      ),
    );
  }
}

