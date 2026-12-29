import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../best_ball_card_model.dart';
import '../best_ball_model.dart';
import '../side_score_model.dart' hide sideTitle;
import 'best_ball_card.dart' show BoardCardBody, BoardFilterChip, BoardPill, BoardRow, groupOrdersOf;
import 'blocks.dart';
import 'rm_model.dart' show shortName;
import 'rm_theme.dart';

// Scramble and alternate shot on the Games tab: one ball, one score per side, so it is a ranked list of sides (score to par,
// lowest wins) exactly like best ball. The folded card shows the top of the board and your side; the list page has every
// side, then the scramble's awards. The server builds the board (functions/src/sideBoard.ts); its rows have the same shape
// as best ball's.

class SideScoreGame extends StatelessWidget {
  const SideScoreGame({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = sideSetupOf(round);
    if (setup == null) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('standings').doc('sideScore').snapshots(),
      builder: (context, snap) {
        final standings = snap.data?.data();
        final entries = bestBallEntries(standings);
        final net = entries.any((e) => e.net != null);
        final ordered = bestBallOrdered(entries, net: net).where((e) => e.view(net) != null).toList();
        final thru = entries.isEmpty ? 0 : entries.map((e) => e.thru).reduce((a, b) => a > b ? a : b);
        void open() => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Theme(data: roundModeTheme(), child: SideScoreListPage(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid)),
            ));
        return RmGameCard(
          color: rm.sides,
          title: sideFormatName(setup).toUpperCase(),
          status: ordered.isEmpty ? null : (standings?['ended'] == true ? 'FINAL' : 'THRU $thru'),
          onTap: entries.isEmpty ? null : open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScrollChips(alignStart: true, spacing: 6, children: [BoardPill(net ? 'NET' : 'GROSS', rm.muted)]),
              const SizedBox(height: 10),
              if (ordered.isEmpty)
                Text(entries.isEmpty ? 'No sides yet.' : 'No holes yet.', style: TextStyle(color: rm.muted, fontSize: 12))
              else
                BoardCardBody(ordered: ordered, net: net, uid: uid, tournamentId: tournamentId, roundId: roundId),
            ],
          ),
        );
      },
    );
  }
}

class SideScoreListPage extends StatelessWidget {
  const SideScoreListPage({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = sideSetupOf(round)!;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(
        backgroundColor: rm.bg,
        surfaceTintColor: Colors.transparent,
        title: Text(sideFormatName(setup).toUpperCase(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), child: SideBoard(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid)),
    );
  }
}

/// The whole side board (net or gross, the sides ranked across the field, drives, awards, best holes). It is the body of the
/// Games-tab detail page and of the Leaderboard tab on a scramble or alternate shot round.
class SideBoard extends StatefulWidget {
  const SideBoard({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  State<SideBoard> createState() => _SideBoardState();
}

class _SideBoardState extends State<SideBoard> {
  bool? _net;
  String _filter = 'all';

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId).collection('standings').doc('sideScore').snapshots();
  late final Stream<Map<String, int>> _groups = groupOrdersOf(widget.tournamentId, widget.roundId);

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = sideSetupOf(widget.round)!;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _standings,
        builder: (context, snap) {
          final standings = snap.data?.data();
          final entries = bestBallEntries(standings);
          final canNet = entries.any((e) => e.net != null);
          final net = canNet && (_net ?? true);
          final ordered = bestBallOrdered(entries, net: net).where((e) => e.view(net) != null).toList();
          final mine = sideOf(ordered, widget.uid);
          return StreamBuilder<Map<String, int>>(
            stream: _groups,
            builder: (context, groupSnap) {
              final orders = groupSnap.data ?? const <String, int>{};
              final groupIds = {for (final e in entries) e.groupId}.toList()..sort((a, b) => (orders[a] ?? 0).compareTo(orders[b] ?? 0));
              final chips = <(String, String)>[('all', 'All sides'), if (mine != null) ('mine', 'Your group'), for (final g in groupIds) (g, 'Group ${orders[g] ?? '?'}')];
              final active = chips.any((c) => c.$1 == _filter) ? _filter : 'all';
              final shown = filterByGroup(ordered, active == 'all' ? null : (active == 'mine' ? mine?.groupId : active));
              return WithNames(
                ids: {for (final e in entries) ...e.playerIds, ...bestBallScratch(standings)},
                uid: widget.uid,
                builder: (context, name, raw) {
                  String sideName(String sideId) {
                    final e = entries.where((x) => x.sideId == sideId).firstOrNull;
                    return e == null ? '...' : sideTitle(e.playerIds, (id) => shortName(name(id)));
                  }

                  final awards = standings?['awards'] is Map ? standings!['awards'] as Map : null;
                  final myAwards = mine == null ? const <AwardLine>[] : awardLines(awards, name, sideId: mine.sideId);
                  final fieldAwards = awardLines(awards, name);
                  final even = evenStevenLine(awards, sideName);
                  final drives = mine == null || setup.minDrives <= 0 ? const <DriveLine>[] : driveLines(standings, mine.sideId, name, setup.minDrives);
                  final stories = [for (final s in ((awards?['stories'] as List?) ?? const []).take(6)) if (s is Map) s];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RmSegments(
                        labels: const ['Net', 'Gross'],
                        selected: net ? 0 : 1,
                        accent: rm.sides,
                        disabled: canNet ? const {} : const {0},
                        onSelect: (i) => setState(() => _net = i == 0),
                      ),
                      const SizedBox(height: 12),
                      if (chips.length > 2)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ScrollChips(alignStart: true, children: [for (final c in chips) BoardFilterChip(label: c.$2, on: c.$1 == active, onTap: () => setState(() => _filter = c.$1))]),
                        ),
                      if (entries.isEmpty)
                        Text('No sides yet.', style: TextStyle(color: rm.muted))
                      else
                        for (final e in shown)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: BoardRow(
                              entry: e,
                              net: net,
                              title: sideTitle(e.playerIds, name),
                              tag: groupIds.length > 1 && orders[e.groupId] != null ? 'Group ${orders[e.groupId]}' : null,
                              mine: e.playerIds.contains(widget.uid),
                            ),
                          ),
                      if (net && bestBallScratch(standings).isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 4), child: Text('Scratch: ${bestBallScratch(standings).map(raw).join(', ')}', style: TextStyle(color: rm.muted, fontSize: 12))),
                      if (drives.isNotEmpty) _Block(title: 'DRIVES', lines: [for (final d in drives) (d.text, d.state == 'ok' ? null : rm.bogey)]),
                      if (myAwards.isNotEmpty) _Block(title: 'YOUR SIDE', lines: [for (final l in myAwards) ('${l.title} \u00B7 ${l.text}', null)]),
                      if (fieldAwards.isNotEmpty || even != null) _Block(title: 'AWARDS', lines: [for (final l in fieldAwards) ('${l.title} \u00B7 ${l.text}', null), if (even != null) ('Even Steven \u00B7 $even', null)]),
                      if (stories.isNotEmpty) _Block(title: 'BEST HOLES', lines: [for (final s in stories) ('${sideName('${s['sideId']}')} \u00B7 ${storyLine(s, name)}', null)]),
                    ],
                  );
                },
              );
            },
          );
        },
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.title, required this.lines});
  final String title;
  final List<(String, Color?)> lines;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          for (final l in lines) Padding(padding: const EdgeInsets.only(top: 6), child: Text(l.$1, style: TextStyle(color: l.$2 ?? rm.text, fontSize: 14))),
        ],
      ),
    );
  }
}
