import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../best_ball_model.dart' show bestBallSetupOf;
import '../leaderboard_model.dart';
import '../rounds_section.dart' show playerNameOf;
import '../side_score_model.dart' show sideFormatOn;
import '../stableford_model.dart' show stablefordSetupOf;
import 'player_card_sheet.dart';
import 'best_ball_card.dart' show BestBallBoard;
import 'rm_theme.dart';
import 'side_card.dart' show SideBoard;
import 'stableford_card.dart' show StablefordBoard;

// The Leaderboard tab: the whole field. Stroke play is drawn here, from the same standings document the server keeps
// (gross or net, ranked, with how far each player is). On a scramble or alternate shot round the side board takes its place. Stableford and best ball use the same boards as their Games tab pages, under it.

class LeaderboardTab extends StatefulWidget {
  const LeaderboardTab({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  State<LeaderboardTab> createState() => _LeaderboardTabState();
}

class _LeaderboardTabState extends State<LeaderboardTab> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds')
      .doc(widget.roundId)
      .collection('standings')
      .doc('strokePlay')
      .snapshots();

  LeaderboardView? _chosen;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final sideRound = sideFormatOn(widget.round);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        if (!sideRound)
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _standings,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: rm.bogey));
              final standings = snapshot.data?.data();
              final view = _chosen ?? defaultView(standings, widget.round);
              final entries = entriesFor(standings, view);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('LEADERBOARD', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
                      if (standings?['hasHandicaps'] == true)
                        for (final v in LeaderboardView.values)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: _Pill(label: v == LeaderboardView.net ? 'Net' : 'Gross', on: v == view, onTap: () => setState(() => _chosen = v)),
                          ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(statusLine(standings), style: TextStyle(color: rm.muted, fontSize: 12)),
                  const SizedBox(height: 10),
                  if (standings == null || entries.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16)),
                      child: Text('Nothing to rank yet.', style: TextStyle(color: rm.muted)),
                    )
                  else
                    FutureBuilder<List<String>>(
                      future: Future.wait([for (final e in entries) playerNameOf(e.playerId)]),
                      builder: (context, names) {
                        final list = names.data;
                        if (list == null) return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
                        return Column(
                          children: [
                            for (var i = 0; i < entries.length; i++)
                              _Row(
                                entry: entries[i],
                                name: list[i],
                                mine: entries[i].playerId == widget.uid,
                                net: view == LeaderboardView.net,
                                onTap: () => showPlayerCard(context, tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, playerId: entries[i].playerId, name: list[i], playingHandicap: entries[i].playingHandicap, assumed: entries[i].assumed),
                              ),
                          ],
                        );
                      },
                    ),
                ],
              );
            },
          ),
        if (sideRound) SideBoard(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, uid: widget.uid),
        if (stablefordSetupOf(widget.round) != null) ...[
          const _Label('STABLEFORD'),
          StablefordBoard(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, uid: widget.uid, padding: EdgeInsets.zero, compact: true),
        ],
        if (bestBallSetupOf(widget.round) != null) ...[
          const _Label('BEST BALL'),
          BestBallBoard(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, uid: widget.uid, padding: EdgeInsets.zero),
        ],
      ],
    );
  }
}

// The small heading over a game's board, once the round plays more than one.
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(text, style: TextStyle(color: context.rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(color: on ? rm.score : rm.surface, borderRadius: BorderRadius.circular(999)),
        child: Text(label, style: TextStyle(color: on ? rm.onAccent : rm.muted, fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.name, required this.mine, required this.net, required this.onTap});
  final LeaderboardEntry entry;
  final String name;
  final bool mine;
  final bool net;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final toPar = entry.toPar;
    final scoreText = entry.noHandicap ? 'no hcp' : toParText(toPar);
    final scoreColor = entry.noHandicap || toPar == null ? rm.muted : (toPar < 0 ? rm.score : (toPar == 0 ? rm.text : rm.bogey));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: mine ? rm.raised : rm.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('lb-row-${entry.playerId}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
        children: [
          SizedBox(width: 26, child: Text(rankLabel(entry.rank, entry.tied, incomplete: entry.incomplete), textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontWeight: FontWeight.w700))),
          const SizedBox(width: 8),
          CircleAvatar(radius: 17, backgroundColor: avatarColorFor(entry.playerId, rm), child: Text(name.characters.first.toUpperCase(), style: TextStyle(color: rm.onAccent, fontWeight: FontWeight.w800))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$name${mine ? '  · you' : ''}${entry.withdrawn ? ' (withdrawn)' : ''}', overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontWeight: FontWeight.w700, fontSize: 15)),
                Text(
                  '${entry.thru == 0 ? 'not started' : 'thru ${entry.thru}'}${net && entry.playingHandicap != null ? ' · hcp ${entry.playingHandicap}${entry.assumed ? '~' : ''}' : ''}',
                  style: TextStyle(color: rm.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(scoreText, style: TextStyle(color: scoreColor, fontWeight: FontWeight.w800, fontSize: 20)),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, color: rm.muted, size: 20),
        ],
            ),
          ),
        ),
      ),
    );
  }
}
