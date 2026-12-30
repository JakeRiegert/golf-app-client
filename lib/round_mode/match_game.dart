import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../match_card_model.dart';
import '../match_model.dart';
import '../match_panel.dart' show MatchBoard;
import 'blocks.dart';
import 'match_card.dart';
import 'rm_theme.dart';

// Match play on the Games tab: a folded card with one compact row per match (yours first), tapping opens the detail
// screen with every match in full, where players concede a hole and the organizer decides unfinished parts.

class MatchGame extends StatelessWidget {
  const MatchGame({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.isAdmin, required this.spectator});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = matchSetupOf(round);
    final title = 'MATCH PLAY \u00B7 ${setup.net ? 'NET' : 'GROSS'}';
    final stream = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('standings').doc('match').snapshots();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        final all = [for (final m in (snap.data?.data()?['matches'] as List?) ?? const []) Map<String, dynamic>.from(m as Map)];
        final matches = matchesMineFirst(all, uid);
        final summaries = [for (final m in matches) MatchSummary.from(m, setup)];
        final ids = {for (final s in summaries) for (final side in s.sides) ...side};
        void open() => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Theme(
                data: roundModeTheme(),
                child: MatchDetailPage(title: title, tournamentId: tournamentId, roundId: roundId, round: round, uid: uid, isAdmin: isAdmin, spectator: spectator),
              ),
            ));
        const shownMax = 3;
        return RmGameCard(
          color: rm.match,
          title: title,
          status: summaries.isEmpty ? null : (summaries.any((s) => s.live) ? 'LIVE' : 'FINAL'),
          onTap: open,
          child: summaries.isEmpty
              ? Text(snap.connectionState == ConnectionState.waiting ? '' : 'No matches yet.', style: TextStyle(color: rm.muted, fontSize: 12))
              : WithNames(
                  ids: ids,
                  uid: uid,
                  builder: (context, name, raw) => TeamMatchColors(
                    tournamentId: tournamentId,
                    roundId: roundId,
                    builder: (context, teamColors) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < summaries.length && i < shownMax; i++) ...[
                          if (i > 0) Divider(height: 22, color: rm.line),
                          MatchMiniCard(summary: summaries[i], uid: uid, name: name, colors: teamColors['${matches[i]['matchId']}']),
                        ],
                        if (summaries.length > shownMax)
                          Padding(padding: const EdgeInsets.only(top: 10), child: Text('+${summaries.length - shownMax} more ${summaries.length - shownMax == 1 ? 'match' : 'matches'}', style: TextStyle(color: rm.muted, fontSize: 12))),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class MatchDetailPage extends StatelessWidget {
  const MatchDetailPage({super.key, required this.title, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.isAdmin, required this.spectator});
  final String title;
  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [MatchBoard(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid, isAdmin: isAdmin, spectator: spectator, roundMode: true)],
      ),
    );
  }
}
