import 'package:flutter/material.dart';

import '../skins_model.dart' show money;
import '../skins_story_model.dart';
import '../skins_tracker_model.dart';
import 'rm_theme.dart';
import 'scorecard_tab.dart' show ScoreMark;
import 'skins_card.dart' show skinsColorOf;

// One hole of a skins game as a small scorecard entry, in golf's words: the winner's score drawn the way a card draws it
// (a double circle for an eagle), a tag for what it is called, a gold dot for each handicap stroke that made it a net win,
// a tag when a low gross broke a tie, and the carry. A hole still waiting on scores is dashed.

class SkinHoleRow extends StatelessWidget {
  const SkinHoleRow({super.key, required this.verdict, required this.tracker, required this.uid, required this.name, required this.selected});

  final HoleVerdict verdict;
  final SkinsTracker tracker;
  final String uid;
  final String Function(String id) name;
  // The player whose line is highlighted; other players' holes fade a little.
  final String? selected;

  static const _gold = Color(0xFFFFB020);
  static const _violet = Color(0xFF8B7CFF);

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final v = verdict;
    final winner = v.kind == HoleKind.won ? v.winnerId : null;
    final color = winner == null ? null : skinsColorOf(winner, uid, rm);
    final dim = selected != null && winner != selected;
    final carried = v.kind == HoleKind.won && (v.skins > 1 || v.carriedFrom.isNotEmpty);
    final tileColor = color ?? (v.carries || v.kind == HoleKind.tied && v.carries ? _gold : rm.line);
    final content = switch (v.kind) {
      HoleKind.won => _won(context, rm),
      HoleKind.tied => _tied(context, rm),
      HoleKind.none => _none(context, rm),
      HoleKind.open => _open(context, rm),
    };
    final amount = winner == null ? '' : (tracker.moneyKnown ? money(v.skins * tracker.perSkinCents, signed: true) : '+${v.skins}');
    return Opacity(
      opacity: dim ? 0.45 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: rm.line.withValues(alpha: 0.6)))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Tile(hole: v.hole, par: v.par, color: tileColor, dashed: winner == null && !carried, solidFill: winner != null),
            const SizedBox(width: 12),
            Expanded(child: content),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(amount, style: TextStyle(color: color ?? rm.muted, fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  // ---- a hole somebody won ------------------------------------------------------------------------------------------

  Widget _won(BuildContext context, RmColors rm) {
    final v = verdict;
    final id = v.winnerId!;
    final w = v.winner;
    final par = v.par;
    final color = skinsColorOf(id, uid, rm);
    final tags = <Widget>[
      if (v.grossTerm != null) _Tag(v.grossTerm!.toUpperCase(), rm.score),
      if (w != null && w.strokes > 0) _Tag('STROKE', _gold),
      if (v.netTerm != null) _Tag('NET ${v.netTerm!.toUpperCase()}', _violet),
      if (v.grossBreak) const _Tag('LOW GROSS WINS', _gold),
      if (v.skins > 1) _Tag('${v.skins} SKINS', _gold),
    ];
    final sub = <InlineSpan>[];
    if (w != null && v.grossBreak && v.others.isNotEmpty) {
      sub
        ..add(TextSpan(text: 'Tied at net ${w.net} with '))
        ..addAll(_players(v.others, rm))
        ..add(TextSpan(text: '. Gross ${w.gross} beats gross ${v.others.map((o) => o.gross).reduce((a, b) => a < b ? a : b)}.'));
    } else if (w != null && w.strokes > 0) {
      sub
        ..add(TextSpan(text: 'Gross ${w.gross}, '))
        ..add(_dots(w.strokes))
        ..add(TextSpan(text: ' ${w.strokes} ${w.strokes == 1 ? 'stroke' : 'strokes'} received, net ${w.net}'));
    } else if (w != null) {
      sub.add(const TextSpan(text: 'Lowest score on the hole, outright'));
    } else {
      sub.add(TextSpan(text: 'Wins with ${v.score ?? '-'}${v.grossBreak ? ', low gross broke the tie' : ''}'));
    }
    if (v.carriedFrom.isNotEmpty) sub.add(TextSpan(text: ' Carried from ${_holeList(v.carriedFrom)}.'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (w != null && par != null) ScoreMark(strokes: w.gross, par: par, color: color, size: 28),
            Text(name(id), style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w800)),
            ...tags,
          ],
        ),
        const SizedBox(height: 3),
        Text.rich(TextSpan(children: sub), style: TextStyle(color: rm.muted, fontSize: 12, height: 1.3)),
      ],
    );
  }

  // ---- a tie ---------------------------------------------------------------------------------------------------------

  Widget _tied(BuildContext context, RmColors rm) {
    final v = verdict;
    final spans = <InlineSpan>[];
    if (v.others.isNotEmpty) {
      spans.addAll(_players(v.others, rm));
      if (v.others.any((o) => o.strokes > 0)) spans.add(TextSpan(text: ' · tied at net ${v.score}'));
    } else {
      spans.add(TextSpan(text: '${v.leaders.map(name).join(', ')} at ${v.score}'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('Tied', style: TextStyle(color: v.carries ? _gold : rm.muted, fontSize: 15, fontWeight: FontWeight.w800)),
            v.carries ? const _Tag('CARRIES \u25B8', _gold) : _Tag('NO SKIN', rm.muted),
          ],
        ),
        const SizedBox(height: 3),
        Text.rich(TextSpan(children: spans), style: TextStyle(color: rm.muted, fontSize: 12, height: 1.3)),
        if (v.carries) Text(v.nextHole == null ? 'The skin rides on, but there is no hole left, so it is lost.' : 'The skin rides on to hole ${v.nextHole}.', style: TextStyle(color: _gold.withValues(alpha: 0.9), fontSize: 12)),
      ],
    );
  }

  Widget _none(BuildContext context, RmColors rm) {
    final v = verdict;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('No skin', style: TextStyle(color: rm.muted, fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(v.cutShort ? 'Not played by everyone, so it does not count.' : (v.carries ? 'Nobody could win it. It carries on.' : 'Nobody could win it.'), style: TextStyle(color: rm.muted, fontSize: 12)),
      ],
    );
  }

  Widget _open(BuildContext context, RmColors rm) {
    final v = verdict;
    final lead = v.leaders.isEmpty || v.score == null ? null : 'Low so far: ${v.leaders.map(name).join(', ')} ${v.score}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('Waiting', style: TextStyle(color: rm.muted, fontSize: 15, fontWeight: FontWeight.w800)),
            _Tag(v.waitingForEarlier ? 'ON AN EARLIER HOLE' : '${v.waitingOn} TO SCORE', rm.muted),
          ],
        ),
        if (lead != null) ...[const SizedBox(height: 3), Text(lead, style: TextStyle(color: rm.muted, fontSize: 12))],
      ],
    );
  }

  // "Sam 4, Alex 4 (dot), Max 4": gross scores with a gold dot for each stroke received.
  List<InlineSpan> _players(List<PlayerHole> ps, RmColors rm) {
    final out = <InlineSpan>[];
    for (var i = 0; i < ps.length; i++) {
      if (i > 0) out.add(const TextSpan(text: ', '));
      out.add(TextSpan(text: '${name(ps[i].id)} ${ps[i].gross}'));
      if (ps[i].strokes > 0) out.add(_dots(ps[i].strokes));
    }
    return out;
  }

  static InlineSpan _dots(int n) => TextSpan(text: ' ${'\u25CF' * n.clamp(1, 3)}', style: const TextStyle(color: _gold, fontSize: 9));

  static String _holeList(List<int> holes) => holes.length == 1 ? 'hole ${holes.first}' : 'holes ${holes.sublist(0, holes.length - 1).join(', ')} and ${holes.last}';
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: TextStyle(color: Color.lerp(color, Colors.white, 0.5), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.hole, required this.par, required this.color, required this.dashed, required this.solidFill});
  final int hole;
  final int? par;
  final Color color;
  final bool dashed;
  final bool solidFill;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final label = TextStyle(color: rm.muted, fontSize: 9, letterSpacing: 0.5);
    return CustomPaint(
      painter: _TilePainter(color: color, dashed: dashed, fill: solidFill ? color.withValues(alpha: 0.2) : null),
      child: SizedBox(
        width: 46,
        height: 58,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('HOLE', style: label),
            Text('$hole', style: TextStyle(color: rm.text, fontSize: 17, fontWeight: FontWeight.w800, height: 1.1)),
            Text(par == null ? '' : 'PAR $par', style: label),
          ],
        ),
      ),
    );
  }
}

class _TilePainter extends CustomPainter {
  _TilePainter({required this.color, required this.dashed, required this.fill});
  final Color color;
  final bool dashed;
  final Color? fill;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8));
    if (fill != null) canvas.drawRRect(box, Paint()..color = fill!);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = color;
    if (!dashed) {
      canvas.drawRRect(box, paint);
      return;
    }
    final path = Path()..addRRect(box);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, (d + 4).clamp(0, metric.length)), paint);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(_TilePainter old) => old.color != color || old.dashed != dashed || old.fill != fill;
}
