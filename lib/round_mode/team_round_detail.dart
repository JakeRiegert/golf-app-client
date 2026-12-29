import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../match_model.dart';
import '../team_model.dart';
import '../team_round_model.dart';
import 'blocks.dart';
import 'match_card.dart' show sideName;
import 'match_game.dart' show MatchDetailPage;
import 'rm_theme.dart';
import 'team_card.dart' show teamColorAt;

// A round's team points, opened from the Team points card: the score each team has banked, the projected score while
// matches are still being played, then a line per match (yours first) or, for a round counted by score, a card per team.
// A live match shows only who is ahead; its points appear once it is finished.

Color _readable(Color c) => Color.lerp(c, Colors.white, 0.4)!;

class TeamRoundDetailPage extends StatefulWidget {
  const TeamRoundDetailPage({super.key, required this.tournamentId, required this.roundId, required this.uid, required this.isAdmin, required this.spectator});
  final String tournamentId;
  final String roundId;
  final String uid;
  final bool isAdmin;
  final bool spectator;

  @override
  State<TeamRoundDetailPage> createState() => _TeamRoundDetailPageState();
}

class _TeamRoundDetailPageState extends State<TeamRoundDetailPage> {
  late final DocumentReference<Map<String, dynamic>> _tournament = FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId);
  late final DocumentReference<Map<String, dynamic>> _round = _tournament.collection('rounds').doc(widget.roundId);
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _board = _tournament.collection('standings').doc('teams').snapshots();
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _roundDoc = _round.snapshots();
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _teams = _round.collection('standings').doc('teams').snapshots();
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _match = _round.collection('standings').doc('match').snapshots();

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: const Text('TEAM POINTS', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _board,
        builder: (context, boardSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _roundDoc,
          builder: (context, roundSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _teams,
            builder: (context, teamsSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _match,
              builder: (context, matchSnap) {
                final board = teamBoardOf(boardSnap.data?.data());
                final teamsDoc = teamsSnap.data?.data();
                final round = roundSnap.data?.data();
                if (teamsDoc == null || round == null || !board.enabled) return const SizedBox.shrink();
                final view = TeamRoundView.from(teamsDoc, matchSnap.data?.data(), matchSetupOf(round));
                return _Body(view: view, board: board, round: round, page: widget);
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.view, required this.board, required this.round, required this.page});
  final TeamRoundView view;
  final TeamBoard board;
  final Map<String, dynamic> round;
  final TeamRoundDetailPage page;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final name = round['name'];
    final title = name is String && name.isNotEmpty ? name : 'This round';
    return WithNames(
      ids: view.playerIds,
      uid: page.uid,
      builder: (context, shown, raw) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Text(title, style: TextStyle(color: rm.muted, fontSize: 13)),
              const SizedBox(width: 8),
              Text(view.ended ? 'FINAL' : 'LIVE', style: TextStyle(color: view.ended ? rm.muted : rm.live, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
            ]),
          ),
          _Header(view: view, board: board),
          const SizedBox(height: 14),
          if (view.source == 'match') ..._matchLines(context, shown) else if (view.aggregate != null) ..._aggregateCards(context, shown),
        ],
      ),
    );
  }

  Color _color(String? teamId, RmColors rm) {
    final i = board.rows.indexWhere((r) => r.teamId == teamId);
    if (i < 0) return rm.muted;
    return teamColorAt(board.rows[i], i, rm);
  }

  List<Widget> _matchLines(BuildContext context, String Function(String) shown) {
    final rm = context.rm;
    final rows = view.matchesMineFirst(page.uid);
    if (rows.isEmpty) return [Text('No matches yet.', style: TextStyle(color: rm.muted, fontSize: 13))];
    final setup = matchSetupOf(round);
    void open() => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => Theme(
            data: roundModeTheme(),
            child: MatchDetailPage(
              title: 'MATCH PLAY \u00B7 ${setup.net ? 'NET' : 'GROSS'}',
              tournamentId: page.tournamentId,
              roundId: page.roundId,
              round: round,
              uid: page.uid,
              isAdmin: page.isAdmin,
              spectator: page.spectator,
            ),
          ),
        ));
    var shownMine = false;
    var shownOthers = false;
    final out = <Widget>[];
    for (final m in rows) {
      final mine = m.involves(page.uid);
      if (mine && !shownMine) {
        shownMine = true;
        out.add(_Label('YOUR MATCH'));
      } else if (!mine && !shownOthers) {
        shownOthers = true;
        if (shownMine) out.add(_Label('OTHER MATCHES'));
      }
      out.add(m.teamIds == null || m.summary == null ? _ProblemLine(row: m) : _MatchLine(row: m, color: (id) => _color(id, rm), name: shown, onTap: open));
    }
    return out;
  }

  List<Widget> _aggregateCards(BuildContext context, String Function(String) shown) {
    final rm = context.rm;
    final agg = view.aggregate!;
    return [
      Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(aggregateHeadline(agg), style: TextStyle(color: rm.muted, fontSize: 13))),
      for (final t in agg.teams) _AggregateCard(team: t, agg: agg, color: _color(t.teamId, rm), teamName: board.rows.where((r) => r.teamId == t.teamId).firstOrNull?.name ?? t.teamId, name: shown),
      if (agg.missingFormat) _Note('Stableford is not on for this round.'),
      if (agg.noHandicap > 0) _Note('${agg.noHandicap} without a handicap ${agg.noHandicap == 1 ? "does" : "do"} not count.'),
    ];
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 0, 8),
        child: Text(text, style: TextStyle(color: context.rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: TextStyle(color: context.rm.muted, fontSize: 12)));
}

// ---- the header: what each team has banked, and what it is heading for ---------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({required this.view, required this.board});
  final TeamRoundView view;
  final TeamBoard board;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final rows = board.rows;
    final decoration = BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: rm.line));
    if (rows.length != 2) return Container(padding: const EdgeInsets.all(16), decoration: decoration, child: _ManyTeams(view: view, rows: rows));
    final a = rows[0], b = rows[1];
    final ca = teamColorAt(a, 0, rm), cb = teamColorAt(b, 1, rm);
    final ta = view.totalsOf(a.teamId), tb = view.totalsOf(b.teamId);
    final projected = projectedText(view, [a.teamId, b.teamId]);
    final total = [ta.points + tb.points + ta.remaining, ta.projected + tb.projected].reduce((x, y) => x > y ? x : y);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ThreeScore(
            leftName: a.name.toUpperCase(),
            leftScore: pointsText(ta.points),
            rightName: b.name.toUpperCase(),
            rightScore: pointsText(tb.points),
            middle: 'points won',
            leftColor: _readable(ca),
            rightColor: _readable(cb),
            big: true,
          ),
          if (total > 0) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 10,
              child: CustomPaint(
                painter: _SplitBar(
                  track: rm.raised,
                  segments: [
                    _Seg(ta.points / total, ca, false),
                    _Seg((ta.projected - ta.points) / total, ca, true),
                    _Seg(1 - (ta.projected + tb.projected) / total, null, false),
                    _Seg((tb.projected - tb.points) / total, cb, true),
                    _Seg(tb.points / total, cb, false),
                  ],
                ),
              ),
            ),
          ],
          if (projected != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: Text('Projected $projected', style: TextStyle(color: rm.text, fontSize: 14))),
                GestureDetector(
                  onTap: () => _explain(context),
                  child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.info_outline, size: 18, color: rm.muted)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _explain(BuildContext context) {
    final rm = context.rm;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: rm.surface,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Text(
            view.source == 'match' ? 'Live matches count for whoever is leading. All square splits the point.' : 'Teams count at the place they hold now.',
            style: TextStyle(color: rm.text, fontSize: 15),
          ),
        ),
      ),
    );
  }
}

class _ManyTeams extends StatelessWidget {
  const _ManyTeams({required this.view, required this.rows});
  final TeamRoundView view;
  final List<TeamRow> rows;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    if (rows.isEmpty) return Text('No teams yet.', style: TextStyle(color: rm.muted, fontSize: 13));
    num shownOf(TeamRow r) => view.ended ? view.totalsOf(r.teamId).points : view.totalsOf(r.teamId).projected;
    final most = rows.map(shownOf).fold<num>(1, (a, b) => b > a ? b : a);
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          BarRow(label: rows[i].name, value: pointsText(view.totalsOf(rows[i].teamId).points), fraction: shownOf(rows[i]) / most, color: teamColorAt(rows[i], i, rm)),
      ],
    );
  }
}

class _Seg {
  const _Seg(this.fraction, this.color, this.hatched);
  final double fraction;
  final Color? color;
  final bool hatched;
}

// A bar of segments: solid for points banked, hatched for what live matches would add, empty track for the rest.
class _SplitBar extends CustomPainter {
  _SplitBar({required this.track, required this.segments});
  final Color track;
  final List<_Seg> segments;

  @override
  void paint(Canvas canvas, Size size) {
    final clip = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas.save();
    canvas.clipRRect(clip);
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    var x = 0.0;
    for (final s in segments) {
      final w = (s.fraction.clamp(0.0, 1.0)) * size.width;
      if (w > 0 && s.color != null) {
        final rect = Rect.fromLTWH(x, 0, w, size.height);
        if (s.hatched) {
          canvas.drawRect(rect, Paint()..color = s.color!.withValues(alpha: 0.22));
          canvas.save();
          canvas.clipRect(rect);
          final line = Paint()
            ..color = s.color!
            ..strokeWidth = 1.5;
          for (var d = rect.left - size.height; d < rect.right; d += 6) {
            canvas.drawLine(Offset(d, size.height), Offset(d + size.height, 0), line);
          }
          canvas.restore();
        } else {
          canvas.drawRect(rect, Paint()..color = s.color!);
        }
      }
      x += w;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SplitBar old) => old.track != track || old.segments.length != segments.length || [for (var i = 0; i < segments.length; i++) old.segments[i].fraction != segments[i].fraction].contains(true);
}

// ---- a match -------------------------------------------------------------------------------------------------------------

class _MatchLine extends StatelessWidget {
  const _MatchLine({required this.row, required this.color, required this.name, required this.onTap});
  final TeamMatchRow row;
  final Color Function(String? teamId) color;
  final String Function(String id) name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final s = row.summary!;
    final stage = row.stage;
    final lead = row.leaderSide;
    final colors = [color(row.teamIds![0]), color(row.teamIds![1])];
    final edge = lead == null ? (stage == MatchStage.toPlay ? rm.line : rm.muted) : colors[lead];

    TextStyle side(int i) => TextStyle(
          color: lead == i ? _readable(colors[i]) : rm.muted,
          fontSize: 14,
          fontWeight: lead == i ? FontWeight.w800 : FontWeight.w500,
        );

    String top;
    String center;
    TextStyle centerStyle = TextStyle(color: rm.muted, fontSize: 20, fontWeight: FontWeight.w800);
    switch (stage) {
      case MatchStage.done:
        top = s.middle == 'Final' ? 'FINAL' : s.middle.toUpperCase();
        center = '${pointsText(row.points[0])} \u2013 ${pointsText(row.points[1])}';
        if (lead != null) centerStyle = TextStyle(color: _readable(colors[lead]), fontSize: 20, fontWeight: FontWeight.w800);
      case MatchStage.live:
        top = s.sub.isEmpty ? 'LIVE' : s.sub.toUpperCase();
        center = s.middle;
        centerStyle = TextStyle(color: lead == null ? rm.muted : _readable(colors[lead]), fontSize: 17, fontWeight: FontWeight.w800);
      case MatchStage.toPlay:
        top = 'TO PLAY';
        center = 'v';
        centerStyle = TextStyle(color: rm.muted, fontSize: 15);
    }
    final banked = stage == MatchStage.live && row.points[0] + row.points[1] > 0 ? '${pointsText(row.points[0])} \u2013 ${pointsText(row.points[1])} banked' : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(color: rm.surface, border: Border.all(color: rm.line), borderRadius: BorderRadius.circular(14)),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 4, child: stage == MatchStage.done ? ColoredBox(color: edge) : CustomPaint(painter: _DashedEdge(edge))),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Text('GROUP ${s.groupOrder ?? ''}', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
                            const Spacer(),
                            Text(top, style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
                          ]),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: Text(sideName(s.sides[0], name), maxLines: 2, overflow: TextOverflow.ellipsis, style: side(0))),
                              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(center, style: centerStyle)),
                              Expanded(child: Text(sideName(s.sides[1], name), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: side(1))),
                            ],
                          ),
                          if (banked != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(banked, textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 11))),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedEdge extends CustomPainter {
  _DashedEdge(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = 0.0; y < size.height; y += 8) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedEdge old) => old.color != color;
}

class _ProblemLine extends StatelessWidget {
  const _ProblemLine({required this.row});
  final TeamMatchRow row;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final reason = problemText(row.problem);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: rm.surface, border: Border.all(color: rm.bogey), borderRadius: BorderRadius.circular(14)),
        child: Text(reason.isEmpty ? 'A match is not counted yet.' : 'Not counted: $reason.', style: TextStyle(color: rm.bogey, fontSize: 13)),
      ),
    );
  }
}

// ---- a team in a round counted by score ---------------------------------------------------------------------------------

class _AggregateCard extends StatelessWidget {
  const _AggregateCard({required this.team, required this.agg, required this.color, required this.teamName, required this.name});
  final AggTeam team;
  final AggregateView agg;
  final Color color;
  final String teamName;
  final String Function(String id) name;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final c = _readable(color);
    String fmt(num? v) => aggregateScoreText(v, stableford: agg.stableford);
    Widget chip(String text, {bool dashed = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: dashed ? null : color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(999),
            border: dashed ? Border.all(color: rm.line) : Border.all(color: color),
          ),
          child: Text(text, style: TextStyle(color: dashed ? rm.muted : c, fontSize: 12, fontWeight: FontWeight.w700)),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(color: rm.surface, border: Border.all(color: rm.line), borderRadius: BorderRadius.circular(14)),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 4, child: ColoredBox(color: color)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(team.total == null ? teamName : '$teamName \u00B7 ${ordinalOf(team.rank)}', style: TextStyle(color: c, fontSize: 15, fontWeight: FontWeight.w800))),
                            Text(fmt(team.total), style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w800)),
                            if (team.points > 0) Padding(padding: const EdgeInsets.only(left: 10), child: Text('+${pointsText(team.points)}', style: TextStyle(color: c, fontSize: 15, fontWeight: FontWeight.w800))),
                          ],
                        ),
                        if (team.counted.isNotEmpty || team.missing > 0) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final p in team.counted) chip('${name(p.playerId)} ${fmt(p.toPar)}'),
                              for (var i = 0; i < team.missing; i++) chip('No score ${fmt(agg.fill)}', dashed: true),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
