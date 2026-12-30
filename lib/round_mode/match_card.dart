import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../match_card_model.dart';
import '../match_model.dart';
import '../team_model.dart' show TeamRow;
import 'blocks.dart';
import 'rm_theme.dart';
import 'team_card.dart' show teamColorAt;

// A match as the real app draws it: a three-score row (points each side, the status in grey between), then a strip with one
// tile per hole coloured by who won it. The folded card shows each match as a compact row; the detail screen shows the
// full card with the nine-hole tiles, the parts, strokes, concessions and the buttons.

/// The colour of each side: the person looking is always the main green, their opponent violet; in someone else's match the
/// sides are violet and blue.
List<Color> sideColors(MatchSummary s, String uid, RmColors rm) {
  final mine = s.sideOf(uid);
  if (mine == 0) return [rm.score, rm.match];
  if (mine == 1) return [rm.match, rm.score];
  return [rm.match, const Color(0xFF4DB8FF)];
}

/// The two team colours of each match (side 0, side 1), by match id, when the round turns its matches into team points; empty
/// otherwise. A cup match is drawn in its teams' colours instead of "you" green against violet.
class TeamMatchColors extends StatelessWidget {
  const TeamMatchColors({super.key, required this.tournamentId, required this.roundId, required this.builder});
  final String tournamentId;
  final String roundId;
  final Widget Function(BuildContext context, Map<String, List<Color>> colors) builder;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final tournament = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: tournament.collection('rounds').doc(roundId).collection('standings').doc('teams').snapshots(),
      builder: (context, roundSnap) {
        final lines = roundSnap.hasError ? null : roundSnap.data?.data();
        if (lines == null || lines['source'] != 'match') return builder(context, const {});
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: tournament.collection('standings').doc('teams').snapshots(),
          builder: (context, teamSnap) => builder(context, teamMatchColors(lines, teamSnap.hasError ? null : teamSnap.data?.data(), rm)),
        );
      },
    );
  }
}

/// matchId -> [side 0 colour, side 1 colour] from a round's team document and the tournament's team document.
Map<String, List<Color>> teamMatchColors(Map<String, dynamic> roundTeams, Map<String, dynamic>? tournamentTeams, RmColors rm) {
  final teams = [for (final t in (tournamentTeams?['teams'] as List?) ?? const []) if (t is Map) t];
  Color? colorOf(String teamId) {
    for (var i = 0; i < teams.length; i++) {
      if ('${teams[i]['teamId']}' != teamId) continue;
      return teamColorAt(TeamRow(teamId: teamId, name: '${teams[i]['name'] ?? teamId}', color: teams[i]['color'] as String?, points: 0, projected: 0, remaining: 0), i, rm);
    }
    return null;
  }

  final out = <String, List<Color>>{};
  for (final line in (roundTeams['matches'] as List?) ?? const []) {
    if (line is! Map || line['teams'] is! List || (line['teams'] as List).length != 2) continue;
    final a = colorOf('${(line['teams'] as List)[0]}'), b = colorOf('${(line['teams'] as List)[1]}');
    if (a != null && b != null) out['${line['matchId']}'] = [a, b];
  }
  return out;
}

/// "You & Sam", "Alex": the names of a side, with "You" for the person looking.
String sideName(List<String> ids, String Function(String id) name) => ids.map(name).join(' & ');

/// The score row for one match: both sides' names at the ends, the state in the middle (5&4, 2 UP thru 9, Halved) with an
/// arrow toward whoever is ahead, and the leader's name lit up. No points here; the parts below the tiles carry those.
class MatchScoreRow extends StatelessWidget {
  const MatchScoreRow({super.key, required this.summary, required this.uid, required this.name, this.big = false, this.colors});
  final MatchSummary summary;
  final String uid;
  final String Function(String id) name;
  final bool big;
  // The two side colours when they are not the usual "you" green and violet (a cup match: the teams' colours).
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final c = colors ?? sideColors(summary, uid, rm);
    final leader = summary.leader;
    Widget side(int i, TextAlign align) {
      final lit = leader == i;
      final color = leader == null ? rm.text : (lit ? Color.lerp(c[i], Colors.white, 0.3)! : rm.muted);
      return Expanded(
        child: Text(
          sideName(summary.sides[i], name),
          textAlign: align,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: big ? 18 : 15, fontWeight: lit ? FontWeight.w800 : FontWeight.w500, height: 1.15),
        ),
      );
    }

    final arrowColor = leader == null ? null : Color.lerp(c[leader], Colors.white, 0.3);
    final arrowSize = big ? 28.0 : 22.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        side(0, TextAlign.start),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leader == 0) Icon(Icons.chevron_left, size: arrowSize, color: arrowColor),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(summary.middle, textAlign: TextAlign.center, style: TextStyle(color: leader == null ? rm.muted : rm.text, fontSize: big ? 18 : 15, fontWeight: FontWeight.w800)),
                  if (summary.sub.isNotEmpty) Text(summary.sub, textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 11)),
                ],
              ),
              if (leader == 1) Icon(Icons.chevron_right, size: arrowSize, color: arrowColor),
            ],
          ),
        ),
        side(1, TextAlign.end),
      ],
    );
  }
}

/// One small tile per hole: the winner's colour, grey for a halved hole, an outline for one not yet played.
class HoleStrip extends StatelessWidget {
  const HoleStrip({super.key, required this.holes, required this.colors, this.height = 18});
  final List<HoleDot> holes;
  final List<Color> colors;
  final double height;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return SizedBox(
      height: height,
      child: Row(
        children: [
          for (final h in holes)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Container(
                  decoration: BoxDecoration(
                    color: h.winner != null ? colors[h.winner!].withValues(alpha: 0.9) : (h.halved ? rm.line : null),
                    border: h.complete ? null : Border.all(color: rm.line),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The folded view of one match: the score row over the strip.
class MatchMiniCard extends StatelessWidget {
  const MatchMiniCard({super.key, required this.summary, required this.uid, required this.name, this.colors});
  final MatchSummary summary;
  final String uid;
  final String Function(String id) name;
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MatchScoreRow(summary: summary, uid: uid, name: name, colors: colors),
        const SizedBox(height: 8),
        HoleStrip(holes: summary.holes, colors: colors ?? sideColors(summary, uid, rm)),
      ],
    );
  }
}

/// The full card for the detail screen. Buttons are given as callbacks so the screen that owns the calls stays in charge.
class MatchDetailCard extends StatelessWidget {
  const MatchDetailCard({
    super.key,
    required this.summary,
    required this.match,
    required this.setup,
    required this.uid,
    required this.name,
    required this.canConcede,
    required this.canDecide,
    required this.busy,
    required this.onConcede,
    required this.onUndo,
    required this.onDecide,
    this.colors,
    this.yards = const [],
  });

  final MatchSummary summary;
  final Map<String, dynamic> match;
  final MatchSetup setup;
  final String uid;
  final String Function(String id) name;
  final bool canConcede;
  // The organizer may decide what an unfinished part is worth once the round has ended.
  final bool canDecide;
  final bool busy;
  final VoidCallback onConcede;
  final void Function(int hole) onUndo;
  final void Function(String part) onDecide;
  // Team colours for a cup match; null draws "you" green against violet.
  final List<Color>? colors;
  // Each hole's yardage from the round's tee, by hole number minus one; empty when there is none.
  final List<int?> yards;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final s = summary;
    final colors = this.colors ?? sideColors(s, uid, rm);
    final a = sideName(s.sides[0], name);
    final b = sideName(s.sides[1], name);
    final result = match['result'] is Map ? Map<String, dynamic>.from(match['result'] as Map) : null;
    final segments = [for (final x in (result?['segments'] as List?) ?? const []) Map<String, dynamic>.from(x as Map)];
    final strokes = result == null || !setup.net ? null : strokesLine(result, name, sides: s.sides);
    final conceded = result == null ? const <Map<String, int>>[] : concededHoles(result);
    final mine = s.involves(uid);
    String initial(int i) => name(s.sides[i].first).characters.first.toUpperCase();
    final marks = initial(0) == initial(1) ? ['1', '2'] : [initial(0), initial(1)];
    final nines = splitHoles(s.holes);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: mine ? rm.raised : rm.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: mine ? rm.match : rm.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('GROUP ${s.groupOrder ?? ''}', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          MatchScoreRow(summary: s, uid: uid, name: name, big: true, colors: this.colors),
          if (s.blocked == 'mixedTables')
            _note(rm, 'Not scored: different hole rankings.')
          else if (s.blocked == 'noCourse')
            _note(rm, 'Not scored: no course yet.'),
          if (s.holes.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final nine in nines) ...[
              Row(
                children: [
                  for (var i = 0; i < 9; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: i < nine.length ? _tile(nine[i], colors, marks) : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
            ],
            // The initials on the tiles are enough unless two sides share one (then 1 and 2 need a key); a star needs its word.
            if (marks[0] == '1' || conceded.isNotEmpty)
              Text([if (marks[0] == '1') '1 = $a, 2 = $b', if (conceded.isNotEmpty) '* conceded'].join('. '), style: TextStyle(color: rm.muted, fontSize: 11)),
          ],
          // One part (a one point match) says nothing the row above does not; parts show when there are several or one waits for a decision.
          if (segments.length > 1 || (canDecide && segments.any((x) => x['state'] == 'unfinished'))) ...[
            const SizedBox(height: 12),
            for (final seg in segments) ..._segment(context, rm, seg, a, b),
          ],
          if (strokes != null) _note(rm, '$strokes on the hardest holes'),
          if (result != null && (result['handicapMissing'] as List?)?.isNotEmpty == true)
            _note(rm, 'No handicap for ${sideText([for (final id in result['handicapMissing'] as List) name('$id')])}: counted as 0.'),
          for (final c in conceded)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(Icons.flag_outlined, size: 16, color: rm.muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Hole ${c['hole']} conceded by ${c['side'] == 0 ? a : b}', style: TextStyle(color: rm.muted, fontSize: 12))),
                  if (canConcede) TextButton(onPressed: busy ? null : () => onUndo(c['hole']!), child: const Text('Take back')),
                ],
              ),
            ),
          if (canConcede)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: busy ? null : onConcede, icon: const Icon(Icons.flag_outlined, size: 18), label: const Text('Concede a hole'))),
            ),
        ],
      ),
    );
  }

  Widget _note(RmColors rm, String text) => Padding(padding: const EdgeInsets.only(top: 8), child: Text(text, style: TextStyle(color: rm.muted, fontSize: 12, height: 1.3)));

  Widget _tile(HoleDot h, List<Color> colors, List<String> marks) {
    final win = h.winner;
    final mark = win != null ? '${marks[win]}${h.conceded != null ? '*' : ''}' : (h.halved ? '\u2013' : '');
    final y = h.hole >= 1 && h.hole <= yards.length ? yards[h.hole - 1] : null;
    return HoleTile(hole: h.hole, mark: mark, color: win == null ? null : colors[win], solid: win != null, sub: y == null ? null : '$y');
  }

  List<Widget> _segment(BuildContext context, RmColors rm, Map<String, dynamic> seg, String a, String b) {
    final done = seg['points'] != null;
    final points = segmentPoints(seg, a, b);
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 82, child: Text(partName('${seg['key']}', three: setup.three), style: TextStyle(color: rm.text, fontWeight: FontWeight.w700, fontSize: 13))),
            Expanded(
              child: Text(
                '${segmentLine(seg, a, b)}${points == null ? '' : '\n$points'}',
                style: TextStyle(color: done ? rm.text : rm.muted, fontSize: 13, height: 1.3),
              ),
            ),
          ],
        ),
      ),
      if (canDecide && seg['state'] == 'unfinished')
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: busy ? null : () => onDecide('${seg['key']}'), child: Text(seg['decision'] == null ? 'Decide what it is worth' : 'Change the decision')),
        ),
    ];
  }
}

/// Cuts a match's holes into the nines a card prints.
List<List<HoleDot>> splitHoles(List<HoleDot> holes) {
  if (holes.length <= 9) return [holes];
  return [holes.sublist(0, 9), holes.sublist(9)];
}
