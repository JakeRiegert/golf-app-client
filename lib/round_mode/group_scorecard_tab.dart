import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../round_end_panel.dart' show FinishCardButton;
import '../rounds_section.dart' show playerNameOf;
import '../scoring_helpers.dart';
import '../side_score_model.dart' show sideFormatOn;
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
    if (sideFormatOn(widget.round)) {
      return const _Quiet(text: 'The group scorecard for scramble and alternate shot rounds is not in round mode yet. The leaderboard shows the sides.');
    }
    final groups = widget.groups;
    final mine = groups.where((g) => (g.data()['playerIds'] as List).contains(widget.uid)).firstOrNull;
    final group = groups.where((g) => g.id == _groupId).firstOrNull ?? mine ?? (widget.isAdmin ? groups.firstOrNull : null);
    if (group == null) return const _Quiet(text: 'You are not in a group for this round. The leaderboard shows everyone.');
    final ids = List<String>.from(group.data()['playerIds'] as List);
    final holes = holesOfRound(_firstHole, _holesPlanned, _skipped);
    final chunks = splitNines(holes);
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
                Text('Tap a score to change it on that hole.', style: TextStyle(color: rm.muted, fontSize: 12)),
                if (widget.round['status'] == 'live' && ids.contains(widget.uid)) ...[
                  const SizedBox(height: 18),
                  Text('Done, or stopping early? Let the organizer know your group\'s card is in.', style: TextStyle(color: rm.muted, fontSize: 12)),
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

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return LayoutBuilder(
      builder: (context, box) {
        const nameW = 50.0;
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
                              : Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.center,
                                  children: [
                                    ScoreMark(strokes: latest[ids[i]]![h]!.strokes, par: parOf(h), color: rm.text, size: cell - 3),
                                    // A pickup counts as the number shown but was not holed out: a small star, as the old score tab does.
                                    if (latest[ids[i]]![h]!.isPickup)
                                      Positioned(top: -2, right: -1, child: Text('*', key: ValueKey('pickup-${ids[i]}-$h'), style: TextStyle(color: rm.muted, fontSize: 13, fontWeight: FontWeight.w800))),
                                  ],
                                ),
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
