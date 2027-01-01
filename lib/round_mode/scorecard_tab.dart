import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../dialog_utils.dart';
import '../round_end_panel.dart' show FinishCardButton;
import '../rounds_section.dart' show playerNameOf;
import '../scoring_helpers.dart';
import 'group_scorecard_tab.dart' show HoleJump;
import 'group_skins_card.dart' show GroupSkinsBanner;
import 'hole_strip.dart';
import '../side_score_model.dart' show CreditsDraft, creditsFromMap, driveLines, playersWithoutSide, sideFormatOn, sideHandicapOf, sideSetupOf, sideTitle;
import 'blocks.dart' show WithNames;
import 'rm_model.dart';
import 'rm_theme.dart';
import 'side_entry.dart';

// The Scorecard tab: the scorecard in your cart. One hole at a time, a card per player in your group, big minus and plus,
// and one Save hole. A save is the same small write to the round's score inbox the older Score tab makes (the server
// checks it and writes the official score), so nothing here decides a score.

class HoleTab extends StatefulWidget {
  const HoleTab({super.key, required this.tournamentId, required this.roundId, required this.round, required this.groups, required this.uid, required this.isAdmin, required this.jump});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> groups;
  final String uid;
  final bool isAdmin;
  // The SCORECARD tab asks for a hole through this.
  final HoleJump jump;

  @override
  State<HoleTab> createState() => _HoleTabState();
}

class _HoleTabState extends State<HoleTab> with AutomaticKeepAliveClientMixin {
  // Swiping to the Leaderboard and back must not lose numbers tapped but not yet saved.
  @override
  bool get wantKeepAlive => true;

  late final DocumentReference<Map<String, dynamic>> _round =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId);
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _scores = _round.collection('scores').snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _mine =
      _round.collection('submissions').where('enteredBy', isEqualTo: widget.uid).snapshots(includeMetadataChanges: true);

  // Each player's playing handicap, from the leaderboard standings the server keeps. Used only to suggest a score.
  Map<String, int> _hcp = {};
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _hcpSub;

  void _onJump() {
    setState(_takeJump);
  }

  // Swiping (or tapping) over to this tab lands on the first hole the group has not saved, unless the SCORECARD tab just
  // asked for a particular hole.
  TabController? _tabs;
  int _lastTab = 0;
  DateTime? _jumpedAt;
  // Bumped whenever the tab is arrived at or asked for a hole, so the nine row shows the right nine.
  int _stripSync = 0;

  void _onTab() {
    final tabs = _tabs;
    if (tabs == null || tabs.index == _lastTab) return;
    _lastTab = tabs.index;
    if (tabs.index != 0) return;
    final jumped = _jumpedAt;
    if (jumped != null && DateTime.now().difference(jumped) < const Duration(seconds: 2)) return;
    setState(() {
      _hole = null;
      _stripSync++;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tabs = DefaultTabController.maybeOf(context);
    if (!identical(tabs, _tabs)) {
      _tabs?.removeListener(_onTab);
      _tabs = tabs;
      _lastTab = tabs?.index ?? 0;
      tabs?.addListener(_onTab);
    }
  }

  // Applies a hole the SCORECARD tab asked for. Also run when this tab is built, so a request made while the tab was
  // being rebuilt is not lost.
  void _takeJump() {
    if (!widget.jump.pending) return;
    widget.jump.pending = false;
    _jumpedAt = DateTime.now();
    _stripSync++;
    _groupId = widget.jump.groupId;
    _hole = widget.jump.hole;
  }

  // A scramble / alternate shot round: each side's saved shots (sideCards) and the side board (handicaps, drive counts).
  Map<String, Map<String, dynamic>> _sideCards = {};
  Map<String, dynamic>? _board;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sideCardsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _boardSub;

  @override
  void initState() {
    super.initState();
    _takeJump();
    widget.jump.addListener(_onJump);
    if (sideFormatOn(widget.round)) {
      _sideCardsSub = _round.collection('sideCards').snapshots().listen((snap) {
        if (mounted) setState(() => _sideCards = {for (final d in snap.docs) d.id: d.data()});
      }, onError: (_) {});
      _boardSub = _round.collection('standings').doc('sideScore').snapshots().listen((snap) {
        if (mounted) setState(() => _board = snap.data());
      }, onError: (_) {});
    }
    _hcpSub = _round.collection('standings').doc('strokePlay').snapshots().listen((snap) {
      final rows = snap.data()?['rows'];
      final map = <String, int>{};
      if (rows is List) {
        for (final r in rows) {
          if (r is Map && r['playerId'] is String && r['playingHandicap'] is num) map[r['playerId'] as String] = (r['playingHandicap'] as num).toInt();
        }
      }
      if (mounted) setState(() => _hcp = map);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    widget.jump.removeListener(_onJump);
    _tabs?.removeListener(_onTab);
    _hcpSub?.cancel();
    _sideCardsSub?.cancel();
    _boardSub?.cancel();
    _savedTimer?.cancel();
    super.dispose();
  }

  // The score a player is expected to make on a hole: par, plus their handicap strokes there. Only while the round is live.
  int? _expectedFor(String playerId, int hole) {
    if (widget.round['status'] != 'live') return null;
    final hcp = _hcp[playerId];
    final holes = _holes;
    final at = holes.indexOf(hole);
    var strokes = 0;
    if (hcp != null && at >= 0) strokes = allocateStrokes(hcp, [for (final h in holes) _strokeIndexOf(h) ?? h])[at];
    return expectedScore(par: _parOf(hole), strokes: strokes, max: _maxOf(hole));
  }

  // Shown for a couple of seconds after Save moves on to the next hole, so the job being done is seen.
  int? _justSaved;
  Timer? _savedTimer;

  String? _groupId;
  int? _hole;
  final Map<String, int> _draft = {}; // '$playerId|$hole' -> the number stepped to, before Save
  // '$playerId|$hole' -> when this phone sent a Pickup. Save hole leaves a player alone for a few seconds after it, even if the
  // pickup has not come back from the server yet, so a quick Save can never write the expected score over it.
  final Map<String, int> _pickupSent = {};

  int get _firstHole => (widget.round['firstHole'] as num?)?.toInt() ?? 1;
  int get _holesPlanned => (widget.round['holesPlanned'] as num?)?.toInt() ?? 18;
  List<int> get _skipped => [for (final h in (widget.round['skippedHoles'] as List?) ?? const []) (h as num).toInt()];
  List<int> get _holes => holesOfRound(_firstHole, _holesPlanned, _skipped);
  List<Map> get _courseHoles => [for (final h in ((widget.round['course'] as Map?)?['holes'] as List?) ?? const []) h as Map];
  List<int>? get _pars => _courseHoles.isEmpty ? null : [for (final h in _courseHoles) (h['par'] as num).toInt()];

  int _parOf(int hole) {
    final pars = _pars;
    return pars != null && hole >= 1 && hole <= pars.length ? pars[hole - 1] : 4;
  }

  int? _strokeIndexOf(int hole) => hole >= 1 && hole <= _courseHoles.length ? (_courseHoles[hole - 1]['strokeIndex'] as num?)?.toInt() : null;

  int? _yardsFor(int hole) {
    final tees = (widget.round['course'] as Map?)?['tees'];
    if (tees is! List || tees.isEmpty) return null;
    final teeId = widget.round['defaultTeeId'] as String?;
    final tee = tees.cast<Map>().where((t) => t['id'] == teeId).firstOrNull ?? tees.first as Map;
    return ((tee['yards'] as List?)?.elementAtOrNull(hole - 1) as num?)?.toInt();
  }

  String get _maxMode => ((widget.round['scoring'] as Map?)?['maxScore'] as Map?)?['mode'] as String? ?? 'doublePar';
  int? get _maxValue => (((widget.round['scoring'] as Map?)?['maxScore'] as Map?)?['value'] as num?)?.toInt();
  int _maxOf(int hole) => maxScoreFor(_maxMode, _maxValue, _parOf(hole));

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

  // One small write to the inbox, not awaited: with no signal it waits on the phone and goes when the connection returns.
  // A side's score (scramble, alternate shot) goes the same way, keyed by the side's id, with the shots used when it has them.
  void _save(String playerId, String groupId, int hole, int strokes, String kind, {bool side = false, Map<String, Object?>? credits}) {
    final time = DateTime.now().millisecondsSinceEpoch;
    _round
        .collection('submissions')
        .doc(submissionDocId(playerId, hole, time))
        .set({
          'playerId': playerId,
          'hole': hole,
          'strokes': strokes,
          'kind': kind,
          'groupId': groupId,
          'enteredBy': widget.uid,
          'clientTime': time,
          if (side) 'side': true,
          if (side && credits != null) 'credits': credits,
        })
        .catchError((Object e) {
          if (mounted) showErrorMessage(context, 'Could not save that score: $e');
        });
    _draft.remove('$playerId|$hole');
    if (kind == 'pickup') {
      _pickupSent['$playerId|$hole'] = time;
    } else {
      _pickupSent.remove('$playerId|$hole');
    }
  }

  // The official scores with this phone's not-yet-processed submissions laid over them (the newest phone time wins, as on the server).
  Map<String, Map<int, ScoreRow>> _withPending(Map<String, Map<int, ScoreRow>> official, List<QueryDocumentSnapshot<Map<String, dynamic>>> subs) {
    final rows = <ScoreRow>[for (final holes in official.values) ...holes.values];
    for (final sub in subs) {
      final d = sub.data();
      if (d['outcome'] != null) continue; // already processed: the official score (or the rejection) says what happened
      final playerId = d['playerId'];
      final hole = d['hole'];
      final strokes = d['strokes'];
      if (playerId is! String || hole is! num || strokes is! num) continue;
      rows.add(ScoreRow(playerId: playerId, hole: hole.toInt(), strokes: strokes.toInt(), kind: (d['kind'] as String?) ?? 'played', clientTime: ((d['clientTime'] as num?) ?? 0).toInt()));
    }
    return latestScores(rows);
  }

  // What happened to the last thing sent for this player and hole, or null when there is nothing to say.
  ({String text, bool bad})? _stateOf(List<QueryDocumentSnapshot<Map<String, dynamic>>> subs, String playerId, int hole, ScoreRow? saved) {
    QueryDocumentSnapshot<Map<String, dynamic>>? last;
    for (final s in subs) {
      final d = s.data();
      if (d['playerId'] != playerId || (d['hole'] as num?)?.toInt() != hole) continue;
      if (last == null || ((d['clientTime'] as num?) ?? 0) > ((last.data()['clientTime'] as num?) ?? 0)) last = s;
    }
    if (last == null) return null;
    final d = last.data();
    if (last.metadata.hasPendingWrites) return (text: 'Not sent yet. Waiting for signal.', bad: false);
    if (d['outcome'] == null) return (text: 'Sending...', bad: false);
    if (d['outcome'] == 'rejected') {
      final newerSaved = saved != null && saved.clientTime > ((d['clientTime'] as num?) ?? 0).toInt();
      if (newerSaved) return null;
      return (text: 'Not saved: ${d['reason'] ?? d['reasonCode']}', bad: true);
    }
    if (d['outcome'] == 'accepted_late') return (text: '${d['reason']}', bad: false);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _takeJump();
    final rm = context.rm;
    final groups = widget.groups;
    final mine = groups.where((g) => (g.data()['playerIds'] as List).contains(widget.uid)).firstOrNull;
    final group = groups.where((g) => g.id == _groupId).firstOrNull ?? mine ?? (widget.isAdmin ? groups.firstOrNull : null);
    if (group == null) {
      return const _Notice(title: 'Not in a group', text: 'You are not in a group this round.');
    }
    final groupIds = List<String>.from(group.data()['playerIds'] as List);
    // A one-ball round is scored by side: each side of the group has one card, keyed by the side's id.
    final sideOn = sideFormatOn(widget.round);
    final sides = sideOn
        ? [for (final s in (group.data()['teamSides'] as List?) ?? const []) if (s is Map && s['id'] is String) Map<String, dynamic>.from(s)]
        : const <Map<String, dynamic>>[];
    final entryIds = sideOn ? [for (final s in sides) s['id'] as String] : groupIds;
    final holes = _holes;
    final locked = widget.round['status'] == 'finalized' && !widget.isAdmin;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _scores,
      builder: (context, scoreSnap) {
        if (scoreSnap.hasError) return _Notice(title: 'Could not load scores', text: '${scoreSnap.error}');
        final official = latestScores(_rows(scoreSnap.data));
        if (_hole == null && scoreSnap.hasData) {
          _hole = entryIds.isEmpty ? holes.first : holes.firstWhere((h) => entryIds.any((p) => official[p]?[h] == null), orElse: () => holes.last);
        }
        final hole = _hole ?? holes.first;
        final par = _parOf(hole);
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _mine,
          builder: (context, mineSnap) {
            final subs = mineSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            // What the server has written, plus anything sent from this phone that it has not processed yet. Without the
            // second part a Pickup tapped just before Save hole looks unscored, and Save writes the expected score over it.
            final latest = _withPending(official, subs);
            // Players with no saved score and nothing tapped are saved at their expected score when you press Save.
            final suggested = [for (final p in sideOn ? const <String>[] : groupIds) if (_draft['$p|$hole'] == null && latest[p]?[hole] == null && _expectedFor(p, hole) != null) p];
            final changed = [
              for (final p in sideOn ? const <String>[] : groupIds)
                if (suggested.contains(p) ||
                    (_draft['$p|$hole'] != null && !(latest[p]?[hole] != null && !latest[p]![hole]!.isPickup && latest[p]![hole]!.strokes == _draft['$p|$hole'])))
                  p,
            ];
            final missing = [for (final p in sideOn ? const <String>[] : groupIds) if (_draft['$p|$hole'] == null && latest[p]?[hole] == null && !suggested.contains(p)) p];
            return Column(
              children: [
                // The hole and its nine stay put at the top; the players share whatever height is left, so a normal group
                // fits without scrolling and a big one scrolls inside its own area.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Column(
                    children: [
                      if (widget.isAdmin && groups.length > 1) _groupPicker(groups, group.id, mine?.id),
                      HoleStrip(
                        holes: holes,
                        current: hole,
                        parOf: _parOf,
                        syncToken: _stripSync,
                        done: {for (final h in holes) h: entryIds.isNotEmpty && entryIds.every((p) => latest[p]?[h] != null)},
                        onPick: (h) => setState(() => _hole = h),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          RoundButton(key: const ValueKey('hole-prev'), icon: Icons.chevron_left, fill: rm.surface, color: rm.text, onTap: holes.indexOf(hole) > 0 ? () => setState(() => _hole = holes[holes.indexOf(hole) - 1]) : null),
                          Expanded(child: _HoleInfo(hole: hole, par: par, yards: _yardsFor(hole), strokeIndex: _strokeIndexOf(hole), noCourse: _pars == null)),
                          RoundButton(key: const ValueKey('hole-next'), icon: Icons.chevron_right, fill: rm.surface, color: rm.text, onTap: holes.indexOf(hole) < holes.length - 1 ? () => setState(() => _hole = holes[holes.indexOf(hole) + 1]) : null),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (group.id == mine?.id) GroupSkinsBanner(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, groupId: group.id, uid: widget.uid),
                      if (widget.round['status'] == 'finalized')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            widget.isAdmin ? 'Round ended. Only you can change scores now, and the whole field sees every change in the feed.' : 'Round ended. Only the organizer can edit.',
                            style: TextStyle(color: rm.muted, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final n = groupIds.isEmpty ? 1 : groupIds.length;
                      final room = box.maxHeight - 8;
                      final cardHeight = ScoreCardSizes.heightFor(room, n);
                      if (sideOn) {
                        return ListView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                          children: [_sideCardsList(group.id, groupIds, group.data()['teamSides'], sides, hole, holes, latest, subs, locked)],
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        children: [
                              for (final playerId in groupIds)
                                _PlayerCardLoader(
                                  height: cardHeight,
                                  key: ValueKey('$playerId|$hole'),
                                  playerId: playerId,
                                  isMe: playerId == widget.uid,
                                  par: par,
                                  max: _maxOf(hole),
                                  saved: latest[playerId]?[hole],
                                  draft: _draft['$playerId|$hole'],
                                  expected: _expectedFor(playerId, hole),
                                  totalLine: () {
                                    final t = totalFor(latest[playerId]);
                                    return thruLine(t.holes, t.strokes, parOfScoredHoles(latest[playerId], _pars ?? [for (var i = 0; i < 18; i++) 4]));
                                  }(),
                                  state: _stateOf(subs, playerId, hole, latest[playerId]?[hole]),
                                  locked: locked,
                                  noPickups: _maxMode == 'none',
                                  onStep: (delta) => setState(() {
                                    final current = _draft['$playerId|$hole'] ?? latest[playerId]?[hole]?.strokes ?? _expectedFor(playerId, hole);
                                    final next = stepScore(current, par, delta, max: _maxOf(hole));
                                    if (next != null) {
                                      final s = latest[playerId]?[hole];
                                      // Stepping back to the number already saved is no change: drop the draft so the tick returns.
                                      if (s != null && !s.isPickup && s.strokes == next) {
                                        _draft.remove('$playerId|$hole');
                                      } else {
                                        _draft['$playerId|$hole'] = next;
                                      }
                                    }
                                  }),
                                  onPickup: () => setState(() => _save(playerId, group.id, hole, _maxMode == 'netDoubleBogey' ? par + 2 : _maxOf(hole), 'pickup')),
                                ),
                        ],
                      );
                    },
                  ),
                ),
                if (!locked)
                _SaveBar(
                  hole: hole,
                  enabled: !locked && changed.isNotEmpty,
                  // A side saves from its own card, so a side round has no Save hole button.
                  showSave: !sideOn,
                  // Every player (or side) on this hole has a saved score and nothing is waiting to be saved: the job is done.
                  done: changed.isEmpty && entryIds.isNotEmpty && entryIds.every((p) => latest[p]?[hole] != null),
                  hasNext: holes.indexOf(hole) < holes.length - 1,
                  handIn: widget.round['status'] == 'live' && groupIds.contains(widget.uid)
                      ? FinishCardButton(tournamentId: widget.tournamentId, roundId: widget.roundId, groupId: group.id, label: 'Hand card to organizer')
                      : null,
                  onNext: () => setState(() => _hole = holes[holes.indexOf(hole) + 1]),
                  note: missing.isNotEmpty && changed.isNotEmpty
                      ? '${missing.length} ${missing.length == 1 ? 'player has' : 'players have'} no score on this hole yet'
                      : (_justSaved != null && _justSaved != hole ? 'Hole $_justSaved saved' : null),
                  noteGood: missing.isEmpty,
                  onSave: () => setState(() {
                    final complete = missing.isEmpty;
                    final now = DateTime.now().millisecondsSinceEpoch;
                    for (final p in changed) {
                      final sent = _pickupSent['$p|$hole'];
                      if (sent != null && now - sent < 15000 && _draft['$p|$hole'] == null) continue;
                      _save(p, group.id, hole, _draft['$p|$hole'] ?? _expectedFor(p, hole)!, 'played');
                    }
                    final i = holes.indexOf(hole);
                    if (complete) {
                      _justSaved = hole;
                      _savedTimer?.cancel();
                      _savedTimer = Timer(const Duration(milliseconds: 2500), () {
                        if (mounted) setState(() => _justSaved = null);
                      });
                      if (i < holes.length - 1) _hole = holes[i + 1];
                    }
                  }),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // The cards of this group's sides for one hole.
  Widget _sideCardsList(
    String groupId,
    List<String> groupIds,
    Object? teamSides,
    List<Map<String, dynamic>> sides,
    int hole,
    List<int> holes,
    Map<String, Map<int, ScoreRow>> latest,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> subs,
    bool locked,
  ) {
    final rm = context.rm;
    final setup = sideSetupOf(widget.round)!;
    final index = holes.indexOf(hole);
    final held = {for (final e in _sideCards.entries) e.key: e.value['holes'] as Map<String, dynamic>?};
    return WithNames(
      ids: groupIds,
      uid: widget.uid,
      builder: (context, name, raw) {
        final byId = {for (final id in groupIds) id: raw(id)};
        final without = playersWithoutSide(groupIds, teamSides);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sides.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('No sides yet.', textAlign: TextAlign.center, style: TextStyle(color: rm.muted))),
            for (final side in sides)
              Builder(
                builder: (context) {
                  final sideId = side['id'] as String;
                  final members = [for (final id in (side['playerIds'] as List)) '$id'];
                  final saved = latest[sideId]?[hole];
                  CreditsDraft creditsAt(int h) => creditsFromMap((held[sideId]?['$h'] as Map?)?['credits']);
                  final hcp = sideHandicapOf(_board, sideId);
                  final state = _stateOf(subs, sideId, hole, saved);
                  return SideEntryCard(
                    key: ValueKey('$sideId|$hole'),
                    title: sideTitle([for (final id in members) raw(id)]),
                    members: members,
                    names: byId,
                    par: _parOf(hole),
                    yards: _yardsFor(hole),
                    max: _maxOf(hole),
                    noPickups: _maxMode == 'none',
                    savedStrokes: saved?.strokes,
                    savedPickup: saved?.isPickup ?? false,
                    savedCredits: creditsAt(hole),
                    lastCredits: index > 0 ? creditsAt(holes[index - 1]) : null,
                    keepsCredits: setup.isScramble && setup.credits,
                    handicapNote: hcp == null ? null : 'Handicap $hcp',
                    driveNotes: setup.isScramble && setup.minDrives > 0 ? driveLines(_board, sideId, raw, setup.minDrives) : const [],
                    stateText: state?.text,
                    stateBad: state?.bad ?? false,
                    locked: locked,
                    onSave: (n, credits) => setState(() => _save(sideId, groupId, hole, n, 'played', side: true, credits: credits)),
                    onPickup: (credits) => setState(() => _save(sideId, groupId, hole, _maxMode == 'netDoubleBogey' ? _parOf(hole) + 2 : _maxOf(hole), 'pickup', side: true, credits: credits)),
                  );
                },
              ),
            if (without.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2, bottom: 8), child: Text('Not on a side: ${without.map(raw).join(', ')}', style: TextStyle(color: rm.bogey, fontSize: 12))),
          ],
        );
      },
    );
  }

  Widget _groupPicker(List<QueryDocumentSnapshot<Map<String, dynamic>>> groups, String current, String? mineId) {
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
                  onSelected: (_) => setState(() {
                    _groupId = g.id;
                    _hole = null;
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, textAlign: TextAlign.center, style: TextStyle(color: rm.text, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: rm.muted)),
          ],
        ),
      ),
    );
  }
}

class _HoleInfo extends StatelessWidget {
  const _HoleInfo({required this.hole, required this.par, required this.yards, required this.strokeIndex, required this.noCourse});
  final int hole;
  final int par;
  final int? yards;
  final int? strokeIndex;
  final bool noCourse;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Column(
      children: [
        Text('HOLE $hole${strokeIndex == null ? '' : ' · STROKE INDEX $strokeIndex'}', style: TextStyle(color: rm.muted, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
        Text('Par $par${yards == null ? '' : ' · $yards yds'}', style: TextStyle(color: rm.text, fontSize: 24, fontWeight: FontWeight.w800)),
        if (noCourse) Text('No course yet. Par 4 assumed.', textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 11)),
      ],
    );
  }
}

class _PlayerCardLoader extends StatelessWidget {
  const _PlayerCardLoader({
    super.key,
    required this.playerId,
    required this.isMe,
    required this.par,
    required this.max,
    required this.saved,
    required this.draft,
    required this.expected,
    required this.totalLine,
    required this.state,
    required this.locked,
    required this.noPickups,
    required this.onStep,
    required this.onPickup,
    this.height,
  });

  final double? height;
  final String playerId;
  final bool isMe;
  final int par;
  final int max;
  final ScoreRow? saved;
  final int? draft;
  final int? expected;
  final String totalLine;
  final ({String text, bool bad})? state;
  final bool locked;
  final bool noPickups;
  final ValueChanged<int> onStep;
  final VoidCallback onPickup;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: playerNameOf(playerId),
      builder: (context, snap) => PlayerScoreCard(
        height: height,
        name: '${snap.data ?? '...'}${isMe ? ' (you)' : ''}',
        initial: (snap.data ?? '?').characters.first.toUpperCase(),
        color: avatarColorFor(playerId, context.rm),
        subtitle: totalLine,
        value: draft ?? saved?.strokes ?? expected,
        suggested: draft == null && saved == null && expected != null,
        confirmed: draft == null && saved != null,
        isPickup: draft == null && (saved?.isPickup ?? false),
        par: par,
        max: max,
        stateText: state?.text,
        stateBad: state?.bad ?? false,
        locked: locked,
        canPickup: !locked && !noPickups && !(saved?.isPickup ?? false),
        onMinus: () => onStep(-1),
        onPlus: () => onStep(1),
        onPickup: onPickup,
      ),
    );
  }
}

/// One player's card: avatar, name, how they stand, and the big minus / number / plus.
class PlayerScoreCard extends StatelessWidget {
  const PlayerScoreCard({
    super.key,
    required this.name,
    required this.initial,
    required this.color,
    required this.subtitle,
    required this.value,
    required this.par,
    required this.max,
    required this.locked,
    required this.canPickup,
    required this.onMinus,
    required this.onPlus,
    required this.onPickup,
    this.height,
    this.isPickup = false,
    this.suggested = false,
    this.confirmed = false,
    this.stateText,
    this.stateBad = false,
  });

  // The height this card is given when the list shares the screen between players; null is a natural height.
  final double? height;

  final String name;
  final String initial;
  final Color color;
  final String subtitle;
  final int? value;
  final int par;
  final int max;
  final bool locked;
  final bool canPickup;
  final bool isPickup;
  // True when the number is the expected score, not yet saved or tapped.
  final bool suggested;
  // True when this player's score for the hole is saved (a tick shows on the avatar).
  final bool confirmed;
  final String? stateText;
  final bool stateBad;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onPickup;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final v = value;
    // One compact row: avatar, name with the standing and the Pickup button under it, then minus / score / plus. Every
    // size comes from the width of the card and the height it was given, so the card fits whatever screen it is on.
    return LayoutBuilder(
      builder: (context, box) {
        final s = ScoreCardSizes.forCard(width: box.maxWidth, height: height);
        final pill = isPickup || canPickup;
        return Container(
          margin: EdgeInsets.only(bottom: s.gap),
          padding: EdgeInsets.symmetric(horizontal: s.pad, vertical: 6),
          constraints: BoxConstraints(minHeight: s.cardHeight),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CircleAvatar(radius: s.avatar, backgroundColor: color, child: Text(initial, style: TextStyle(color: rm.onAccent, fontWeight: FontWeight.w800, fontSize: s.avatar * 0.86))),
                      if (confirmed)
                        Positioned(
                          right: -3,
                          bottom: -3,
                          child: Container(
                            key: const ValueKey('confirmed'),
                            width: 17,
                            height: 17,
                            decoration: BoxDecoration(color: rm.score, shape: BoxShape.circle, border: Border.all(color: rm.surface, width: 2)),
                            child: Icon(Icons.check, size: 10, color: rm.onAccent),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(width: s.pad * 0.8),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: s.pad * 0.5),
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: s.name, fontWeight: FontWeight.w700)),
                        // Scaled down rather than cut, so the standing and the button always show whole.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // A common minimum width, so the Pickup buttons line up from one player to the next.
                              ConstrainedBox(constraints: BoxConstraints(minWidth: s.sub * 5.8), child: Text(subtitle, style: TextStyle(color: rm.muted, fontSize: s.sub))),
                              if (pill) SizedBox(width: s.pad * 0.7),
                              if (isPickup)
                                Container(
                                  key: const ValueKey('pickup-tag'),
                                  height: s.pill,
                                  padding: EdgeInsets.symmetric(horizontal: s.pill * 0.45),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(s.pill)),
                                  child: Text('Picked up', style: TextStyle(color: rm.muted, fontSize: s.pillText, fontWeight: FontWeight.w700)),
                                )
                              else if (canPickup)
                                Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    key: const ValueKey('pickup'),
                                    borderRadius: BorderRadius.circular(s.pill),
                                    onTap: onPickup,
                                    child: Container(
                                      height: s.pill,
                                      padding: EdgeInsets.symmetric(horizontal: s.pill * 0.5),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(s.pill), border: Border.all(color: rm.muted.withValues(alpha: 0.7), width: 1.2)),
                                      child: Text('Pickup', style: TextStyle(color: rm.text, fontSize: s.pillText, fontWeight: FontWeight.w700)),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    ),
                  ),
                  if (locked)
                    SizedBox(width: s.button, height: s.button)
                  else
                    RoundButton(key: const ValueKey('minus'), icon: Icons.remove, fill: rm.raised, color: rm.text, size: s.button, onTap: v != null && v <= 1 ? null : onMinus),
                  SizedBox(
                    width: s.scoreWidth,
                    child: Center(child: ScoreMark(strokes: v, par: par, size: s.mark, color: v == null || suggested ? rm.muted : rm.text)),
                  ),
                  if (locked)
                    SizedBox(width: s.button, height: s.button)
                  else
                    RoundButton(key: const ValueKey('plus'), icon: Icons.add, fill: rm.score, color: rm.onAccent, size: s.button, onTap: v != null && v >= max ? null : onPlus),
                ],
              ),
              if (stateText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(stateText!, style: TextStyle(color: stateBad ? rm.bogey : rm.skins, fontSize: 12)),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The sizes inside one player card. [width] is the width the card gets and [height] the height it was given (null means
/// a natural height). Buttons and type are shares of those, kept inside limits that stay tappable and readable.
class ScoreCardSizes {
  const ScoreCardSizes({
    required this.cardHeight,
    required this.gap,
    required this.pad,
    required this.avatar,
    required this.name,
    required this.sub,
    required this.pill,
    required this.pillText,
    required this.button,
    required this.scoreWidth,
    required this.mark,
  });

  factory ScoreCardSizes.forCard({required double width, double? height}) {
    final h = height ?? 68;
    final button = math.min(width * 0.13, h * 0.7).clamp(36.0, 50.0);
    final scoreWidth = (width * 0.15).clamp(40.0, 60.0);
    final pill = (h * 0.38).clamp(24.0, 30.0);
    return ScoreCardSizes(
      cardHeight: h,
      gap: (h * 0.11).clamp(6.0, 10.0),
      pad: (width * 0.035).clamp(10.0, 14.0),
      avatar: (h * 0.3).clamp(17.0, 23.0),
      name: (h * 0.27).clamp(15.0, 19.0),
      sub: (h * 0.17).clamp(11.0, 13.0),
      pill: pill,
      pillText: (pill * 0.46).clamp(11.0, 13.0),
      button: button,
      scoreWidth: scoreWidth,
      mark: math.min(scoreWidth, h * 0.74).clamp(34.0, 50.0),
    );
  }

  /// The height each of [n] cards gets when they share [room]: never taller than looks good, never shorter than a
  /// thumb needs (past that the list scrolls). The gap between cards comes out of the same share.
  static double heightFor(double room, int n) {
    final share = room / n;
    return (share - (share * 0.1).clamp(6.0, 10.0)).clamp(62.0, 96.0);
  }

  final double cardHeight;
  final double gap;
  final double pad;
  final double avatar;
  final double name;
  final double sub;
  final double pill;
  final double pillText;
  final double button;
  final double scoreWidth;
  final double mark;
}

/// A score as a scorecard writes it: the number, with a circle (birdie), two circles (eagle), a box (bogey) or two
/// boxes (double bogey or worse) around it. Par has no mark. Empty (null) shows a dash.
class ScoreMark extends StatelessWidget {
  const ScoreMark({super.key, required this.strokes, required this.par, required this.color, this.size = 48});
  final int? strokes;
  final int par;
  final Color color;
  // The outer width and height; the number and inner ring scale with it.
  final double size;

  @override
  Widget build(BuildContext context) {
    final v = strokes;
    final shape = v == null ? ScoreMarkShape.none : markFor(v, par);
    final number = Text(v == null ? '–' : '$v', key: const ValueKey('score'), style: TextStyle(color: color, fontSize: size * 0.54, fontWeight: FontWeight.w800, height: 1));
    BoxDecoration ring(bool round) => BoxDecoration(
      shape: round ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: round ? null : BorderRadius.circular(5),
      border: Border.all(color: color, width: size < 34 ? 1.5 : 2),
    );
    Widget framed(bool round, bool twice) {
      final inner = Container(width: size * 0.79, height: size * 0.79, alignment: Alignment.center, decoration: ring(round), child: number);
      if (!twice) return SizedBox(width: size, height: size, child: Center(child: inner));
      return Container(key: const ValueKey('mark-double'), width: size, height: size, alignment: Alignment.center, decoration: ring(round), child: inner);
    }

    return switch (shape) {
      ScoreMarkShape.none => SizedBox(width: size, height: size, child: Center(child: number)),
      ScoreMarkShape.circle => KeyedSubtree(key: const ValueKey('mark-circle'), child: framed(true, false)),
      ScoreMarkShape.doubleCircle => framed(true, true),
      ScoreMarkShape.square => KeyedSubtree(key: const ValueKey('mark-square'), child: framed(false, false)),
      ScoreMarkShape.doubleSquare => framed(false, true),
    };
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton({super.key, required this.icon, required this.fill, required this.color, required this.onTap, this.size = 44});
  final IconData icon;
  final Color fill;
  final Color color;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.35 : 1,
    child: Material(
      color: fill,
      shape: const CircleBorder(),
      child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: size, height: size, child: Icon(icon, color: color, size: size * 0.55))),
    ),
  );
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.hole, required this.enabled, this.showSave = true, required this.done, required this.hasNext, this.handIn, required this.onNext, required this.note, required this.noteGood, required this.onSave});
  final int hole;
  final bool enabled;
  // False on a side round: each side card has its own Save.
  final bool showSave;
  // Every score on this hole is saved and nothing is waiting: show the job as done.
  final bool done;
  final bool hasNext;
  // Shown under the done bar on the last hole: tells the organizer this group's card is complete.
  final Widget? handIn;
  final VoidCallback onNext;
  final String? note;
  final bool noteGood;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      color: rm.bg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (noteGood) Icon(Icons.check_circle, size: 15, color: rm.score),
                  if (noteGood) const SizedBox(width: 5),
                  Text(note!, style: TextStyle(color: noteGood ? rm.score : rm.muted, fontSize: 12, fontWeight: noteGood ? FontWeight.w700 : FontWeight.w400)),
                ],
              ),
            ),
          if (done && !hasNext && handIn != null)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: SizedBox(width: double.infinity, height: 48, child: handIn)),
          if (done)
            SizedBox(
              width: double.infinity,
              height: 54,
              child: Container(
                key: const ValueKey('hole-done'),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: rm.score, width: 2)),
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Icon(Icons.check_circle, color: rm.score),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Hole $hole saved', style: TextStyle(color: rm.score, fontSize: 17, fontWeight: FontWeight.w800))),
                    if (hasNext)
                      TextButton(
                        key: const ValueKey('next-hole'),
                        onPressed: onNext,
                        child: Text('Next hole', style: TextStyle(color: rm.text, fontWeight: FontWeight.w800)),
                      ),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
            )
          else if (showSave)
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              key: const ValueKey('save-hole'),
              onPressed: enabled ? onSave : null,
              style: FilledButton.styleFrom(
                backgroundColor: rm.score,
                foregroundColor: rm.onAccent,
                disabledBackgroundColor: rm.raised,
                disabledForegroundColor: rm.muted,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Text('Save hole $hole', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
