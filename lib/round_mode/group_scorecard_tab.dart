import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../round_end_panel.dart' show FinishCardButton;
import '../rounds_section.dart' show playerNameOf;
import '../scoring_helpers.dart';
import '../side_score_model.dart' show playersWithoutSide, sideFormatOn;
import 'rm_model.dart';
import 'rm_theme.dart';
import 'scorecard_tab.dart' show ScoreMark;

// The SCORECARD tab: your group's whole round on one screen, laid out like the paper card. The front nine with OUT, the
// back nine with IN and the total, a par row, and every score in its circle or box. Reading only: tap a score to go to
// that hole on the HOLE tab to change it.

/// Asks the HOLE tab to show a hole (and group). The SCORECARD tab calls it, the HOLE tab listens.
class HoleJump extends ChangeNotifier {
  int? hole;
  String? groupId;
  // True from the request until the HOLE tab has applied it.
  bool pending = false;
  void jump(int hole, String groupId) {
    this.hole = hole;
    this.groupId = groupId;
    pending = true;
    notifyListeners();
  }
}

class GroupScorecardTab extends StatefulWidget {
  const GroupScorecardTab({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.round,
    required this.groups,
    required this.uid,
    required this.isAdmin,
    required this.onOpenHole,
  });

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> groups;
  final String uid;
  final bool isAdmin;
  final void Function(int hole, String groupId) onOpenHole;

  @override
  State<GroupScorecardTab> createState() => _GroupScorecardTabState();
}

class _GroupScorecardTabState extends State<GroupScorecardTab> {
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _scores =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId).collection('scores').snapshots();

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _sideCards =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId).collection('sideCards').snapshots();

  String? _groupId;
  String _namesKey = '';
  Future<List<String>>? _names;

  Future<List<String>> _namesFor(List<String> ids) {
    final key = ids.join(',');
    if (key != _namesKey || _names == null) {
      _namesKey = key;
      _names = Future.wait([for (final id in ids) playerNameOf(id)]);
    }
    return _names!;
  }

  int get _firstHole => (widget.round['firstHole'] as num?)?.toInt() ?? 1;
  int get _holesPlanned => (widget.round['holesPlanned'] as num?)?.toInt() ?? 18;
  List<int> get _skipped => [for (final h in (widget.round['skippedHoles'] as List?) ?? const []) (h as num).toInt()];
  List<Map> get _courseHoles => [for (final h in ((widget.round['course'] as Map?)?['holes'] as List?) ?? const []) h as Map];

  int _parOf(int hole) => hole >= 1 && hole <= _courseHoles.length ? (_courseHoles[hole - 1]['par'] as num).toInt() : 4;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final groups = widget.groups;
    final mine = groups.where((g) => (g.data()['playerIds'] as List).contains(widget.uid)).firstOrNull;
    final group = groups.where((g) => g.id == _groupId).firstOrNull ?? mine ?? (widget.isAdmin ? groups.firstOrNull : null);
    if (group == null) return const _Quiet(text: 'You are not in a group this round.');
    final ids = List<String>.from(group.data()['playerIds'] as List);
    final holes = holesOfRound(_firstHole, _holesPlanned, _skipped);
    final chunks = splitNines(holes);
    if (sideFormatOn(widget.round)) return _sideCard(groups, group, mine?.id, ids, holes, chunks);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _scores,
      builder: (context, snap) {
        if (snap.hasError) return _Quiet(text: '${snap.error}');
        final rows = [
          for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            if (d.data()['playerId'] is String && d.data()['hole'] is num && d.data()['strokes'] is num)
              ScoreRow(
                playerId: d.data()['playerId'] as String,
                hole: (d.data()['hole'] as num).toInt(),
                strokes: (d.data()['strokes'] as num).toInt(),
                kind: (d.data()['kind'] as String?) ?? 'played',
                clientTime: ((d.data()['clientTime'] as num?) ?? 0).toInt(),
              ),
        ];
        final latest = latestScores(rows);
        return FutureBuilder<List<String>>(
          future: _namesFor(ids),
          builder: (context, names) {
            final short = [for (var i = 0; i < ids.length; i++) shortName(names.data?[i] ?? '...')];
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
              children: [
                if (widget.isAdmin && groups.length > 1) _picker(groups, group.id, mine?.id),
                for (var c = 0; c < chunks.length; c++) ...[
                  NineTable(
                    holes: chunks[c],
                    totalLabel: chunks.length == 1 ? null : (c == 0 ? 'OUT' : 'IN'),
                    grandTotal: c == chunks.length - 1,
                    allHoles: holes,
                    ids: ids,
                    names: short,
                    latest: latest,
                    parOf: _parOf,
                    onTap: (h) => widget.onOpenHole(h, group.id),
                  ),
                  const SizedBox(height: 14),
                ],
                if (ids.any((id) => (latest[id] ?? const {}).values.any((r) => r.isPickup))) ...[const PickupLegend(), const SizedBox(height: 8)],
                if (widget.round['status'] == 'live' && ids.contains(widget.uid)) ...[
                  const SizedBox(height: 18),
                  Text('Done? Let the organizer know.', style: TextStyle(color: rm.muted, fontSize: 12)),
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerLeft, child: FinishCardButton(tournamentId: widget.tournamentId, roundId: widget.roundId, groupId: group.id, label: 'Hand card to organizer')),
                ],
              ],
            );
          },
        );
      },
    );
  }

  // One ball per side: a row per side (its score on each hole), not per player. Reading only, the HOLE tab does not take side
  // scores in round mode yet.
  Widget _sideCard(List<QueryDocumentSnapshot<Map<String, dynamic>>> groups, QueryDocumentSnapshot<Map<String, dynamic>> group, String? mineId, List<String> ids, List<int> holes, List<List<int>> chunks) {
    final rm = context.rm;
    final sides = [
      for (final raw in (group.data()['teamSides'] as List?) ?? const [])
        if (raw is Map && raw['id'] is String) (id: raw['id'] as String, playerIds: [for (final p in (raw['playerIds'] as List?) ?? const []) '$p']),
    ];
    final bare = playersWithoutSide(ids, group.data()['teamSides']);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _sideCards,
      builder: (context, snap) {
        if (snap.hasError) return _Quiet(text: '${snap.error}');
        final latest = <String, Map<int, ScoreRow>>{};
        for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {
          final byHole = <int, ScoreRow>{};
          for (final e in ((d.data()['holes'] as Map?) ?? const {}).entries) {
            final hole = int.tryParse('${e.key}');
            final v = e.value;
            if (hole == null || v is! Map || v['strokes'] is! num) continue;
            byHole[hole] = ScoreRow(playerId: d.id, hole: hole, strokes: (v['strokes'] as num).toInt(), kind: v['kind'] == 'pickup' ? 'pickup' : 'played', clientTime: ((v['clientTime'] as num?) ?? 0).toInt());
          }
          latest[d.id] = byHole;
        }
        final everyone = [for (final s in sides) ...s.playerIds, ...bare];
        return FutureBuilder<List<String>>(
          future: _namesFor(everyone),
          builder: (context, names) {
            final byId = {for (var i = 0; i < everyone.length; i++) everyone[i]: shortName(names.data != null && names.data!.length == everyone.length ? names.data![i] : '...')};
            final titles = [for (final s in sides) s.playerIds.map((p) => byId[p] ?? '...').join(' & ')];
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
              children: [
                if (widget.isAdmin && groups.length > 1) _picker(groups, group.id, mineId),
                if (sides.isEmpty)
                  Text('No sides yet.', style: TextStyle(color: rm.muted))
                else
                  for (var c = 0; c < chunks.length; c++) ...[
                    NineTable(
                      holes: chunks[c],
                      totalLabel: chunks.length == 1 ? null : (c == 0 ? 'OUT' : 'IN'),
                      grandTotal: c == chunks.length - 1,
                      allHoles: holes,
                      ids: [for (final s in sides) s.id],
                      names: titles,
                      latest: latest,
                      parOf: _parOf,
                      nameW: 84,
                      onTap: null,
                    ),
                    const SizedBox(height: 14),
                  ],
                if (latest.values.any((m) => m.values.any((r) => r.isPickup))) ...[const PickupLegend(), const SizedBox(height: 8)],
                if (widget.round['status'] == 'live' && ids.contains(widget.uid)) ...[
                  const SizedBox(height: 18),
                  Text('Done? Let the organizer know.', style: TextStyle(color: rm.muted, fontSize: 12)),
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerLeft, child: FinishCardButton(tournamentId: widget.tournamentId, roundId: widget.roundId, groupId: group.id, label: 'Hand card to organizer')),
                ],
                if (bare.isNotEmpty) Text('Not on a side: ${bare.map((p) => byId[p] ?? '...').join(', ')}', style: TextStyle(color: rm.muted, fontSize: 12)),
              ],
            );
          },
        );
      },
    );
  }

  Widget _picker(List<QueryDocumentSnapshot<Map<String, dynamic>>> groups, String current, String? mineId) {
    final rm = context.rm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final g in groups)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('Group ${g.data()['order']}${g.id == mineId ? ' (yours)' : ''}'),
                  selected: g.id == current,
                  showCheckmark: false,
                  selectedColor: rm.score,
                  backgroundColor: rm.surface,
                  labelStyle: TextStyle(color: g.id == current ? rm.onAccent : rm.text, fontWeight: FontWeight.w700),
                  side: BorderSide.none,
                  onSelected: (_) => setState(() => _groupId = g.id),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.rm.muted))));
}

/// One half of the card: hole numbers, par, and a row per player.
class NineTable extends StatelessWidget {
  const NineTable({
    super.key,
    required this.holes,
    required this.totalLabel,
    required this.grandTotal,
    required this.allHoles,
    required this.ids,
    required this.names,
    required this.latest,
    required this.parOf,
    required this.onTap,
    this.nameW = 50,
  });

  final List<int> holes;
  final String? totalLabel; // OUT / IN, null when the round fits on one table
  final bool grandTotal; // this table also ends with the total column
  final List<int> allHoles;
  final List<String> ids;
  final List<String> names;
  final Map<String, Map<int, ScoreRow>> latest;
  final int Function(int hole) parOf;
  // Null makes the table read-only (the player card sheet).
  final ValueChanged<int>? onTap;
  // The width of the name column; a side ('Jake & Sam') needs more than a single name.
  final double nameW;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return LayoutBuilder(
      builder: (context, box) {
        const totalW = 32.0;
        final totals = (totalLabel != null ? 1 : 0) + (grandTotal ? 1 : 0);
        final cell = ((box.maxWidth - nameW - totals * totalW) / holes.length).clamp(24.0, 40.0);
        final width = nameW + holes.length * cell + totals * totalW;
        Widget head(String t, double w, {Color? color}) => SizedBox(width: w, height: 28, child: Center(child: Text(t, style: TextStyle(color: color ?? rm.muted, fontSize: 11, fontWeight: FontWeight.w800))));
        int sumPar(List<int> hs) => hs.fold(0, (a, h) => a + parOf(h));
        int? sumOf(String id, List<int> hs) {
          var any = false;
          var total = 0;
          for (final h in hs) {
            final s = latest[id]?[h];
            if (s != null) {
              any = true;
              total += s.strokes;
            }
          }
          return any ? total : null;
        }

        final table = Container(
          width: width,
          decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16)),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Row(children: [
                head('HOLE', nameW),
                for (final h in holes) head('$h', cell, color: rm.text),
                if (totalLabel != null) head(totalLabel!, totalW),
                if (grandTotal) head('TOT', totalW),
              ]),
              Row(children: [
                head('PAR', nameW),
                for (final h in holes) head('${parOf(h)}', cell),
                if (totalLabel != null) head('${sumPar(holes)}', totalW),
                if (grandTotal) head('${sumPar(allHoles)}', totalW),
              ]),
              Divider(height: 8, color: rm.line),
              for (var i = 0; i < ids.length; i++)
                Row(children: [
                  SizedBox(
                    width: nameW,
                    child: Padding(padding: const EdgeInsets.only(left: 8), child: Text(names[i], overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 12, fontWeight: FontWeight.w700))),
                  ),
                  for (final h in holes)
                    InkWell(
                      onTap: onTap == null ? null : () => onTap!(h),
                      child: SizedBox(
                        key: ValueKey('cell-${ids[i]}-$h'),
                        width: cell,
                        height: cell + 6,
                        child: Center(
                          child: latest[ids[i]]?[h] == null
                              ? Text('·', style: TextStyle(color: rm.line, fontSize: 18, fontWeight: FontWeight.w800))
                              : latest[ids[i]]![h]!.isPickup
                                  // A pickup counts as the number shown but was never holed out, so it never gets a birdie or bogey
                                  // mark: a dashed box and a P badge say "assigned, not played".
                                  ? PickupMark(key: ValueKey('pickup-${ids[i]}-$h'), strokes: latest[ids[i]]![h]!.strokes, size: cell - 3)
                                  : ScoreMark(strokes: latest[ids[i]]![h]!.strokes, par: parOf(h), color: rm.text, size: cell - 3),
                        ),
                      ),
                    ),
                  if (totalLabel != null) _Total(width: totalW, value: sumOf(ids[i], holes)),
                  if (grandTotal) _Total(width: totalW, value: sumOf(ids[i], allHoles), strong: true),
                ]),
            ],
          ),
        );
        // A very narrow screen scrolls sideways rather than squeezing the marks.
        return width > box.maxWidth ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: table) : table;
      },
    );
  }
}

/// The small "P" badge that marks a picked-up hole, on the scorecard cell and in the legend.
class PickupBadge extends StatelessWidget {
  const PickupBadge({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: rm.skins, shape: BoxShape.circle, border: Border.all(color: rm.surface, width: 1.5)),
      child: Text('P', style: TextStyle(color: rm.onAccent, fontSize: size * 0.62, fontWeight: FontWeight.w900, height: 1)),
    );
  }
}

/// A picked-up hole on a scorecard: the number inside a dashed box (no birdie or bogey mark, because it was not holed
/// out) with a [PickupBadge] on the corner. [size] is the cell it has to fit.
class PickupMark extends StatelessWidget {
  const PickupMark({super.key, required this.strokes, required this.size});
  final int strokes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final box = size * 0.84;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(box, box),
            painter: _DashedBoxPainter(color: rm.muted),
            child: SizedBox(width: box, height: box, child: Center(child: Text('$strokes', style: TextStyle(color: rm.muted, fontSize: size * 0.5, fontWeight: FontWeight.w700, height: 1)))),
          ),
          Positioned(top: -size * 0.12, right: -size * 0.14, child: PickupBadge(size: math.max(11.0, size * 0.42))),
        ],
      ),
    );
  }
}

class _DashedBoxPainter extends CustomPainter {
  const _DashedBoxPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5)));
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + 3.5, m.length)), paint);
        d += 6;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBoxPainter old) => old.color != color;
}

/// The line under a scorecard that explains the P badge. Shown only when a pickup is on the card.
class PickupLegend extends StatelessWidget {
  const PickupLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Row(
      children: [
        const PickupBadge(size: 16),
        const SizedBox(width: 8),
        Expanded(child: Text('Pickup: not holed out', style: TextStyle(color: rm.muted, fontSize: 12))),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.width, required this.value, this.strong = false});
  final double width;
  final int? value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return SizedBox(width: width, child: Center(child: Text(value == null ? '–' : '$value', style: TextStyle(color: value == null ? rm.muted : rm.text, fontSize: 13, fontWeight: strong ? FontWeight.w800 : FontWeight.w600))));
  }
}
