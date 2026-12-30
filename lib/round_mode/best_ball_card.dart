import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../best_ball_card_model.dart';
import '../best_ball_model.dart';
import '../leaderboard_model.dart' show toParText;
import 'blocks.dart';
import 'rm_model.dart' show shortName;
import 'rm_theme.dart';

// Best ball between sides on the Games tab. It is STROKE PLAY (a score to par, lowest wins), so it is drawn as a ranked
// list with E, -2, +3 and labelled that way, not as a head to head. Three levels: the folded card, the ranked list of
// every side in the field (chips pick your group or one group; ranks stay field-wide), and one side's hole by hole
// table showing every ball and which one counted.

DocumentReference<Map<String, dynamic>> _roundRef(String t, String r) => FirebaseFirestore.instance.collection('tournaments').doc(t).collection('rounds').doc(r);

Color toParColorOf(RmColors rm, int? toPar) => toPar == null ? rm.muted : (toPar < 0 ? rm.score : rm.text);

/// "STROKE PLAY", "NET 85%" or "GROSS", "1 BALL COUNTS": what kind of board this is.
List<String> bestBallPills(BestBallSetup setup, {required bool net}) => [
  'STROKE PLAY',
  net ? 'NET ${setup.allowancePercent}%' : 'GROSS',
  setup.count == 1 ? '1 BALL COUNTS' : '${setup.count} BALLS COUNT',
];

class BoardPill extends StatelessWidget {
  const BoardPill(this.text, this.color, {super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withValues(alpha: 0.6))),
    child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
  );
}

class _Pills extends StatelessWidget {
  const _Pills({required this.setup, required this.net});
  final BestBallSetup setup;
  final bool net;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return ScrollChips(alignStart: true, spacing: 6, children: [for (final p in bestBallPills(setup, net: net)) BoardPill(p, p == 'STROKE PLAY' ? rm.sides : rm.muted)]);
  }
}

/// Group numbers by group id, from the round's groups (empty until loaded or when unreadable).
Stream<Map<String, int>> groupOrdersOf(String t, String r) => _roundRef(t, r).collection('groups').snapshots().map((s) => {
  for (final d in s.docs) d.id: (d.data()['order'] as num?)?.toInt() ?? 0,
});

// ---- the folded card ----------------------------------------------------------------------------------------------

class BestBallGame extends StatelessWidget {
  const BestBallGame({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = bestBallSetupOf(round);
    if (setup == null) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _roundRef(tournamentId, roundId).collection('standings').doc('bestBall').snapshots(),
      builder: (context, snap) {
        final standings = snap.data?.data();
        final entries = bestBallEntries(standings);
        final net = bestBallPlaying(standings) != null;
        final ordered = bestBallOrdered(entries, net: net).where((e) => e.view(net) != null).toList();
        void open() => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Theme(data: roundModeTheme(), child: BestBallListPage(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid)),
            ));
        final thru = entries.isEmpty ? 0 : entries.map((e) => e.thru).reduce((a, b) => a > b ? a : b);
        return RmGameCard(
          color: rm.sides,
          title: 'BEST BALL',
          status: ordered.isEmpty ? null : (standings?['ended'] == true ? 'FINAL' : 'THRU $thru'),
          onTap: entries.isEmpty ? null : open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Pills(setup: setup, net: net),
              const SizedBox(height: 10),
              if (ordered.isEmpty)
                Text(entries.isEmpty ? 'No sides yet.' : 'No holes yet.', style: TextStyle(color: rm.muted, fontSize: 12))
              else
                BoardCardBody(ordered: ordered, net: net, uid: uid, tournamentId: tournamentId, roundId: roundId),
            ],
          ),
        );
      },
    );
  }
}

class BoardCardBody extends StatelessWidget {
  const BoardCardBody({super.key, required this.ordered, required this.net, required this.uid, required this.tournamentId, required this.roundId});

  final List<BestBallEntry> ordered;
  final bool net;
  final String uid;
  final String tournamentId;
  final String roundId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final mine = sideOf(ordered, uid);
    final focus = mine ?? ordered.first;
    final shown = <BestBallEntry>[...ordered.take(3)];
    if (mine != null && !shown.contains(mine)) shown.add(mine);
    return StreamBuilder<Map<String, int>>(
      stream: groupOrdersOf(tournamentId, roundId),
      builder: (context, groups) => WithNames(
        ids: {for (final e in ordered) ...e.playerIds},
        uid: uid,
        builder: (context, name, raw) {
          String title(BestBallEntry e) => sideTitle(e.playerIds, (id) => shortName(name(id)));
          final more = ordered.length - shown.length;
          final multiGroup = ordered.map((e) => e.groupId).toSet().length > 1;
          final v = focus.view(net)!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(toParText(v.toPar), style: TextStyle(color: mine != null ? rm.score : toParColorOf(rm, v.toPar), fontSize: 30, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      mine != null ? '${bestBallPos(focus, net: net)} \u00B7 ${standingLine(focus, ordered, net, title)}' : 'Leaders: ${title(focus)}',
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: rm.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
              if (mine != null) Text(title(focus), style: TextStyle(color: rm.muted, fontSize: 12)),
              const SizedBox(height: 8),
              for (final e in shown)
                BoardRow(
                  entry: e,
                  net: net,
                  title: title(e),
                  tag: multiGroup && groups.data?[e.groupId] != null ? 'G${groups.data![e.groupId]}' : null,
                  mine: e.playerIds.contains(uid),
                  compact: true,
                ),
              const SizedBox(height: 4),
              if (more > 0) Text('+$more more', style: TextStyle(color: rm.muted, fontSize: 12)),
            ],
          );
        },
      ),
    );
  }
}

/// One side on the board: place, names, group tag, thru and score to par.
class BoardRow extends StatelessWidget {
  const BoardRow({super.key, required this.entry, required this.net, required this.title, required this.tag, required this.mine, this.compact = false, this.onTap});

  final BestBallEntry entry;
  final bool net;
  final String title;
  final String? tag;
  final bool mine;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final v = entry.view(net);
    final row = Container(
      padding: EdgeInsets.symmetric(vertical: compact ? 6 : 11, horizontal: compact ? 0 : 12),
      decoration: compact
          ? BoxDecoration(border: Border(top: BorderSide(color: rm.line)))
          : BoxDecoration(color: mine ? rm.score.withValues(alpha: 0.1) : rm.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: mine ? rm.score : rm.line)),
      child: Row(
        children: [
          SizedBox(width: compact ? 26 : 32, child: Text(bestBallPos(entry, net: net), style: TextStyle(color: rm.muted, fontSize: 13))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mine ? rm.score : rm.text, fontWeight: mine ? FontWeight.w800 : FontWeight.w600, fontSize: 14)),
                if (!compact) Text('${tag != null ? '$tag \u00B7 ' : ''}${entry.thru == 0 ? 'not started' : 'thru ${entry.thru}'}', style: TextStyle(color: rm.muted, fontSize: 11)),
              ],
            ),
          ),
          if (compact && tag != null) Padding(padding: const EdgeInsets.only(right: 8), child: Text(tag!, style: TextStyle(color: rm.muted, fontSize: 11))),
          Text(v == null ? '-' : toParText(v.toPar), style: TextStyle(color: toParColorOf(rm, v?.toPar), fontSize: compact ? 15 : 18, fontWeight: FontWeight.w800)),
          if (onTap != null) Icon(Icons.chevron_right, size: 18, color: rm.muted),
        ],
      ),
    );
    return onTap == null ? row : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: Padding(padding: const EdgeInsets.only(bottom: 8), child: row));
  }
}

// ---- the ranked list ----------------------------------------------------------------------------------------------

class BestBallListPage extends StatelessWidget {
  const BestBallListPage({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: rm.bg,
        surfaceTintColor: Colors.transparent,
        title: const Text('BEST BALL', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(child: BestBallBoard(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid)),
    );
  }
}

/// The ranked best ball sides (Net | Gross, group chips, a row per side), as the list page and the Leaderboard tab both
/// show it. It does not scroll by itself.
class BestBallBoard extends StatefulWidget {
  const BestBallBoard({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 28)});

  final EdgeInsets padding;
  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  State<BestBallBoard> createState() => _BestBallBoardState();
}

class _BestBallBoardState extends State<BestBallBoard> {
  bool? _net;
  // null = every side, 'mine' = my group, else a group id.
  String _filter = 'all';

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings = _roundRef(widget.tournamentId, widget.roundId).collection('standings').doc('bestBall').snapshots();
  late final Stream<Map<String, int>> _groups = groupOrdersOf(widget.tournamentId, widget.roundId);

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = bestBallSetupOf(widget.round);
    if (setup == null) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _standings,
        builder: (context, snap) {
          final standings = snap.data?.data();
          final canNet = bestBallPlaying(standings) != null;
          final net = canNet && (_net ?? true);
          final entries = bestBallEntries(standings);
          final ordered = bestBallOrdered(entries, net: net);
          final mine = sideOf(ordered, widget.uid);
          return StreamBuilder<Map<String, int>>(
            stream: _groups,
            builder: (context, groupSnap) {
              final orders = groupSnap.data ?? const <String, int>{};
              final groupIds = {for (final e in entries) e.groupId}.toList()..sort((a, b) => (orders[a] ?? 0).compareTo(orders[b] ?? 0));
              final chips = <(String, String)>[('all', 'All sides'), if (mine != null) ('mine', 'Your group'), for (final g in groupIds) (g, 'Group ${orders[g] ?? '?'}')];
              final active = chips.any((c) => c.$1 == _filter) ? _filter : 'all';
              final shown = filterByGroup(ordered, active == 'all' ? null : (active == 'mine' ? mine?.groupId : active));
              return WithNames(
                ids: {for (final e in entries) ...e.playerIds},
                uid: widget.uid,
                builder: (context, name, raw) => Padding(
                  padding: widget.padding,
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RmSegments(
                      labels: const ['Net', 'Gross'],
                      selected: net ? 0 : 1,
                      accent: rm.sides,
                      disabled: canNet ? const {} : const {0},
                      onSelect: (i) => setState(() => _net = i == 0),
                    ),
                    const SizedBox(height: 10),
                    _Pills(setup: setup, net: net),
                    const SizedBox(height: 4),
                    Text(bestBallLine(setup), style: TextStyle(color: rm.muted, fontSize: 12)),
                    Text(bestBallStatus(standings), style: TextStyle(color: rm.muted, fontSize: 12)),
                    const SizedBox(height: 12),
                    if (chips.length > 2)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ScrollChips(
                          alignStart: true,
                          children: [for (final c in chips) BoardFilterChip(label: c.$2, on: c.$1 == active, onTap: () => setState(() => _filter = c.$1))],
                        ),
                      ),
                    if (entries.isEmpty)
                      Text('No sides yet.', style: TextStyle(color: rm.muted))
                    else
                      for (final e in shown)
                        BoardRow(
                          entry: e,
                          net: net,
                          title: sideTitle(e.playerIds, name),
                          tag: groupIds.length > 1 && orders[e.groupId] != null ? 'Group ${orders[e.groupId]}' : null,
                          mine: e.playerIds.contains(widget.uid),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => Theme(
                              data: roundModeTheme(),
                              child: BestBallSideDetailPage(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, uid: widget.uid, sideId: e.sideId, net: net),
                            ),
                          )),
                        ),
                    if (net && bestBallScratch(standings).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('No handicap, played as scratch: ${bestBallScratch(standings).map(raw).join(', ')}.', style: TextStyle(color: rm.muted, fontSize: 12)),
                      ),
                  ],
                  ),
                ),
              );
            },
          );
        },
    );
  }
}

class BoardFilterChip extends StatelessWidget {
  const BoardFilterChip({super.key, required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on ? rm.sides.withValues(alpha: 0.2) : rm.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? rm.sides : rm.line),
          ),
          child: Text(label, style: TextStyle(color: on ? rm.text : rm.muted, fontSize: 13, fontWeight: on ? FontWeight.w800 : FontWeight.w500)),
        ),
      ),
    );
  }
}

// ---- one side, hole by hole ---------------------------------------------------------------------------------------

class BestBallSideDetailPage extends StatefulWidget {
  const BestBallSideDetailPage({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.sideId, required this.net});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final String sideId;
  final bool net;

  @override
  State<BestBallSideDetailPage> createState() => _BestBallSideDetailPageState();
}

class _BestBallSideDetailPageState extends State<BestBallSideDetailPage> {
  late String _sideId = widget.sideId;
  late bool _net = widget.net;
  late final RoundCourse _course = RoundCourse(widget.round);
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings = _roundRef(widget.tournamentId, widget.roundId).collection('standings').doc('bestBall').snapshots();
  late final Stream<Map<String, int>> _groups = groupOrdersOf(widget.tournamentId, widget.roundId);
  final Map<String, Stream<Map<String, Map<int, CardBall>>>> _cardStreams = {};

  Stream<Map<String, Map<int, CardBall>>> _cardsFor(List<String> ids) => _cardStreams.putIfAbsent(
    ids.join(','),
    () => _roundRef(widget.tournamentId, widget.roundId).collection('cards').where(FieldPath.documentId, whereIn: ids).snapshots().map((s) => {for (final d in s.docs) d.id: cardBalls(d.data())}),
  );

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = bestBallSetupOf(widget.round)!;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: rm.bg,
        surfaceTintColor: Colors.transparent,
        title: const Text('BEST BALL', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        centerTitle: true,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _standings,
        builder: (context, snap) {
          final standings = snap.data?.data();
          final entries = bestBallEntries(standings);
          final canNet = bestBallPlaying(standings) != null;
          final net = canNet && _net;
          final ordered = bestBallOrdered(entries, net: net);
          final side = entries.where((e) => e.sideId == _sideId).firstOrNull;
          if (side == null) return Padding(padding: const EdgeInsets.all(20), child: Text('This side is not on the board.', style: TextStyle(color: rm.muted)));
          final groupSides = ordered.where((e) => e.groupId == side.groupId).toList();
          return StreamBuilder<Map<String, int>>(
            stream: _groups,
            builder: (context, groupSnap) => StreamBuilder<Map<String, Map<int, CardBall>>>(
              stream: _cardsFor(side.playerIds),
              builder: (context, cardSnap) => WithNames(
                ids: {for (final e in entries) ...e.playerIds},
                uid: widget.uid,
                builder: (context, name, raw) {
                  final sheet = buildSideSheet(
                    members: side.playerIds,
                    holes: _course.holes,
                    parOf: _course.parOf,
                    strokeIndexOf: _course.strokeIndexOf,
                    yardsOf: _course.yardsOf,
                    playing: bestBallPlaying(standings) ?? const {},
                    cards: cardSnap.data ?? const {},
                    count: setup.count,
                    net: net,
                  );
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    children: [
                      if (groupSides.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ScrollChips(
                            alignStart: true,
                            children: [for (final e in groupSides) BoardFilterChip(label: sideTitle(e.playerIds, (id) => shortName(name(id))), on: e.sideId == _sideId, onTap: () => setState(() => _sideId = e.sideId))],
                          ),
                        ),
                      RmSegments(
                        labels: const ['Net', 'Gross'],
                        selected: net ? 0 : 1,
                        accent: rm.sides,
                        disabled: canNet ? const {} : const {0},
                        onSelect: (i) => setState(() => _net = i == 0),
                      ),
                      const SizedBox(height: 12),
                      _SideHeader(side: side, sheet: sheet, ordered: ordered, net: net, setup: setup, name: name, mine: side.playerIds.contains(widget.uid), holesInRound: _course.holes.length),
                      const SizedBox(height: 14),
                      SideHoleTable(sheet: sheet, side: side, name: name, uid: widget.uid, course: _course),
                      const SizedBox(height: 10),
                      _Footer(sheet: sheet, side: side, net: net, setup: setup, playing: bestBallPlaying(standings) ?? const {}, name: name, course: _course),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SideHeader extends StatelessWidget {
  const _SideHeader({required this.side, required this.sheet, required this.ordered, required this.net, required this.setup, required this.name, required this.mine, required this.holesInRound});

  final BestBallEntry side;
  final SideSheet sheet;
  final List<BestBallEntry> ordered;
  final bool net;
  final BestBallSetup setup;
  final String Function(String id) name;
  final bool mine;
  final int holesInRound;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final v = side.view(net);
    String title(BestBallEntry e) => sideTitle(e.playerIds, (id) => shortName(name(id)));
    final counted = [for (var i = 0; i < side.playerIds.length; i++) '${shortName(name(side.playerIds[i]))} ${sheet.countedBy(i)}'].join(' \u00B7 ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: mine ? rm.score : rm.sides)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${bestBallPos(side, net: net)} \u00B7 ${sideTitle(side.playerIds, name)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: mine ? rm.score : rm.text, fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(v == null ? 'No hole finished by everyone yet' : standingLine(side, ordered, net, title), style: TextStyle(color: rm.muted, fontSize: 13)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(v == null ? '-' : toParText(v.toPar), style: TextStyle(color: toParColorOf(rm, v?.toPar), fontSize: 34, fontWeight: FontWeight.w800, height: 1.1)),
                  Text('thru ${sheet.thru} of $holesInRound', style: TextStyle(color: rm.muted, fontSize: 12)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          _Pills(setup: setup, net: net),
          const SizedBox(height: 6),
          Text('Balls counted: $counted', style: TextStyle(color: rm.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

class SideHoleTable extends StatelessWidget {
  const SideHoleTable({super.key, required this.sheet, required this.side, required this.name, required this.uid, required this.course});

  final SideSheet sheet;
  final BestBallEntry side;
  final String Function(String id) name;
  final String uid;
  final RoundCourse course;

  static const double _holeW = 50, _sumW = 44;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final n = side.playerIds.length;
    Widget head(String t, {TextAlign align = TextAlign.center, Color? color}) => Text(t, textAlign: align, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color ?? rm.muted, fontSize: 11, fontWeight: FontWeight.w700));
    final rows = <Widget>[];
    for (var i = 0; i < sheet.holes.length; i++) {
      final h = sheet.holes[i];
      rows.add(_holeRow(context, h));
      final last = i == sheet.holes.length - 1;
      if (sheet.holes.length > 9 && (i == 8 || last)) {
        final front = i == 8;
        rows.add(_sumRow(context, front ? 'OUT' : 'IN', front: front, toPar: front ? sheet.outToPar() : sheet.inToPar(), total: sheet.holes.take(front ? 9 : sheet.holes.length).where((x) => x.running != null).lastOrNull?.running));
      } else if (sheet.holes.length <= 9 && last) {
        rows.add(_sumRow(context, 'TOT', front: true, toPar: sheet.toPar, total: sheet.holes.where((x) => x.running != null).lastOrNull?.running));
      }
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: rm.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(width: _holeW, child: head('HOLE', align: TextAlign.left)),
              for (final id in side.playerIds) Expanded(child: head(shortName(name(id)), color: id == uid ? rm.score : null)),
              SizedBox(width: _sumW, child: head('SIDE')),
              SizedBox(width: _sumW, child: head('TOTAL')),
            ],
          ),
          const SizedBox(height: 4),
          ...rows,
          if (n == 0) const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _holeRow(BuildContext context, SideHole h) {
    final rm = context.rm;
    final sideText = h.complete ? toParText(h.toPar) : (h.anyScore ? '...' : '\u00B7');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: rm.line.withValues(alpha: 0.6)))),
      child: Row(
        children: [
          SizedBox(
            width: _holeW,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${h.hole}', style: TextStyle(color: rm.text, fontSize: 14, fontWeight: FontWeight.w700)),
                Text('${h.par}${h.yards != null ? ' \u00B7 ${h.yards}' : ''}', maxLines: 1, style: TextStyle(color: rm.muted, fontSize: 9)),
              ],
            ),
          ),
          for (final b in h.balls) Expanded(child: Center(child: _ball(context, b))),
          SizedBox(width: _sumW, child: Center(child: Text(sideText, style: TextStyle(color: h.complete ? toParColorOf(rm, h.toPar) : rm.muted, fontSize: 13, fontWeight: FontWeight.w800)))),
          SizedBox(width: _sumW, child: Center(child: Text(h.running == null ? '' : toParText(h.running), style: TextStyle(color: rm.muted, fontSize: 12)))),
        ],
      ),
    );
  }

  Widget _ball(BuildContext context, SideBall? b) {
    final rm = context.rm;
    if (b == null) return Text('\u00B7', style: TextStyle(color: rm.muted.withValues(alpha: 0.5), fontSize: 14));
    final value = '${b.value(sheet.net)}${b.pickup ? '*' : ''}';
    if (b.counted) {
      return Container(
        constraints: const BoxConstraints(minWidth: 26),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(color: rm.sides, borderRadius: BorderRadius.circular(8)),
        child: Text(value, textAlign: TextAlign.center, style: TextStyle(color: rm.onAccent, fontSize: 14, fontWeight: FontWeight.w800)),
      );
    }
    if (b.pickup) {
      return Container(
        constraints: const BoxConstraints(minWidth: 26),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: rm.muted)),
        child: Text(value, textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 13)),
      );
    }
    return Text(value, style: TextStyle(color: rm.muted, fontSize: 14));
  }

  Widget _sumRow(BuildContext context, String label, {required bool front, required int toPar, required int? total}) {
    final rm = context.rm;
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 2),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          SizedBox(width: _holeW, child: Padding(padding: const EdgeInsets.only(left: 6), child: Text(label, style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800)))),
          for (var i = 0; i < side.playerIds.length; i++) Expanded(child: Center(child: Text('${sheet.memberSum(i, front: front)}', style: TextStyle(color: rm.muted, fontSize: 12)))),
          SizedBox(width: _sumW, child: Center(child: Text(toParText(toPar), style: TextStyle(color: toParColorOf(rm, toPar), fontSize: 13, fontWeight: FontWeight.w800)))),
          SizedBox(width: _sumW, child: Center(child: Text(total == null ? '' : toParText(total), style: TextStyle(color: rm.text, fontSize: 12, fontWeight: FontWeight.w700)))),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.sheet, required this.side, required this.net, required this.setup, required this.playing, required this.name, required this.course});

  final SideSheet sheet;
  final BestBallEntry side;
  final bool net;
  final BestBallSetup setup;
  final Map<String, int> playing;
  final String Function(String id) name;
  final RoundCourse course;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final lines = <String>[
      if (net) 'Net ${setup.allowancePercent}% \u00B7 strokes ${side.playerIds.map((id) => '${shortName(name(id))} ${playing[id] ?? 0}').join(' \u00B7 ')}',
      if (course.hasYards && course.tee != null) '${course.tee} tees',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(l, style: TextStyle(color: rm.muted, fontSize: 11)))]),
    );
  }
}
