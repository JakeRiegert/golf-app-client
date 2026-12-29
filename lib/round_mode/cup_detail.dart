import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../cup_model.dart';
import '../match_model.dart' show pointsText;
import '../team_model.dart';
import 'blocks.dart';
import 'cup_card.dart' show CupHeadline, CupScoreboard;
import 'rm_theme.dart';
import 'team_card.dart' show teamColorAt;
import 'team_round_detail.dart';

// The cup, opened from its card: the score and bar, one line when the cup is dormy, won or tied (who sealed it), a line per
// day (tap to open that day's team points) and, for the roster and organizers, the team pot.

Color _readable(Color c) => Color.lerp(c, Colors.white, 0.4)!;

TeamRow _rowOf(CupTeam t) => TeamRow(teamId: t.teamId, name: t.name, color: t.color, points: t.points, projected: t.projected, remaining: t.remaining);

class CupDetailPage extends StatelessWidget {
  const CupDetailPage({super.key, required this.tournamentId, required this.uid, required this.isAdmin, required this.spectator});
  final String tournamentId;
  final String uid;
  final bool isAdmin;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: const Text('THE CUP', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('standings').doc('teams').snapshots(),
        builder: (context, snap) {
          final view = CupView.from(snap.data?.data());
          if (!view.enabled || view.teams.length < 2) return const SizedBox.shrink();
          final banner = view.state == CupState.open ? null : view.banner;
          final sealed = ((banner?['sealed'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
          final ids = <String>{
            for (final s in sealed) ...[if (s['playerId'] is String) s['playerId'] as String, ...((s['loserIds'] as List?) ?? const []).whereType<String>()],
          };
          return WithNames(
            ids: ids,
            uid: uid,
            builder: (context, shown, raw) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: rm.line)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CupScoreboard(view: view),
                      const SizedBox(height: 12),
                      CupHeadline(view: view),
                    ],
                  ),
                ),
                if (banner != null && sealed.isNotEmpty) ..._seal(context, view, banner, sealed, shown),
                const SizedBox(height: 18),
                for (final d in view.days) _DayLine(tournamentId: tournamentId, day: d, view: view, onTap: d.stage == DayStage.toPlay ? null : () => _openDay(context, d)),
                if (!spectator) _PotFooter(tournamentId: tournamentId, view: view),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openDay(BuildContext context, CupDay day) {
    final page = Theme(data: roundModeTheme(), child: TeamRoundDetailPage(tournamentId: tournamentId, roundId: day.roundId, uid: uid, isAdmin: isAdmin, spectator: spectator));
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  // The player whose hole decided it, and under the name the hole and match. Only when a match played out hole by hole decided it.
  List<Widget> _seal(BuildContext context, CupView view, Map<String, dynamic> banner, List<Map<String, dynamic>> sealed, String Function(String) shown) {
    final rm = context.rm;
    return [
      for (final s in sealed.where((s) => s['playerId'] is String))
        Builder(builder: (_) {
          // The player's own team colour (a level cup has no leader to take it from).
          final i = view.teams.indexWhere((t) => t.name == s['winnerTeamName']);
          final color = i < 0 ? rm.text : _readable(teamColorAt(_rowOf(view.teams[i]), i, rm));
          return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(14), border: Border(left: BorderSide(color: color, width: 4))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(shown(s['playerId'] as String), style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w800)),
                Builder(builder: (_) {
                  final losers = ((s['loserIds'] as List?) ?? const []).whereType<String>().map(shown).join(' & ');
                  final parts = [
                    if (s['hole'] is num) 'Hole ${(s['hole'] as num).toInt()}',
                    if (s['margin'] is String) s['margin'] as String,
                  ];
                  final head = parts.join(' \u00B7 ');
                  final line = [if (head.isNotEmpty) head, if (losers.isNotEmpty) 'v $losers'].join(' ');
                  if (line.isEmpty) return const SizedBox.shrink();
                  return Padding(padding: const EdgeInsets.only(top: 2), child: Text(line, style: TextStyle(color: rm.muted, fontSize: 13)));
                }),
              ],
            ),
          ),
          );
        }),
    ];
  }
}

// One day: its number and name, and the points each team took from it.
class _DayLine extends StatelessWidget {
  const _DayLine({required this.tournamentId, required this.day, required this.view, required this.onTap});
  final String tournamentId;
  final CupDay day;
  final CupView view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // A cup document written before it carried each day's points has none: read them from the day's own team document.
    if (day.stage == DayStage.toPlay || day.totals.isNotEmpty) return _line(context, day);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(day.roundId).collection('standings').doc('teams').snapshots(),
      builder: (context, snap) {
        final totals = teamTotalsFrom(snap.data?.data()?['totals']);
        return _line(context, totals.isEmpty ? day : day.withTotals(totals));
      },
    );
  }

  Widget _line(BuildContext context, CupDay day) {
    final rm = context.rm;
    final teams = view.teams;
    final colors = [for (var i = 0; i < teams.length; i++) teamColorAt(_rowOf(teams[i]), i, rm)];
    final pts = [for (final t in teams) day.totalsOf(t.teamId).points];
    final top = pts.reduce((a, b) => a > b ? a : b);
    final leaders = [for (var i = 0; i < pts.length; i++) if (pts[i] == top && top > 0) i];
    final started = day.stage != DayStage.toPlay;
    final edge = day.stage == DayStage.done && leaders.length == 1 ? colors[leaders.single] : rm.line;
    final body = Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(14), border: Border(left: BorderSide(color: edge, width: 4))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('DAY ${day.number}', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
                  if (day.stage == DayStage.live) Padding(padding: const EdgeInsets.only(left: 8), child: Text('LIVE', style: TextStyle(color: rm.live, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1))),
                ]),
                if (day.name != null && day.name!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(day.name!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: started ? rm.text : rm.muted, fontSize: 14))),
              ],
            ),
          ),
          if (!started)
            Text('\u2013', style: TextStyle(color: rm.muted, fontSize: 22, fontWeight: FontWeight.w800))
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < pts.length; i++) ...[
                  if (i > 0) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(teams.length == 2 ? '\u2013' : '\u00B7', style: TextStyle(color: rm.muted, fontSize: 20, fontWeight: FontWeight.w800))),
                  Text(pointsText(pts[i]), style: TextStyle(color: leaders.contains(i) ? _readable(colors[i]) : rm.muted, fontSize: 22, fontWeight: FontWeight.w800)),
                ],
              ],
            ),
          if (onTap != null) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.chevron_right, color: rm.muted, size: 20)),
        ],
      ),
    );
    if (onTap == null) return body;
    return Semantics(button: true, label: 'Day ${day.number}, open', child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body));
  }
}

// The team pot: what it is and who takes it so far. Read refused for anyone not on the roster, so nothing shows for them.
class _PotFooter extends StatelessWidget {
  const _PotFooter({required this.tournamentId, required this.view});
  final String tournamentId;
  final CupView view;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('teamPot').doc('current').snapshots(),
      builder: (context, snap) {
        final pot = snap.hasError ? null : potViewOf(snap.data?.data());
        if (pot == null || pot.potCents <= 0) return const SizedBox.shrink();
        final names = {for (final t in view.teams) t.teamId: t.name};
        final word = potStatus(isFinal: pot.isFinal, pending: pot.pending, cupWon: view.state == CupState.won, places: pot.places.length);
        final lines = pot.returned ? ['Entries back'] : potShareLines(pot, names);
        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: rm.line)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(child: Text('TEAM POT', style: TextStyle(color: rm.team, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
                Text(word, style: TextStyle(color: word == 'LIVE' ? rm.live : (word == 'CLINCHED' ? rm.score : rm.muted), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
              ]),
              const SizedBox(height: 6),
              Text(dollarsText(pot.potCents), style: TextStyle(color: rm.text, fontSize: 28, fontWeight: FontWeight.w800)),
              for (final l in lines) Padding(padding: const EdgeInsets.only(top: 2), child: Text(l, style: TextStyle(color: rm.muted, fontSize: 14))),
            ],
          ),
        );
      },
    );
  }
}
