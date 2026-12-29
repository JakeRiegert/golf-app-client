import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../cup_model.dart';
import '../match_model.dart' show pointsText;
import '../team_model.dart';
import 'blocks.dart';
import 'cup_detail.dart';
import 'rm_theme.dart';
import 'team_card.dart' show teamColorAt;

// The cup: every round's team points added up. Two teams get the three-score row over a bar that fills from both ends toward
// the centre mark, three or more get a bar each. It is the top card of the Games tab.

Color _readable(Color c) => Color.lerp(c, Colors.white, 0.4)!;

TeamRow _rowOf(CupTeam t) => TeamRow(teamId: t.teamId, name: t.name, color: t.color, points: t.points, projected: t.projected, remaining: t.remaining);

class CupGame extends StatelessWidget {
  const CupGame({super.key, required this.tournamentId, required this.uid, required this.isAdmin, required this.spectator});
  final String tournamentId;
  final String uid;
  final bool isAdmin;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    final t = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: t.collection('standings').doc('teams').snapshots(),
      builder: (context, snap) {
        final view = CupView.from(snap.data?.data());
        if (!view.enabled || view.teams.length < 2 || view.days.isEmpty) return const SizedBox.shrink();
        final detail = Theme(data: roundModeTheme(), child: CupDetailPage(tournamentId: tournamentId, uid: uid, isAdmin: isAdmin, spectator: spectator));
        return CupCard(view: view, tournamentId: tournamentId, spectator: spectator, onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => detail)));
      },
    );
  }
}

class CupCard extends StatelessWidget {
  const CupCard({super.key, required this.view, required this.tournamentId, required this.spectator, this.onTap});
  final CupView view;
  final String tournamentId;
  final bool spectator;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return RmGameCard(
      color: rm.team,
      title: 'THE CUP',
      status: view.status,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CupScoreboard(view: view),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final d in view.days) Padding(padding: const EdgeInsets.only(right: 6), child: _DayDot(stage: d.stage)),
              const Spacer(),
              if (!spectator) _PotChip(tournamentId: tournamentId),
            ],
          ),
          const SizedBox(height: 10),
          CupHeadline(view: view),
        ],
      ),
    );
  }
}

/// The two totals over the bar (or a bar each for three teams or more).
class CupScoreboard extends StatelessWidget {
  const CupScoreboard({super.key, required this.view});
  final CupView view;

  @override
  Widget build(BuildContext context) => view.twoTeams ? _TwoTeamCup(view: view) : _ManyTeamCup(view: view);
}

/// Pine leads, Dormy, Pine wins, All square: in the colour of the team in front.
class CupHeadline extends StatelessWidget {
  const CupHeadline({super.key, required this.view});
  final CupView view;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final text = view.headline;
    if (text == null) return const SizedBox.shrink();
    final i = view.teams.indexWhere((t) => t.teamId == view.frontTeamId);
    final color = i < 0 ? rm.text : _readable(teamColorAt(_rowOf(view.teams[i]), i, rm));
    return Text(text, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w700));
  }
}

class _TwoTeamCup extends StatelessWidget {
  const _TwoTeamCup({required this.view});
  final CupView view;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final a = view.teams[0], b = view.teams[1];
    final ca = teamColorAt(_rowOf(a), 0, rm), cb = teamColorAt(_rowOf(b), 1, rm);
    final scale = view.pool ?? (a.points + b.points + a.remaining);
    return Column(
      children: [
        ThreeScore(
          leftName: a.name,
          leftScore: pointsText(a.points),
          rightName: b.name,
          rightScore: pointsText(b.points),
          middle: '\u2013',
          leftColor: a.points > b.points ? _readable(ca) : null,
          rightColor: b.points > a.points ? _readable(cb) : null,
          big: true,
        ),
        const SizedBox(height: 10),
        _CupBar(left: _Side(color: ca, points: a.points, projected: a.projected), right: _Side(color: cb, points: b.points, projected: b.projected), scale: scale, track: rm.raised, mark: rm.text),
      ],
    );
  }
}

class _ManyTeamCup extends StatelessWidget {
  const _ManyTeamCup({required this.view});
  final CupView view;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final most = view.teams.map((t) => t.projected > t.points ? t.projected : t.points).fold<num>(1, (a, b) => b > a ? b : a);
    return Column(
      children: [
        for (var i = 0; i < view.teams.length; i++)
          BarRow(label: view.teams[i].name, value: pointsText(view.teams[i].points), fraction: (view.teams[i].projected > view.teams[i].points ? view.teams[i].projected : view.teams[i].points) / most, color: teamColorAt(_rowOf(view.teams[i]), i, rm)),
      ],
    );
  }
}

class _Side {
  const _Side({required this.color, required this.points, required this.projected});
  final Color color;
  final num points;
  final num projected;
}

/// The cup bar: each team fills from its own end, solid for points won and hatched for what live matches would add, with a
/// mark in the centre (a team past it has more than half of every point there is).
class _CupBar extends StatelessWidget {
  const _CupBar({required this.left, required this.right, required this.scale, required this.track, required this.mark});
  final _Side left;
  final _Side right;
  final num scale;
  final Color track;
  final Color mark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 14,
      child: CustomPaint(painter: _CupBarPainter(left: left, right: right, scale: scale <= 0 ? 1 : scale.toDouble(), track: track, mark: mark), size: const Size(double.infinity, 14)),
    );
  }
}

class _CupBarPainter extends CustomPainter {
  _CupBarPainter({required this.left, required this.right, required this.scale, required this.track, required this.mark});
  final _Side left;
  final _Side right;
  final double scale;
  final Color track;
  final Color mark;

  void _fill(Canvas canvas, Rect rect, Color color, bool hatched) {
    if (rect.width <= 0) return;
    if (!hatched) {
      canvas.drawRect(rect, Paint()..color = color);
      return;
    }
    canvas.drawRect(rect, Paint()..color = color.withValues(alpha: 0.22));
    canvas.save();
    canvas.clipRect(rect);
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var d = rect.left - rect.height; d < rect.right; d += 6) {
      canvas.drawLine(Offset(d, rect.height), Offset(d + rect.height, 0), line);
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final w = size.width;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2)));
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    double px(num points) => (points / scale).clamp(0.0, 1.0) * w;
    // Each side stops at the centre mark at most: past it the cup is decided, and the bar would overlap itself.
    final lw = px(left.points), lp = px(left.projected < left.points ? left.points : left.projected);
    final rw = px(right.points), rp = px(right.projected < right.points ? right.points : right.projected);
    _fill(canvas, Rect.fromLTWH(0, 0, lw, h), left.color, false);
    _fill(canvas, Rect.fromLTWH(lw, 0, lp - lw, h), left.color, true);
    _fill(canvas, Rect.fromLTWH(w - rw, 0, rw, h), right.color, false);
    _fill(canvas, Rect.fromLTWH(w - rp, 0, rp - rw, h), right.color, true);
    canvas.restore();
    canvas.drawRect(Rect.fromLTWH(w / 2 - 1, -1, 2, h + 2), Paint()..color = mark);
  }

  @override
  bool shouldRepaint(_CupBarPainter o) => o.left.points != left.points || o.left.projected != left.projected || o.right.points != right.points || o.right.projected != right.projected || o.scale != scale || o.track != track;
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.stage});
  final DayStage stage;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return switch (stage) {
      DayStage.done => Container(width: 10, height: 10, decoration: BoxDecoration(color: rm.text, shape: BoxShape.circle)),
      DayStage.live => Container(width: 10, height: 10, decoration: BoxDecoration(color: rm.live, shape: BoxShape.circle)),
      DayStage.toPlay => Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: rm.muted, width: 1.5))),
    };
  }
}

// The team pot, when there is one. Roster members and organizers can read it; for anyone else the read is refused and nothing shows.
class _PotChip extends StatelessWidget {
  const _PotChip({required this.tournamentId});
  final String tournamentId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('teamPot').doc('current').snapshots(),
      builder: (context, snap) {
        final cents = snap.data?.data()?['potCents'];
        if (snap.hasError || cents is! num || cents <= 0) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(999), border: Border.all(color: rm.line)),
          child: Text('Pot ${dollarsText(cents.toInt())}', style: TextStyle(color: rm.text, fontSize: 12, fontWeight: FontWeight.w700)),
        );
      },
    );
  }
}
