import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../match_model.dart' show pointsText;
import '../team_model.dart';
import '../team_panel.dart' show RoundTeamsBoard;
import 'blocks.dart';
import 'rm_theme.dart';

// A round's team points as a folded card: two teams get the three-score row (the day's points each side, the state in grey
// between), three or more get a bar per team. Tapping opens the full board of how the points came about.

Color teamColorAt(TeamRow row, int index, RmColors rm) {
  final hex = row.color;
  if (hex != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
  return [rm.team, const Color(0xFF4DB8FF), rm.skins, rm.score][index % 4];
}

// A team's own colour can be dark; text on the dark card is lightened toward white.
Color _readable(Color c) => Color.lerp(c, Colors.white, 0.4)!;

class TeamPointsGame extends StatelessWidget {
  const TeamPointsGame({super.key, required this.tournamentId, required this.roundId});
  final String tournamentId;
  final String roundId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final t = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: t.collection('standings').doc('teams').snapshots(),
      builder: (context, teamSnap) {
        final board = teamBoardOf(teamSnap.data?.data());
        if (!board.enabled) return const SizedBox.shrink();
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: t.collection('rounds').doc(roundId).collection('standings').doc('teams').snapshots(),
          builder: (context, snap) {
            final doc = snap.data?.data();
            if (doc == null) return const SizedBox.shrink();
            final ended = doc['ended'] == true;
            final totals = doc['totals'] is Map ? Map<String, dynamic>.from(doc['totals'] as Map) : <String, dynamic>{};
            num pts(TeamRow r, String key) => ((totals[r.teamId] as Map?)?[key] as num?) ?? 0;
            final rows = board.rows;
            final status = ended ? 'FINAL' : 'LIVE';
            final detail = Theme(data: roundModeTheme(), child: _TeamDetailPage(tournamentId: tournamentId, roundId: roundId));
            return RmGameCard(
              color: rm.team,
              title: 'TEAM POINTS',
              status: status,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => detail)),
              child: rows.length == 2
                  ? _TwoTeams(rows: rows, points: (r) => pts(r, 'points'), projected: (r) => pts(r, 'projected'), ended: ended)
                  : _ManyTeams(rows: rows, points: (r) => pts(r, 'points'), projected: (r) => pts(r, 'projected'), ended: ended),
            );
          },
        );
      },
    );
  }
}

class _TwoTeams extends StatelessWidget {
  const _TwoTeams({required this.rows, required this.points, required this.projected, required this.ended});
  final List<TeamRow> rows;
  final num Function(TeamRow) points;
  final num Function(TeamRow) projected;
  final bool ended;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final a = rows[0];
    final b = rows[1];
    final pa = points(a), pb = points(b);
    final ja = projected(a), jb = projected(b);
    final moving = !ended && (ja != pa || jb != pb);
    return ThreeScore(
      leftName: a.name,
      leftScore: pointsText(pa),
      rightName: b.name,
      rightScore: pointsText(pb),
      middle: ended ? 'Final' : 'Today',
      middleSub: moving ? 'heading for ${pointsText(ja)}\u2013${pointsText(jb)}' : null,
      leftColor: pa > pb ? _readable(teamColorAt(a, 0, rm)) : null,
      rightColor: pb > pa ? _readable(teamColorAt(b, 1, rm)) : null,
    );
  }
}

class _ManyTeams extends StatelessWidget {
  const _ManyTeams({required this.rows, required this.points, required this.projected, required this.ended});
  final List<TeamRow> rows;
  final num Function(TeamRow) points;
  final num Function(TeamRow) projected;
  final bool ended;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    if (rows.isEmpty) return Text('No teams yet.', style: TextStyle(color: rm.muted, fontSize: 12));
    final most = rows.map((r) => ended ? points(r) : projected(r)).fold<num>(1, (a, b) => b > a ? b : a);
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          BarRow(label: rows[i].name, value: pointsText(points(rows[i])), fraction: (ended ? points(rows[i]) : projected(rows[i])) / most, color: teamColorAt(rows[i], i, rm)),
      ],
    );
  }
}

class _TeamDetailPage extends StatelessWidget {
  const _TeamDetailPage({required this.tournamentId, required this.roundId});
  final String tournamentId;
  final String roundId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: const Text('TEAM POINTS', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [RoundTeamsBoard(tournamentId: tournamentId, roundId: roundId)]),
    );
  }
}
