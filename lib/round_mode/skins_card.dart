import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../scoring_helpers.dart' show ScoreRow, holesOfRound, latestScores;
import '../skins_event_model.dart';
import '../skins_model.dart' show money;
import '../skins_story_model.dart';
import '../skins_tracker_model.dart';
import 'blocks.dart';
import 'rm_theme.dart';
import 'skins_rows.dart';

// The skins game as a money tracker. Folded, it is one card: your money large, a bar for each hole coloured by who won it,
// a small line of your money by hole, and a chip per player. Tapped, it opens a detail screen with everybody's money by
// hole as a race chart and a row for each hole in golf's words, and a switch to the whole event: every round's holes in
// one line that drops by the entry at the start of each round. A hole still waiting on scores is dashed everywhere.
// Before play starts (entries, the Start screen) the older panel is still what shows, passed in as [before]; the
// server's skins documents decide everything here.

// One colour per player: you are always the main green, the others come from this set.
Color skinsColorOf(String id, String uid, RmColors rm) {
  if (id == uid) return rm.score;
  const others = [Color(0xFF8B7CFF), Color(0xFFFFB020), Color(0xFFFF5C8A), Color(0xFF4DB8FF), Color(0xFFB6E35A), Color(0xFFFF8A4C)];
  return others[id.codeUnits.fold<int>(0, (a, b) => a + b) % others.length];
}

class SkinsGame extends StatelessWidget {
  const SkinsGame({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.showMoney, required this.before});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  // False for a spectator: the money document is not readable and nothing about money is drawn.
  final bool showMoney;
  // What shows until there are results: the existing skins panel.
  final Widget before;

  @override
  Widget build(BuildContext context) {
    final skins = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('skins');
    SkinsFolded folded(Map<String, dynamic> field, Map<String, dynamic>? money) => SkinsFolded(
          tracker: SkinsTracker.from(field, money),
          uid: uid,
          tournamentId: tournamentId,
          roundId: roundId,
          round: round,
          showMoney: showMoney,
        );
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: skins.doc('field').snapshots(),
      builder: (context, fieldSnap) {
        final field = fieldSnap.data?.data();
        if (field == null || ((field['holes'] as List?) ?? const []).isEmpty) return before;
        if (!showMoney) return folded(field, null);
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: skins.doc('fieldMoney').snapshots(),
          builder: (context, moneySnap) => moneySnap.connectionState == ConnectionState.waiting && !moneySnap.hasData
              ? const SizedBox(height: 120)
              // A refused or missing money document means this person sees skins without money, as a spectator would.
              : folded(field, moneySnap.hasError ? null : moneySnap.data?.data()),
        );
      },
    );
  }
}

class SkinsFolded extends StatelessWidget {
  const SkinsFolded({super.key, required this.tracker, required this.uid, this.tournamentId, this.roundId, this.round, this.showMoney = false, this.label = 'SKINS', this.footer, this.header});
  // Shown at the bottom of the detail screen (a group game links to the other groups there).
  final Widget? footer;
  // Shown at the top of the detail screen, above the holes (an organizer's Fix who's in).
  final Widget? header;
  // The game's name in the title: SKINS for the field, GROUP SKINS for a group's own game.
  final String label;
  final SkinsTracker tracker;
  final String uid;
  final String? tournamentId;
  final String? roundId;
  final Map<String, dynamic>? round;
  final bool showMoney;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final t = tracker;
    final title = '$label · ${t.isNet ? 'NET' : 'GROSS'}';
    final ids = {...t.series.keys, for (final h in t.holes) ...h.leaders};
    return RmGameCard(
      color: rm.skins,
      title: title,
      status: t.isFinal ? 'FINAL' : 'LIVE',
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: roundModeTheme(),
          child: SkinsDetailPage(tracker: t, uid: uid, title: title, tournamentId: tournamentId, roundId: roundId, round: round, showMoney: showMoney, footer: footer, header: header),
        ),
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
                      child: CustomPaint(
                        painter: NetChartPainter(
                          series: {focus: t.series[focus]!},
                          colors: {focus: skinsColorOf(focus, uid, rm)},
                          highlight: focus,
                          compact: true,
                          dashed: [for (final h in t.holes) h.waiting],
                          zeroLine: rm.line,
                          textColor: rm.muted,
                          money: t.moneyKnown,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SkinsBars(tracker: t, uid: uid, height: 30),
              const SizedBox(height: 12),
              ScrollChips(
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

/// "settled thru 4": the holes every score is in for. Skins on later holes are not counted yet.
String _settled(SkinsTracker t) => t.settledThru == null ? 'none settled yet' : 'settled thru ${t.settledThru}';

String _subline(SkinsTracker t, bool mine, String uid) {
  if (!t.moneyKnown) return t.isFinal ? 'won in total' : 'won · ${_settled(t)}';
  final each = t.perSkinCents > 0 ? ' · ${money(t.perSkinCents)} each' : '';
  final soFar = t.isFinal ? '' : ' · ${_settled(t)}';
  if (!mine) return '${t.totalSkins} ${t.totalSkins == 1 ? 'skin' : 'skins'}$each$soFar · you are not in skins';
  final count = t.skinsBy[uid] ?? 0;
  return 'you · $count ${count == 1 ? 'skin' : 'skins'}$each$soFar';
}

String _chipAmount(SkinsTracker t, String id) => t.moneyKnown ? money(t.net[id] ?? 0, signed: true) : '${t.skinsBy[id] ?? 0}';

/// The bar for each hole, as tall as the skins it was worth, in the winner's colour; a short grey stub for no skin, an
/// outline for a hole still waiting on scores.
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
                    heightFactor: h.won ? (h.skins / most).clamp(0.4, 1.0) : (h.waiting ? 0.3 : (h.carries ? 0.3 : 0.12)),
                    child: Container(
                      decoration: BoxDecoration(
                        color: h.won ? skinsColorOf(h.winnerId!, uid, rm).withValues(alpha: h.winnerId == uid ? 1 : 0.6) : (h.waiting ? null : (h.carries ? rm.skins.withValues(alpha: 0.4) : rm.line)),
                        border: h.waiting ? Border.all(color: rm.muted.withValues(alpha: 0.5)) : null,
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

/// Money by hole as lines, the highlighted one thick. [xs] places each point (default one hole apart); [dashed] says, for
/// each stretch between two points, that it covers a hole still waiting on scores; [dividers] mark where a round starts
/// (with its label) and [rings] the points where an entry is paid. [compact] draws one bare line (the folded card).
class NetChartPainter extends CustomPainter {
  NetChartPainter({
    required this.series,
    required this.colors,
    required this.highlight,
    required this.zeroLine,
    required this.textColor,
    required this.money,
    this.compact = false,
    this.xs,
    this.dashed = const [],
    this.dividers = const [],
    this.rings = const [],
  });

  final Map<String, List<double>> series;
  final Map<String, Color> colors;
  final String? highlight;
  final Color zeroLine;
  final Color textColor;
  final bool money;
  final bool compact;
  final List<double>? xs;
  final List<bool> dashed;
  final List<({double x, String label})> dividers;
  final List<int> rings;

  String _label(double v) => money ? _dollars(v) : v.round().toString();

  /// The player whose line passes closest to a tap (within about 28 pixels), or null for a tap on empty space.
  ({String? id, int? point}) idAt(Size size, Offset p) {
    if (series.isEmpty) return (id: null, point: null);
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
    final px = xs ?? [for (var i = 0; i < points; i++) i.toDouble()];
    final maxX = px.last <= 0 ? 1.0 : px.last;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    double x(int i) => left + px[i] * w / maxX;
    double y(double v) => top + (hi - v) * h / (hi - lo);
    String? best;
    int? bestPoint;
    var bestDist = 28.0;
    series.forEach((id, s) {
      for (var i = 1; i < s.length; i++) {
        final a = Offset(x(i - 1), y(s[i - 1]));
        final b = Offset(x(i), y(s[i]));
        final ab = b - a;
        final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
        final t = len2 == 0 ? 0.0 : (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
        final d = (a + ab * t - p).distance;
        if (d < bestDist) {
          bestDist = d;
          best = id;
          bestPoint = null;
        }
      }
    });
    // A tap right on a dot (a step up: a skin won) names that hole.
    final line = best == null ? null : series[best];
    if (line != null) {
      var nearest = 22.0;
      for (var i = 1; i < line.length; i++) {
        if (line[i] > line[i - 1] && !(i - 1 < dashed.length && dashed[i - 1])) {
          final d = (Offset(x(i), y(line[i])) - p).distance;
          if (d < nearest) {
            nearest = d;
            bestPoint = i;
          }
        }
      }
    }
    return (id: best, point: bestPoint);
  }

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
    final px = xs ?? [for (var i = 0; i < points; i++) i.toDouble()];
    final maxX = px.last <= 0 ? 1.0 : px.last;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    double x(int i) => left + px[i] * w / maxX;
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
      if (dividers.isNotEmpty) {
        for (final d in dividers) {
          final dx = left + d.x * w / maxX;
          if (d.x > 0) {
            for (var dy = top; dy < top + h; dy += 6) {
              canvas.drawLine(Offset(dx, dy), Offset(dx, (dy + 3).clamp(0, top + h)), Paint()..color = zeroLine..strokeWidth = 1);
            }
          }
          text(d.label, Offset(dx + 4, size.height - 14));
        }
      } else {
        final holes = points - 1;
        for (final i in {1, (holes / 2).round(), holes}) {
          if (i >= 1 && i <= holes) text('$i', Offset(x(i) - 3, size.height - 14));
        }
      }
    }

    final ids = series.keys.toList()..sort((a, b) => a == highlight ? 1 : (b == highlight ? -1 : 0));
    for (final id in ids) {
      final s = series[id]!;
      final isHigh = highlight == null || id == highlight;
      final color = colors[id] ?? textColor;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 2.5 : (id == highlight ? 3.5 : 1.8)
        ..color = color.withValues(alpha: isHigh ? 1 : 0.5);
      for (var i = 1; i < s.length; i++) {
        final a = Offset(x(i - 1), y(s[i - 1]));
        final b = Offset(x(i), y(s[i]));
        if (i - 1 < dashed.length && dashed[i - 1]) {
          _dashedLine(canvas, a, b, paint);
        } else {
          canvas.drawLine(a, b, paint);
        }
      }
      if (!compact && isHigh) {
        for (var i = 1; i < s.length; i++) {
          final open = i - 1 < dashed.length && dashed[i - 1];
          if (!open && s[i] > s[i - 1]) canvas.drawCircle(Offset(x(i), y(s[i])), id == highlight ? 4 : 3, Paint()..color = color);
        }
        // The gold rings: where this player's entry was paid (only drawn for one highlighted player).
        if (id == highlight) {
          for (final i in rings) {
            if (i < s.length) {
              canvas.drawCircle(Offset(x(i), y(s[i])), 5, Paint()..color = const Color(0xFFFFB020)..style = PaintingStyle.stroke..strokeWidth = 2);
            }
          }
        }
      }
    }
  }

  void _dashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      canvas.drawLine(a + dir * d, a + dir * (d + 4).clamp(0, total), paint);
      d += 8;
    }
  }

  @override
  bool shouldRepaint(NetChartPainter old) => old.series != series || old.highlight != highlight || old.compact != compact || old.dashed != dashed || old.xs != xs || old.rings != rings;
}

String _dollars(double cents) {
  final v = cents / 100;
  final s = v == v.roundToDouble() ? v.abs().toStringAsFixed(0) : v.abs().toStringAsFixed(2);
  return '${v < 0 ? '-' : (v > 0 ? '+' : '')}\$$s';
}

/// Every round of the event that played skins, read once when the screen opens.
Future<List<EventRound>> loadEventRounds(String tournamentId, {required bool showMoney}) async {
  final rounds = await FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').orderBy('number').get();
  final out = <EventRound>[];
  for (final r in rounds.docs) {
    if ((r.data()['skins'] as Map?)?['enabled'] != true) continue;
    final field = (await r.reference.collection('skins').doc('field').get()).data();
    if (field == null || ((field['holes'] as List?) ?? const []).isEmpty || field['status'] == 'cancelled') continue;
    Map<String, dynamic>? moneyDoc;
    if (showMoney) {
      try {
        moneyDoc = (await r.reference.collection('skins').doc('fieldMoney').get()).data();
      } catch (_) {
        moneyDoc = null;
      }
    }
    out.add(EventRound(number: (r.data()['number'] as num?)?.toInt() ?? out.length + 1, tracker: SkinsTracker.from(field, moneyDoc)));
  }
  return out;
}

class SkinsDetailPage extends StatefulWidget {
  const SkinsDetailPage({super.key, required this.tracker, required this.uid, required this.title, this.tournamentId, this.roundId, this.round, this.showMoney = false, this.footer, this.header});
  final Widget? footer;
  final Widget? header;
  final SkinsTracker tracker;
  final String uid;
  final String title;
  // Needed for the golf words (scores and strokes) and the whole-event view; without them the rows are plain.
  final String? tournamentId;
  final String? roundId;
  final Map<String, dynamic>? round;
  final bool showMoney;

  @override
  State<SkinsDetailPage> createState() => _SkinsDetailPageState();
}

class _SkinsDetailPageState extends State<SkinsDetailPage> {
  // The player whose line is thick; null draws everyone alike.
  late String? _selected = widget.tracker.series.containsKey(widget.uid) ? widget.uid : (widget.tracker.order.isEmpty ? null : widget.tracker.order.first);
  // The point of the chart tapped (a skin won): its hole shows under the chart. Cleared whenever the picked player changes.
  int? _point;
  bool _event = false;
  Future<List<EventRound>>? _eventRounds;

  bool get _canEvent => widget.tournamentId != null;

  void _showEvent(bool on) {
    setState(() {
      _event = on;
      _point = null;
      if (on) _eventRounds ??= loadEventRounds(widget.tournamentId!, showMoney: widget.showMoney);
    });
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          if (widget.header != null && !_event) Padding(padding: const EdgeInsets.only(bottom: 12), child: widget.header!),
          if (_canEvent)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(child: _Segment(label: 'This round', on: !_event, onTap: () => _showEvent(false))),
                  const SizedBox(width: 8),
                  Expanded(child: _Segment(label: 'Whole event', on: _event, onTap: () => _showEvent(true))),
                ],
              ),
            ),
          if (_event)
            FutureBuilder<List<EventRound>>(
              future: _eventRounds,
              builder: (context, snap) {
                if (snap.hasError) return Text('Could not load the other rounds: ${snap.error}', style: TextStyle(color: rm.muted));
                final rounds = snap.data;
                if (rounds == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                if (rounds.isEmpty) return Text('No skins yet.', style: TextStyle(color: rm.muted));
                return _EventBody(event: EventSkins.from(rounds), uid: widget.uid, selected: _selected, point: _point, onSelect: (id, point) => setState(() {
                  _selected = id;
                  _point = point;
                }));
              },
            )
          else
            _RoundBody(
              tracker: widget.tracker,
              uid: widget.uid,
              selected: _selected,
              point: _point,
              onSelect: (id, point) => setState(() {
                _selected = id;
                _point = point;
              }),
              tournamentId: widget.tournamentId,
              roundId: widget.roundId,
              round: widget.round,
            ),
          if (widget.footer != null && !_event) Padding(padding: const EdgeInsets.only(top: 12), child: widget.footer!),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: on ? rm.raised : rm.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? rm.skins : rm.line)),
        child: Text(label, style: TextStyle(color: on ? rm.text : rm.muted, fontWeight: FontWeight.w800, fontSize: 13)),
      ),
    );
  }
}

// ---- one round -------------------------------------------------------------------------------------------------------

class _RoundBody extends StatelessWidget {
  const _RoundBody({required this.tracker, required this.uid, required this.selected, required this.point, required this.onSelect, this.tournamentId, this.roundId, this.round});
  final SkinsTracker tracker;
  final String uid;
  final String? selected;
  final int? point;
  final void Function(String? id, int? point) onSelect;
  final String? tournamentId;
  final String? roundId;
  final Map<String, dynamic>? round;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    if (tournamentId == null || roundId == null || round == null) return _content(context, null);
    final ref = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId);
    // The scores and handicaps behind the skins, to say each hole in golf's words. If they cannot be read (a spectator
    // may not), the rows fall back to plain sentences.
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: ref.collection('scores').snapshots(),
      builder: (context, scoreSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: ref.collection('standings').doc('strokePlay').snapshots(),
        builder: (context, standSnap) {
          if (scoreSnap.hasError || standSnap.hasError) return _content(context, null);
          final stories = _stories(round!, scoreSnap.data, standSnap.data?.data(), t.isNet);
          return _content(context, stories);
        },
      ),
    );
  }

  Map<int, HoleStory>? _stories(Map<String, dynamic> round, QuerySnapshot<Map<String, dynamic>>? scores, Map<String, dynamic>? standings, bool net) {
    final courseHoles = [for (final h in ((round['course'] as Map?)?['holes'] as List?) ?? const []) h as Map];
    if (courseHoles.isEmpty || scores == null) return null;
    final holes = holesOfRound((round['firstHole'] as num?)?.toInt() ?? 1, (round['holesPlanned'] as num?)?.toInt() ?? 18, [for (final h in (round['skippedHoles'] as List?) ?? const []) (h as num).toInt()]);
    final rows = [
      for (final d in scores.docs)
        ScoreRow(
          playerId: d.data()['playerId'] as String,
          hole: (d.data()['hole'] as num).toInt(),
          strokes: (d.data()['strokes'] as num).toInt(),
          kind: (d.data()['kind'] as String?) ?? 'played',
          clientTime: ((d.data()['clientTime'] as num?) ?? 0).toInt(),
        ),
    ];
    final hcp = <String, int>{};
    final standRows = standings?['rows'];
    if (standRows is List) {
      for (final r in standRows) {
        if (r is Map && r['playerId'] is String && r['playingHandicap'] is num) hcp[r['playerId'] as String] = (r['playingHandicap'] as num).toInt();
      }
    }
    int parOf(int hole) => hole >= 1 && hole <= courseHoles.length ? (courseHoles[hole - 1]['par'] as num).toInt() : 4;
    int? siOf(int hole) => hole >= 1 && hole <= courseHoles.length ? (courseHoles[hole - 1]['strokeIndex'] as num?)?.toInt() : null;
    return buildHoleStories(holes: holes, parOf: parOf, strokeIndexOf: siOf, playingHandicaps: hcp, latest: latestScores(rows), net: net);
  }

  Widget _content(BuildContext context, Map<int, HoleStory>? stories) {
    final rm = context.rm;
    return WithNames(
      ids: tracker.series.keys.toSet().union({for (final h in tracker.holes) ...[?h.winnerId, ...h.leaders]}),
      uid: uid,
      builder: (context, name, raw) {
        final t = tracker;
        final chips = [for (final id in t.order) if ((t.skinsBy[id] ?? 0) > 0 || id == uid) id];
        final others = [for (final id in t.order) if (!chips.contains(id)) id];
        final sel = selected;
        final colors = {for (final id in t.series.keys) id: (t.skinsBy[id] ?? 0) > 0 || id == uid ? skinsColorOf(id, uid, rm) : rm.muted.withValues(alpha: 0.6)};
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PlayerChips(ids: chips, uid: uid, name: name, selected: sel, onSelect: (id) => onSelect(id, null)),
            const SizedBox(height: 14),
            if (sel != null && t.series.containsKey(sel))
              _BigLine(
                text: t.moneyKnown ? money(t.net[sel] ?? 0, signed: true) : '${t.skinsBy[sel] ?? 0} skins',
                negative: (t.net[sel] ?? 0) < 0,
                sub: _detailSub(t, sel, name),
              )
            else
              Text(t.moneyKnown ? 'Pot ${money(t.potCents)}${t.perSkinCents > 0 ? ' · ${money(t.perSkinCents)} a skin' : ''}' : '${t.totalSkins} skins won', style: TextStyle(color: rm.text, fontSize: 22, fontWeight: FontWeight.w800)),
            if (t.hasOpenHoles && !t.isFinal)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Dashed: waiting on scores.', style: TextStyle(color: rm.muted, fontSize: 11, height: 1.3)),
              ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 2.1,
              child: _TapChart(
                painter: NetChartPainter(series: t.series, colors: colors, highlight: sel, dashed: [for (final h in t.holes) h.waiting], zeroLine: rm.line, textColor: rm.muted, money: t.moneyKnown),
                onPick: onSelect,
              ),
            ),
            if (point != null && point! >= 1 && point! <= t.holes.length)
              _PointCallout(
                child: SkinHoleRow(verdict: verdictFor(t.holes[point! - 1], story: stories?[t.holes[point! - 1].hole], all: t.holes, index: point! - 1), tracker: t, uid: uid, name: name, selected: null),
                onClose: () => onSelect(sel, null),
              )
            else if (t.holes.any((h) => h.won))
              const SizedBox.shrink(),
            if (others.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${others.map(name).join(', ')}: ${t.moneyKnown ? others.map((id) => money(t.net[id] ?? 0, signed: true)).toSet().join(' / ') : 'no skins'}', style: TextStyle(color: rm.muted, fontSize: 12)),
              ),
            const SizedBox(height: 18),
            Text('HOLE BY HOLE', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
            const SizedBox(height: 6),
            for (var i = 0; i < t.holes.length; i++)
              SkinHoleRow(verdict: verdictFor(t.holes[i], story: stories?[t.holes[i].hole], all: t.holes, index: i), tracker: t, uid: uid, name: name, selected: sel),
          ],
        );
      },
    );
  }

  String _detailSub(SkinsTracker t, String id, String Function(String) name) {
    final count = t.skinsBy[id] ?? 0;
    final skins = '$count ${count == 1 ? 'skin' : 'skins'}';
    if (!t.moneyKnown) return '${name(id)} · $skins';
    return '${name(id)} · $skins · ${money(t.perSkinCents)} each · net of the entry';
  }
}

// ---- the whole event -------------------------------------------------------------------------------------------------

class _EventBody extends StatelessWidget {
  const _EventBody({required this.event, required this.uid, required this.selected, required this.point, required this.onSelect});
  final EventSkins event;
  final String uid;
  final String? selected;
  final int? point;
  final void Function(String? id, int? point) onSelect;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final e = event;
    return WithNames(
      ids: e.series.keys,
      uid: uid,
      builder: (context, name, raw) {
        final chips = [for (final id in e.order) if ((e.skinsBy[id] ?? 0) > 0 || id == uid) id];
        final sel = selected != null && e.series.containsKey(selected) ? selected : null;
        final colors = {for (final id in e.series.keys) id: (e.skinsBy[id] ?? 0) > 0 || id == uid ? skinsColorOf(id, uid, rm) : rm.muted.withValues(alpha: 0.6)};
        final rounds = e.rounds.length;
        final open = e.rounds.any((r) => r.tracker.hasOpenHoles && !r.tracker.isFinal);
        String fmt(double? v) => v == null ? 'out' : (e.moneyKnown ? money(v, signed: true) : '${v.round()}');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PlayerChips(ids: chips, uid: uid, name: name, selected: sel, onSelect: (id) => onSelect(id, null)),
            const SizedBox(height: 14),
            if (sel != null)
              _BigLine(
                text: e.moneyKnown ? money(e.finalOf(sel), signed: true) : '${e.skinsBy[sel] ?? 0} skins',
                negative: e.finalOf(sel) < 0,
                sub: '${name(sel)} · after $rounds ${rounds == 1 ? 'round' : 'rounds'}${e.moneyKnown ? ' · each entry is taken off at hole 1' : ''}',
              )
            else
              Text('$rounds ${rounds == 1 ? 'round' : 'rounds'} of skins', style: TextStyle(color: rm.text, fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 1.9,
              child: _TapChart(
                onPick: onSelect,
                painter: NetChartPainter(
                  series: e.series,
                  colors: colors,
                  highlight: sel,
                  xs: e.xs,
                  dashed: e.dashed,
                  dividers: e.dividers,
                  rings: e.moneyKnown ? e.rings : const [],
                  zeroLine: rm.line,
                  textColor: rm.muted,
                  money: e.moneyKnown,
                ),
              ),
            ),
            if (sel != null && point != null && e.eventPoint(point!) != null)
              _PointCallout(
                onClose: () => onSelect(sel, null),
                child: _eventLine(context, e, sel, point!, name),
              ),
            const SizedBox(height: 8),
            if (sel != null)
              Row(
                children: [
                  for (var k = 0; k < rounds; k++) ...[
                    if (k > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(10)),
                        child: Column(
                          children: [
                            Text('Round ${e.rounds[k].number}', style: TextStyle(color: rm.muted, fontSize: 11)),
                            Text(fmt(e.roundNet[sel]![k]), style: TextStyle(color: (e.roundNet[sel]![k] ?? 0) > 0 ? rm.score : ((e.roundNet[sel]![k] ?? 0) < 0 ? rm.bogey : rm.text), fontWeight: FontWeight.w800, fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            const SizedBox(height: 10),
            Text(
              e.moneyKnown
                  ? 'Gold rings: where an entry is paid.${open ? ' Dashed: waiting on scores.' : ''}'
                  : 'Skins won across the event.${open ? ' Dashed: waiting on scores.' : ''}',
              style: TextStyle(color: rm.muted, fontSize: 11, height: 1.3),
            ),
          ],
        );
      },
    );
  }
}

// A chart you can tap: the line nearest the tap becomes the selected player; a tap on empty space selects everyone.
class _TapChart extends StatelessWidget {
  const _TapChart({required this.painter, required this.onPick});
  final NetChartPainter painter;
  final void Function(String? id, int? point) onPick;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final hit = painter.idAt(Size(box.maxWidth, box.maxHeight), d.localPosition);
            onPick(hit.id, hit.point);
          },
          child: CustomPaint(size: Size(box.maxWidth, box.maxHeight), painter: painter),
        ),
      );
}

// The hole a tapped dot stands for, shown under the chart with a close button.
class _PointCallout extends StatelessWidget {
  const _PointCallout({required this.child, required this.onClose});
  final Widget child;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(12, 0, 4, 6),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: rm.line)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: child),
          IconButton(visualDensity: VisualDensity.compact, onPressed: onClose, icon: Icon(Icons.close, size: 18, color: rm.muted)),
        ],
      ),
    );
  }
}

// In the whole-event view: which round and hole a dot is, who it belongs to and what the skin paid.
Widget _eventLine(BuildContext context, EventSkins e, String id, int point, String Function(String id) name) {
  final rm = context.rm;
  final p = e.eventPoint(point)!;
  final delta = e.series[id]![point] - e.series[id]![point - 1];
  final amount = e.moneyKnown ? money(delta, signed: true) : '+${delta.round()}';
  return Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text.rich(
      TextSpan(children: [
        TextSpan(text: 'Round ${p.round} \u00B7 hole ${p.hole}\n', style: TextStyle(color: rm.muted, fontSize: 12)),
        TextSpan(text: '${name(id)} won it, $amount', style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w800)),
      ]),
    ),
  );
}

class _BigLine extends StatelessWidget {
  const _BigLine({required this.text, required this.negative, required this.sub});
  final String text;
  final bool negative;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(text, style: TextStyle(color: negative ? rm.bogey : rm.score, fontSize: 38, fontWeight: FontWeight.w800)),
        const SizedBox(width: 10),
        Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(sub, style: TextStyle(color: rm.muted, fontSize: 12)))),
      ],
    );
  }
}

class _PlayerChips extends StatelessWidget {
  const _PlayerChips({required this.ids, required this.uid, required this.name, required this.selected, required this.onSelect});
  final List<String> ids;
  final String uid;
  final String Function(String id) name;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return ScrollChips(
      children: [
        for (final id in ids) _SelectChip(label: name(id), color: skinsColorOf(id, uid, rm), selected: selected == id, onTap: () => onSelect(id)),
        _SelectChip(label: 'All', color: rm.muted, selected: selected == null, onTap: () => onSelect(null)),
      ],
    );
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
