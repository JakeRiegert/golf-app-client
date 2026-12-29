import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../skins_model.dart' show money;
import '../skins_tracker_model.dart';
import 'blocks.dart';
import 'rm_theme.dart';

// The skins game as a money tracker. Folded, it is one card: your money large, a bar for each hole coloured by who won it,
// a small line of your money by hole, and a chip per player. Tapped, it opens a detail screen with everybody's money by
// hole as a race chart and a row for each hole. Before play starts (entries, the Start screen) the older panel is still
// what shows, passed in as [before]; the server's skins documents decide everything here.

// One colour per player: you are always the main green, the others come from this set.
Color skinsColorOf(String id, String uid, RmColors rm) {
  if (id == uid) return rm.score;
  const others = [Color(0xFF8B7CFF), Color(0xFFFFB020), Color(0xFFFF5C8A), Color(0xFF4DB8FF), Color(0xFFB6E35A), Color(0xFFFF8A4C)];
  return others[id.codeUnits.fold<int>(0, (a, b) => a + b) % others.length];
}

class SkinsGame extends StatelessWidget {
  const SkinsGame({super.key, required this.tournamentId, required this.roundId, required this.uid, required this.showMoney, required this.before});

  final String tournamentId;
  final String roundId;
  final String uid;
  // False for a spectator: the money document is not readable and nothing about money is drawn.
  final bool showMoney;
  // What shows until there are results: the existing skins panel.
  final Widget before;

  @override
  Widget build(BuildContext context) {
    final skins = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('skins');
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: skins.doc('field').snapshots(),
      builder: (context, fieldSnap) {
        final field = fieldSnap.data?.data();
        if (field == null || ((field['holes'] as List?) ?? const []).isEmpty) return before;
        if (!showMoney) return SkinsFolded(tracker: SkinsTracker.from(field, null), uid: uid, scoring: '${field['scoring']}');
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: skins.doc('fieldMoney').snapshots(),
          builder: (context, moneySnap) => moneySnap.connectionState == ConnectionState.waiting && !moneySnap.hasData
              ? const SizedBox(height: 120)
              : SkinsFolded(
            // A refused or missing money document means this person sees skins without money, as a spectator would.
            tracker: SkinsTracker.from(field, moneySnap.hasError ? null : moneySnap.data?.data()),
            uid: uid,
            scoring: '${field['scoring']}',
          ),
        );
      },
    );
  }
}

class SkinsFolded extends StatelessWidget {
  const SkinsFolded({super.key, required this.tracker, required this.uid, required this.scoring});
  final SkinsTracker tracker;
  final String uid;
  final String scoring;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final t = tracker;
    final title = 'SKINS · ${scoring == 'gross' ? 'GROSS' : 'NET'}';
    final ids = {...t.series.keys, for (final h in t.holes) ...h.leaders};
    return RmGameCard(
      color: rm.skins,
      title: title,
      status: t.isFinal ? 'FINAL' : 'LIVE',
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Theme(data: roundModeTheme(), child: SkinsDetailPage(tracker: t, uid: uid, title: title)),
      )),
      child: WithNames(
        ids: ids,
        uid: uid,
        builder: (context, name, raw) {
          final mine = t.series.containsKey(uid);
          final focus = mine ? uid : (t.order.isEmpty ? null : t.order.first);
          final big = _bigNumber(t, mine, uid);
          // A chip for everyone who won a skin and for you; the rest share one quiet line.
          final chipIds = [for (final id in t.order) if ((t.skinsBy[id] ?? 0) > 0 || id == uid) id];
          final others = [for (final id in t.order) if (!chipIds.contains(id)) id];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(big.text, style: TextStyle(color: big.color(rm), fontSize: 30, fontWeight: FontWeight.w800, height: 1.1)),
                        Text(_subline(t, mine, uid), style: TextStyle(color: rm.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (focus != null)
                    SizedBox(
                      width: 130,
                      height: 46,
                      child: CustomPaint(painter: NetChartPainter(series: {focus: t.series[focus]!}, colors: {focus: skinsColorOf(focus, uid, rm)}, highlight: focus, compact: true, zeroLine: rm.line, textColor: rm.muted, money: t.moneyKnown)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SkinsBars(tracker: t, uid: uid, height: 30),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final id in chipIds) MoneyChip(label: name(id), amount: _chipAmount(t, id), color: skinsColorOf(id, uid, rm), strong: id == uid)],
              ),
              if (others.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${others.length <= 3 ? others.map(name).join(', ') : '${others.length} others'}: ${t.moneyKnown ? others.map((id) => money(t.net[id] ?? 0, signed: true)).toSet().join(' / ') : 'no skins'}',
                    style: TextStyle(color: rm.muted, fontSize: 12),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Big {
  const _Big(this.text, this.tone);
  final String text;
  // 1 good, -1 bad, 0 neutral.
  final int tone;
  Color color(RmColors rm) => tone > 0 ? rm.score : (tone < 0 ? rm.bogey : rm.text);
}

_Big _bigNumber(SkinsTracker t, bool mine, String uid) {
  if (!t.moneyKnown) return _Big('${t.totalSkins} ${t.totalSkins == 1 ? 'skin' : 'skins'}', 0);
  if (!mine) return _Big('Pot ${money(t.potCents)}', 0);
  final net = t.net[uid] ?? 0;
  return _Big(money(net, signed: true), net > 0 ? 1 : (net < 0 ? -1 : 0));
}

String _subline(SkinsTracker t, bool mine, String uid) {
  if (!t.moneyKnown) return t.isFinal ? 'won in total' : 'won so far';
  final each = t.perSkinCents > 0 ? ' · ${money(t.perSkinCents)} each' : '';
  if (!mine) return '${t.totalSkins} ${t.totalSkins == 1 ? 'skin' : 'skins'}$each · you are not in skins';
  final count = t.skinsBy[uid] ?? 0;
  return 'you · $count ${count == 1 ? 'skin' : 'skins'}$each';
}

String _chipAmount(SkinsTracker t, String id) => t.moneyKnown ? money(t.net[id] ?? 0, signed: true) : '${t.skinsBy[id] ?? 0}';

/// The bar for each hole, as tall as the skins it was worth, in the winner's colour; a short grey stub for no skin.
class SkinsBars extends StatelessWidget {
  const SkinsBars({super.key, required this.tracker, required this.uid, required this.height});
  final SkinsTracker tracker;
  final String uid;
  final double height;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final most = tracker.mostAtStake;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final h in tracker.holes)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: h.won ? (h.skins / most).clamp(0.4, 1.0) : (h.carries ? 0.3 : 0.12),
                    child: Container(
                      decoration: BoxDecoration(
                        color: h.won ? skinsColorOf(h.winnerId!, uid, rm).withValues(alpha: h.winnerId == uid ? 1 : 0.6) : (h.carries ? rm.skins.withValues(alpha: 0.4) : rm.line),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Everyone's money by hole as lines, yours thick. [compact] draws one line with no labels (the folded card).
class NetChartPainter extends CustomPainter {
  NetChartPainter({required this.series, required this.colors, required this.highlight, required this.zeroLine, required this.textColor, required this.money, this.compact = false});

  final Map<String, List<double>> series;
  final Map<String, Color> colors;
  final String? highlight;
  final Color zeroLine;
  final Color textColor;
  final bool money;
  final bool compact;

  String _label(double v) => money ? _dollars(v) : v.round().toString();

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty) return;
    final left = compact ? 2.0 : 44.0;
    final right = compact ? 2.0 : 10.0;
    final top = compact ? 4.0 : 10.0;
    final bottom = compact ? 4.0 : 22.0;
    final all = [for (final s in series.values) ...s, 0.0];
    var lo = all.reduce((a, b) => a < b ? a : b);
    var hi = all.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1) {
      hi += 1;
      lo -= 1;
    }
    final points = series.values.first.length;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    double x(int i) => left + (points <= 1 ? 0 : i * w / (points - 1));
    double y(double v) => top + (hi - v) * h / (hi - lo);

    final grid = Paint()..color = zeroLine..strokeWidth = 1;
    void text(String s, Offset at, {bool rightAlign = false}) {
      final tp = TextPainter(text: TextSpan(text: s, style: TextStyle(color: textColor, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, rightAlign ? Offset(at.dx - tp.width, at.dy - tp.height / 2) : at);
    }

    // Break-even (zero) as a dashed line; the top and bottom values as faint lines with labels on the full chart.
    for (var dx = left; dx < size.width - right; dx += 7) {
      canvas.drawLine(Offset(dx, y(0)), Offset((dx + 3.5).clamp(0, size.width - right), y(0)), grid);
    }
    if (!compact) {
      for (final v in {lo, hi}) {
        canvas.drawLine(Offset(left, y(v)), Offset(size.width - right, y(v)), Paint()..color = zeroLine.withValues(alpha: 0.5));
        text(_label(v), Offset(left - 6, y(v)), rightAlign: true);
      }
      text(_label(0), Offset(left - 6, y(0)), rightAlign: true);
      final holes = points - 1;
      for (final i in {1, (holes / 2).round(), holes}) {
        if (i >= 1 && i <= holes) text('$i', Offset(x(i) - 3, size.height - 14));
      }
    }

    final ids = series.keys.toList()..sort((a, b) => a == highlight ? 1 : (b == highlight ? -1 : 0));
    for (final id in ids) {
      final s = series[id]!;
      final isHigh = highlight == null || id == highlight;
      final path = Path()..moveTo(x(0), y(s[0]));
      for (var i = 1; i < s.length; i++) {
        path.lineTo(x(i), y(s[i]));
      }
      final color = colors[id] ?? textColor;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = compact ? 2.5 : (id == highlight ? 3.5 : 1.8)
          ..color = color.withValues(alpha: isHigh ? 1 : 0.5),
      );
      if (!compact && isHigh) {
        for (var i = 1; i < s.length; i++) {
          if (s[i] > s[i - 1]) canvas.drawCircle(Offset(x(i), y(s[i])), id == highlight ? 4 : 3, Paint()..color = color);
        }
      }
    }
  }

  @override
  bool shouldRepaint(NetChartPainter old) => old.series != series || old.highlight != highlight || old.compact != compact;
}

String _dollars(double cents) {
  final v = cents / 100;
  final s = v == v.roundToDouble() ? v.abs().toStringAsFixed(0) : v.abs().toStringAsFixed(2);
  return '${v < 0 ? '-' : (v > 0 ? '+' : '')}\$$s';
}

class SkinsDetailPage extends StatefulWidget {
  const SkinsDetailPage({super.key, required this.tracker, required this.uid, required this.title});
  final SkinsTracker tracker;
  final String uid;
  final String title;

  @override
  State<SkinsDetailPage> createState() => _SkinsDetailPageState();
}

class _SkinsDetailPageState extends State<SkinsDetailPage> {
  // The player whose line is thick; null draws everyone alike.
  late String? _selected = widget.tracker.series.containsKey(widget.uid) ? widget.uid : (widget.tracker.order.isEmpty ? null : widget.tracker.order.first);

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final t = widget.tracker;
    final ids = {...t.series.keys, for (final h in t.holes) ...[?h.winnerId, ...h.leaders]};
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: WithNames(
        ids: ids,
        uid: widget.uid,
        builder: (context, name, raw) {
          // Everyone who won a skin, and you, get a chip; the rest are the "others" line.
          final chips = [for (final id in t.order) if ((t.skinsBy[id] ?? 0) > 0 || id == widget.uid) id];
          final others = [for (final id in t.order) if (!chips.contains(id)) id];
          final sel = _selected;
          final colors = {for (final id in t.series.keys) id: (t.skinsBy[id] ?? 0) > 0 || id == widget.uid ? skinsColorOf(id, widget.uid, rm) : rm.muted.withValues(alpha: 0.6)};
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final id in chips) _SelectChip(label: name(id), color: skinsColorOf(id, widget.uid, rm), selected: sel == id, onTap: () => setState(() => _selected = id)),
                  _SelectChip(label: 'All', color: rm.muted, selected: sel == null, onTap: () => setState(() => _selected = null)),
                ],
              ),
              const SizedBox(height: 14),
              if (sel != null && t.series.containsKey(sel)) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(t.moneyKnown ? money(t.net[sel] ?? 0, signed: true) : '${t.skinsBy[sel] ?? 0} skins', style: TextStyle(color: (t.net[sel] ?? 0) < 0 ? rm.bogey : rm.score, fontSize: 38, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_detailSub(t, sel, name), style: TextStyle(color: rm.muted, fontSize: 12)))),
                  ],
                ),
              ] else
                Text(t.moneyKnown ? 'Pot ${money(t.potCents)}${t.perSkinCents > 0 ? ' · ${money(t.perSkinCents)} a skin' : ''}' : '${t.totalSkins} skins won', style: TextStyle(color: rm.text, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              AspectRatio(
                aspectRatio: 2.1,
                child: CustomPaint(painter: NetChartPainter(series: t.series, colors: colors, highlight: sel, zeroLine: rm.line, textColor: rm.muted, money: t.moneyKnown)),
              ),
              if (others.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${others.map(name).join(', ')}: ${t.moneyKnown ? others.map((id) => money(t.net[id] ?? 0, signed: true)).toSet().join(' / ') : 'no skins'}',
                    style: TextStyle(color: rm.muted, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 18),
              Text('HOLE BY HOLE', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
              const SizedBox(height: 6),
              for (final h in t.holes) _HoleRow(hole: h, tracker: t, uid: widget.uid, name: name, selected: sel),
            ],
          );
        },
      ),
    );
  }

  String _detailSub(SkinsTracker t, String id, String Function(String) name) {
    final count = t.skinsBy[id] ?? 0;
    final skins = '$count ${count == 1 ? 'skin' : 'skins'}';
    if (!t.moneyKnown) return '${name(id)} · $skins';
    return '${name(id)} · $skins · ${money(t.perSkinCents)} each · net of the entry';
  }
}

class _SelectChip extends StatelessWidget {
  const _SelectChip({required this.label, required this.color, required this.selected, required this.onTap});
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: selected ? color.withValues(alpha: 0.3) : rm.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: selected ? color : rm.line)),
        child: Text(label, style: TextStyle(color: selected ? Colors.white : rm.muted, fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }
}

class _HoleRow extends StatelessWidget {
  const _HoleRow({required this.hole, required this.tracker, required this.uid, required this.name, required this.selected});
  final SkinHole hole;
  final SkinsTracker tracker;
  final String uid;
  final String Function(String id) name;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final h = hole;
    final winner = h.won ? h.winnerId! : null;
    final color = winner == null ? null : skinsColorOf(winner, uid, rm);
    final dim = selected != null && winner != selected;
    final text = switch (h.status) {
      'won' => '${name(winner!)} ${winner == uid ? 'win' : 'wins'}${h.skins > 1 ? ' ${h.skins} skins' : ''} with ${h.score}${h.grossBreak ? ', low gross broke the tie' : ''}',
      'tied' => 'Tied at ${h.score} (${h.leaders.map(name).join(', ')}), ${h.carries ? 'the skin carries on' : 'no skin'}',
      'none' => h.carries ? 'No skin, it carries on' : 'No skin',
      _ => 'Waiting on scores',
    };
    final amount = winner == null ? '' : (tracker.moneyKnown ? money(h.skins * tracker.perSkinCents, signed: true) : '+${h.skins}');
    return Opacity(
      opacity: dim ? 0.45 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 40, child: HoleTile(hole: h.hole, mark: winner == null ? '-' : name(winner).characters.first.toUpperCase(), color: color)),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: TextStyle(color: rm.text, fontSize: 14))),
            Text(amount, style: TextStyle(color: color ?? rm.muted, fontSize: 14, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}
