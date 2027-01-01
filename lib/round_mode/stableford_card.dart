import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../scoring_helpers.dart' show ScoreRow, holesOfRound, latestScores;
import '../stableford_card_model.dart';
import '../stableford_model.dart';
import 'blocks.dart';
import 'rm_model.dart' show shortName, splitNines;
import 'rm_theme.dart';

// Stableford on the Games tab: a folded card (your points, a bar per player) that opens to every player's points on every
// hole, the OUT / IN / handicap / total lines, a guide to the round's points table, and one player's holes in full.

Color toneColor(RmColors rm, PointsTone tone) => switch (tone) {
  PointsTone.great => rm.skins,
  PointsTone.par => rm.score,
  PointsTone.normal => rm.text,
  PointsTone.dim => rm.muted.withValues(alpha: 0.7),
};

class StablefordGame extends StatelessWidget {
  const StablefordGame({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final setup = stablefordSetupOf(round);
    if (setup == null) return const SizedBox.shrink();
    final title = 'STABLEFORD';
    final stream = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('standings').doc('stableford').snapshots();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        final summary = StablefordSummary.from(snap.data?.data(), uid, setup);
        void open() => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Theme(data: roundModeTheme(), child: StablefordDetailPage(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid)),
            ));
        return RmGameCard(
          color: rm.stableford,
          title: title,
          status: summary.isEmpty ? null : (summary.ended ? 'FINAL' : 'THRU ${summary.thru}'),
          onTap: summary.isEmpty ? null : open,
          child: summary.isEmpty
              ? Text(snap.connectionState == ConnectionState.waiting ? '' : 'No points yet.', style: TextStyle(color: rm.muted, fontSize: 12))
              : _Body(summary: summary, uid: uid),
        );
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.summary, required this.uid});

  final StablefordSummary summary;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final me = summary.me;
    final mineShown = me != null && summary.bars.any((b) => b.isMe);
    final focus = mineShown ? me : summary.leader!;
    final value = focus.total ?? focus.points;
    return WithNames(
      ids: {for (final b in summary.bars) b.playerId, ?summary.leader?.playerId},
      uid: uid,
      builder: (context, name, raw) {
        final caption = mineShown
            ? '${ordinalPos(focus.rank, focus.tied)}${summary.behind > 0 ? ' \u00B7 ${summary.behind} behind ${raw(summary.leader!.playerId)}' : (focus.rank == 1 ? ' \u00B7 in front' : '')}'
            : 'Leader: ${raw(focus.playerId)}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$value pts', style: TextStyle(color: mineShown ? rm.score : rm.text, fontSize: 30, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                Expanded(child: Text(caption, textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.muted, fontSize: 13))),
              ],
            ),
            const SizedBox(height: 8),
            for (final b in summary.bars) BarRow(label: shortName(name(b.playerId)), value: '${b.value}', fraction: b.fraction, color: b.isMe ? rm.score : rm.stableford),
            const SizedBox(height: 6),
            Text('${summary.more > 0 ? '+${summary.more} more \u00B7 ' : ''}Tap for every hole\u2019s points', style: TextStyle(color: rm.muted, fontSize: 12)),
          ],
        );
      },
    );
  }
}

// ---- the detail screen ---------------------------------------------------------------------------------------------

class StablefordDetailPage extends StatelessWidget {
  const StablefordDetailPage({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid});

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
        title: const Text('STABLEFORD', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(child: StablefordBoard(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid)),
    );
  }
}

/// The whole Stableford board (Front, Back, Total, the points guide and a player's holes), as the detail page and the
/// Leaderboard tab both show it. It does not scroll by itself.
class StablefordBoard extends StatefulWidget {
  const StablefordBoard({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 28), this.compact = false});

  final EdgeInsets padding;
  // Just the ranking: no points guide and no hole tiles (the Leaderboard tab; the Games tab page has the rest).
  final bool compact;
  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;

  @override
  State<StablefordBoard> createState() => _StablefordBoardState();
}

enum _View { front, back, total }

class _StablefordBoardState extends State<StablefordBoard> {
  _View _view = _View.total;
  String? _picked;
  // Net (the server's total, handicap in) or gross (the points from the holes). The round's setting decides which opens: a
  // round that adds the handicap is ranked on the net total, so it opens on net.
  late bool _net = stablefordSetupOf(widget.round)?.addHandicap ?? true;

  late final DocumentReference<Map<String, dynamic>> _ref = FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId);

  List<ScoreRow> _rows(QuerySnapshot<Map<String, dynamic>>? snap) => [
    for (final d in snap?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
      if (d.data()['playerId'] is String && d.data()['hole'] is num && d.data()['strokes'] is num)
        ScoreRow(
          playerId: d.data()['playerId'] as String,
          hole: (d.data()['hole'] as num).toInt(),
          strokes: (d.data()['strokes'] as num).toInt(),
          kind: (d.data()['kind'] as String?) ?? 'played',
          clientTime: ((d.data()['clientTime'] as num?) ?? 0).toInt(),
        ),
  ];

  @override
  Widget build(BuildContext context) {
    final setup = stablefordSetupOf(widget.round);
    if (setup == null) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _ref.collection('standings').doc('stableford').snapshots(),
      builder: (context, standSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _ref.collection('scores').snapshots(),
        builder: (context, scoreSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _ref.collection('standings').doc('strokePlay').snapshots(),
          builder: (context, strokeSnap) => _content(context, setup, standSnap.data?.data(), scoreSnap, strokeSnap.data?.data()),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, StablefordSetup setup, Map<String, dynamic>? standings, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> scoreSnap, Map<String, dynamic>? strokePlay) {
    final rm = context.rm;
    final entries = stablefordEntries(standings);
    if (entries.isEmpty) {
      return Padding(padding: const EdgeInsets.all(20), child: Text('No points yet.', style: TextStyle(color: rm.muted)));
    }
    final round = widget.round;
    final courseHoles = [for (final h in ((round['course'] as Map?)?['holes'] as List?) ?? const []) h as Map];
    final holes = holesOfRound((round['firstHole'] as num?)?.toInt() ?? 1, (round['holesPlanned'] as num?)?.toInt() ?? 18, [for (final h in (round['skippedHoles'] as List?) ?? const []) (h as num).toInt()]);
    final yards = roundYards(round);
    // A spectator may not be allowed to read the scores: the totals still show, the hole grid says why it cannot.
    final canSeeHoles = !scoreSnap.hasError && scoreSnap.data != null && courseHoles.isNotEmpty;
    final hcp = <String, int>{};
    for (final r in (strokePlay?['rows'] as List?) ?? const []) {
      if (r is Map && r['playerId'] is String && r['playingHandicap'] is num) hcp[r['playerId'] as String] = (r['playingHandicap'] as num).toInt();
    }
    int parOf(int hole) => hole >= 1 && hole <= courseHoles.length ? (courseHoles[hole - 1]['par'] as num).toInt() : 4;
    final sheets = canSeeHoles
        ? buildStablefordSheets(
            setup: setup,
            holes: holes,
            parOf: parOf,
            strokeIndexOf: (h) => h >= 1 && h <= courseHoles.length ? (courseHoles[h - 1]['strokeIndex'] as num?)?.toInt() : null,
            yardsOf: (h) => h >= 1 && h <= yards.length ? yards[h - 1] : null,
            playingHandicaps: hcp,
            latest: latestScores(_rows(scoreSnap.data)),
            entries: entries,
          )
        : <StablefordSheet>[];
    final nines = splitNines(holes);
    final views = nines.length == 2 ? _View.values : [_View.front, _View.total];
    final view = views.contains(_view) ? _view : _View.total;
    final picked = _picked ?? (entries.any((e) => e.playerId == widget.uid) ? widget.uid : entries.first.playerId);
    return WithNames(
      ids: [for (final e in entries) e.playerId],
      uid: widget.uid,
      builder: (context, name, raw) => Padding(
        padding: widget.padding,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RmSegments(
            labels: [for (final v in views) switch (v) { _View.front => nines.length == 2 ? 'Front' : 'Holes', _View.back => 'Back', _View.total => 'Total' }],
            selected: views.indexOf(view),
            onSelect: (i) => setState(() => _view = views[i]),
          ),
          const SizedBox(height: 12),
          if (view == _View.total)
            _TotalTable(entries: entries, sheets: sheets, setup: setup, net: _net, name: name, uid: widget.uid, picked: picked, onPick: (id) => setState(() => _picked = id)),
          if (view == _View.total && stablefordHasNet(setup))
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Gross', style: TextStyle(color: _net ? rm.muted : rm.text, fontSize: 12, fontWeight: FontWeight.w700)),
                    Transform.scale(
                      scale: 0.75,
                      child: Switch(
                        key: const ValueKey('net-switch'),
                        value: _net,
                        onChanged: (v) => setState(() => _net = v),
                        activeThumbColor: rm.onAccent,
                        activeTrackColor: rm.score,
                        inactiveThumbColor: rm.text,
                        inactiveTrackColor: rm.raised,
                        trackOutlineColor: WidgetStatePropertyAll(rm.line),
                      ),
                    ),
                    Text('Net', style: TextStyle(color: _net ? rm.text : rm.muted, fontSize: 12, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          if (view == _View.total)
            const SizedBox.shrink()
          else if (!canSeeHoles)
            _Panel(child: Text('No hole by hole points here.', style: TextStyle(color: rm.muted)))
          else
            _PointsGrid(
              sheets: sheets,
              holes: view == _View.front ? nines.first : nines.last,
              sumLabel: view == _View.front ? (nines.length == 2 ? 'OUT' : 'TOT') : 'IN',
              setup: setup,
              name: name,
              uid: widget.uid,
              picked: picked,
              tee: roundTeeName(round),
              onPick: (id) => setState(() => _picked = id),
            ),
          if (!widget.compact) ...[
          const SizedBox(height: 18),
          _SectionLabel('POINTS GUIDE \u00B7 THIS ROUND\u2019S TABLE'),
          _Guide(setup: setup),
          ],
          if (canSeeHoles && !widget.compact) ...[
            const SizedBox(height: 18),
            _SectionLabel('TAP A PLAYER \u00B7 ${name(picked).toUpperCase()}'),
            _PlayerHoles(sheet: sheets.firstWhere((s) => s.playerId == picked, orElse: () => sheets.first), setup: setup, net: _net, name: name, mine: picked == widget.uid),
          ],
        ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
    child: Text(text, style: TextStyle(color: context.rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.border});
  final Widget child;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: border ?? rm.line)),
      child: child,
    );
  }
}

// The Total tab: where everyone stands, with the handicap line when the round adds it.
class _TotalTable extends StatelessWidget {
  const _TotalTable({required this.entries, required this.sheets, required this.setup, required this.net, required this.name, required this.uid, required this.picked, required this.onPick});

  final List<StablefordEntry> entries;
  final List<StablefordSheet> sheets;
  final StablefordSetup setup;
  final bool net;
  final String Function(String id) name;
  final String uid;
  final String picked;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final sheetOf = {for (final s in sheets) s.playerId: s};
    // Net (or a round with only one number): the server's total and places. Gross: the points, placed by points.
    final showNet = !stablefordHasNet(setup) || net;
    final shown = stablefordOrdered(entries, gross: !showNet);
    final grossPos = showNet ? null : stablefordGrossPositions(entries);
    return _Panel(
      child: LayoutBuilder(
        builder: (context, box) {
          // OUT and IN add up to the gross points, so they only show there.
          final wide = box.maxWidth >= 330 && sheets.isNotEmpty && !(stablefordHasNet(setup) && showNet);
          Widget cell(String t, {double w = 42, Color? color, FontWeight? weight, double size = 14, TextAlign align = TextAlign.center}) =>
              SizedBox(width: w, child: Text(t, textAlign: align, maxLines: 1, style: TextStyle(color: color ?? rm.text, fontSize: size, fontWeight: weight)));
          Widget head() => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                cell('', w: 30),
                Expanded(child: Text('PLAYER', style: TextStyle(color: rm.muted, fontSize: 11))),
                if (wide) ...[cell('OUT', color: rm.muted, size: 11), cell('IN', color: rm.muted, size: 11)],
                cell(stablefordHasNet(setup) ? (showNet ? 'NET' : 'GROSS') : 'TOTAL', color: rm.muted, size: 11, w: 56, align: TextAlign.right),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head(),
              for (final e in shown)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(e.playerId),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: e.playerId == uid ? rm.score.withValues(alpha: 0.12) : null,
                      border: Border(top: BorderSide(color: rm.line)),
                    ),
                    child: Row(
                      children: [
                        cell(grossPos?[e.playerId] ?? stablefordPos(e), w: 30, color: rm.muted, size: 13),
                        Expanded(child: Text(name(e.playerId), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: e.playerId == uid ? rm.score : rm.text, fontWeight: e.playerId == uid ? FontWeight.w800 : FontWeight.w500))),
                        if (wide) ...[
                          cell(sheetOf[e.playerId] == null ? '' : '${sheetOf[e.playerId]!.out}', color: rm.muted),
                          cell(sheetOf[e.playerId] == null || sheetOf[e.playerId]!.holes.length <= 9 ? '' : '${sheetOf[e.playerId]!.inn}', color: rm.muted),
                        ],
                        if (showNet && e.needsHandicap)
                          cell('no hcp', color: rm.muted, w: 56, size: 11, align: TextAlign.right)
                        else
                          cell(stablefordValue(e, net: showNet), w: 56, align: TextAlign.right, weight: FontWeight.w800, size: 17, color: e.playerId == uid ? rm.score : rm.text),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// One nine (or the whole short round): a row per player of the points on each hole.
class _PointsGrid extends StatelessWidget {
  const _PointsGrid({required this.sheets, required this.holes, required this.sumLabel, required this.setup, required this.name, required this.uid, required this.picked, required this.tee, required this.onPick});

  final List<StablefordSheet> sheets;
  final List<int> holes;
  final String sumLabel;
  final StablefordSetup setup;
  final String Function(String id) name;
  final String uid;
  final String picked;
  final String? tee;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final first = sheets.isEmpty ? null : sheets.first;
    StablefordHole? holeOf(StablefordSheet s, int h) => s.holes.where((x) => x.hole == h).firstOrNull;
    final hasYards = first != null && holes.any((h) => holeOf(first, h)?.yards != null);
    return _Panel(
      child: LayoutBuilder(
        builder: (context, box) {
          const nameW = 54.0, sumW = 40.0;
          final cellW = ((box.maxWidth - nameW - sumW) / holes.length).clamp(26.0, 64.0);
          final tableW = nameW + sumW + cellW * holes.length;
          Widget cell(Widget child, {double? w}) => SizedBox(width: w ?? cellW, child: Center(child: child));
          Text t(String s, {Color? color, double size = 12, FontWeight? weight}) => Text(s, maxLines: 1, style: TextStyle(color: color ?? rm.muted, fontSize: size, fontWeight: weight));
          final table = SizedBox(
            width: tableW > box.maxWidth ? tableW : box.maxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [SizedBox(width: nameW, child: t('HOLE', size: 11)), for (final h in holes) cell(t('$h')), cell(t(sumLabel, size: 11), w: sumW)]),
                const SizedBox(height: 2),
                Row(children: [SizedBox(width: nameW, child: t('PAR', size: 11)), for (final h in holes) cell(t('${first == null ? '' : holeOf(first, h)?.par ?? ''}', size: 11)), cell(t(''), w: sumW)]),
                if (hasYards) Row(children: [SizedBox(width: nameW, child: t('YDS', size: 11)), for (final h in holes) cell(t('${holeOf(first, h)?.yards ?? ''}', size: 10)), cell(t(''), w: sumW)]),
                const SizedBox(height: 6),
                for (final s in sheets)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onPick(s.playerId),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: s.playerId == uid ? rm.score.withValues(alpha: 0.12) : null,
                        border: Border(top: BorderSide(color: s.playerId == picked ? rm.skins : rm.line)),
                      ),
                      child: Row(
                        children: [
                          SizedBox(width: nameW, child: Text(shortName(name(s.playerId)), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: s.playerId == uid ? rm.score : rm.text, fontWeight: s.playerId == uid ? FontWeight.w800 : FontWeight.w500, fontSize: 13))),
                          for (final h in holes) cell(_pointsCell(context, holeOf(s, h))),
                          cell(t('${holes.fold<int>(0, (a, h) => a + (holeOf(s, h)?.points ?? 0))}', color: rm.text, size: 14, weight: FontWeight.w800), w: sumW),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tableW > box.maxWidth ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: table) : table,
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text('gold = birdie or better', style: TextStyle(color: rm.skins, fontSize: 11)),
                  Text('green = par', style: TextStyle(color: rm.score, fontSize: 11)),
                  Text('dim = no points', style: TextStyle(color: rm.muted, fontSize: 11)),
                  Text('dashed = pickup', style: TextStyle(color: rm.muted, fontSize: 11)),
                  if (hasYards && tee != null) Text('yards: $tee tees', style: TextStyle(color: rm.muted, fontSize: 11)),
                  if (tableW > box.maxWidth) Text('swipe \u2192', style: TextStyle(color: rm.muted, fontSize: 11, fontStyle: FontStyle.italic)),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _pointsCell(BuildContext context, StablefordHole? h) {
    final rm = context.rm;
    if (h == null || !h.scored) return Text('\u00B7', style: TextStyle(color: rm.muted.withValues(alpha: 0.5), fontSize: 13));
    final color = toneColor(rm, pointsTone(setup, h.points!));
    final strong = pointsTone(setup, h.points!) == PointsTone.great;
    final text = Text('${h.points}', style: TextStyle(color: color, fontSize: 14, fontWeight: strong ? FontWeight.w800 : FontWeight.w600));
    if (!h.pickup) return text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: rm.muted, width: 1)),
      child: text,
    );
  }
}

class _Guide extends StatelessWidget {
  const _Guide({required this.setup});
  final StablefordSetup setup;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in stablefordGuide(setup))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(child: Text(g.label, style: TextStyle(color: toneColor(rm, g.tone), fontSize: 13))),
                  const SizedBox(width: 12),
                  Text('${g.points}', style: TextStyle(color: toneColor(rm, g.tone), fontSize: 14, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          if (stablefordGuideNotes(setup).isNotEmpty) Divider(height: 18, color: rm.line),
          for (final n in stablefordGuideNotes(setup)) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(n, style: TextStyle(color: rm.muted, fontSize: 12))),
        ],
      ),
    );
  }
}

// One player's holes as tiles: the score, the points and the word for it.
class _PlayerHoles extends StatelessWidget {
  const _PlayerHoles({required this.sheet, required this.setup, required this.net, required this.name, required this.mine});

  final StablefordSheet sheet;
  final StablefordSetup setup;
  final bool net;
  final String Function(String id) name;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final e = sheet.entry;
    final headline = '${name(e.playerId)} \u00B7 ${stablefordValue(e, net: !stablefordHasNet(setup) || net)} pts';
    return _Panel(
      border: mine ? rm.score : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(headline, style: TextStyle(color: mine ? rm.score : rm.text, fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              const gap = 6.0;
              final w = (box.maxWidth - gap * 2) / 3;
              return Wrap(spacing: gap, runSpacing: gap, children: [for (final h in sheet.holes) SizedBox(width: w, child: _HoleCell(hole: h, setup: setup))]);
            },
          ),
        ],
      ),
    );
  }
}

class _HoleCell extends StatelessWidget {
  const _HoleCell({required this.hole, required this.setup});
  final StablefordHole hole;
  final StablefordSetup setup;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final h = hole;
    final head = Text('HOLE ${h.hole} \u00B7 PAR ${h.par}', maxLines: 1, style: TextStyle(color: rm.muted, fontSize: 10));
    if (!h.scored) {
      return Container(
        height: 62,
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: rm.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [head, const Spacer(), Text('to play', style: TextStyle(color: rm.muted, fontSize: 12))]),
      );
    }
    final tone = pointsTone(setup, h.points!);
    final color = toneColor(rm, tone);
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: h.pickup ? null : rm.raised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tone == PointsTone.great ? rm.skins : (h.pickup ? rm.muted : Colors.transparent), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          head,
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(h.pickup ? '${h.gross}*' : '${h.gross}', style: TextStyle(color: h.pickup ? rm.muted : rm.text, fontSize: 14)),
              const Spacer(),
              Text('${h.points} pts', style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w800)),
            ],
          ),
          Text(setup.net && h.strokes > 0 && !h.pickup ? '${h.word} \u00B7 +${h.strokes}' : h.word, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: tone == PointsTone.great ? rm.skins : rm.muted, fontSize: 10, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
