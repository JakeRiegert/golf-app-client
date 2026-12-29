import 'dart:async';
import 'stretch_table.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'leaderboard_panel.dart';
import 'best_ball_panel.dart';
import 'stableford_panel.dart';
import 'match_model.dart' show matchEnabled;
import 'match_panel.dart';
import 'round_mode/round_mode_page.dart';
import 'team_panel.dart';
import 'round_end_panel.dart';
import 'rounds_section.dart' show playerNameOf;
import 'scoring_helpers.dart';
import 'side_score_model.dart';
import 'side_score_panel.dart';
import 'slow_load.dart';

// The Score page of a tournament (debug harness, throwaway UI): pick a round and a group, step through the
// holes, save each player's score or a pickup, and watch the live scoreboard. A save is a small write to the
// round's score inbox (see firestore.rules); the server checks it and writes the official score, or turns it
// away with a reason that is shown next to the player. Nothing here decides a score: the screen only reads.

class ScoreSection extends StatefulWidget {
  const ScoreSection({super.key, required this.tournamentId, required this.uid, required this.isAdmin});

  final String tournamentId;
  final String uid;
  final bool isAdmin;

  @override
  State<ScoreSection> createState() => _ScoreSectionState();
}

class _ScoreSectionState extends State<ScoreSection> {
  String? _roundId;

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _rounds =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').snapshots();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _rounds,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: theme.colorScheme.error));
        final all = [...(snapshot.data?.docs ?? [])]..sort((a, b) {
            final byDate = '${a.data()['date']}'.compareTo('${b.data()['date']}');
            if (byDate != 0) return byDate;
            return ((a.data()['number'] as num?) ?? 0).compareTo((b.data()['number'] as num?) ?? 0);
          });
        final docs = all;
        if (docs.isEmpty) {
          return const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No rounds yet. Add one on the Rounds tab.'));
        }
        // Default to the round being played, else the first one still to play.
        final selected = docs.where((d) => d.id == _roundId).firstOrNull ??
            docs.where((d) => d.data()['status'] == 'live').firstOrNull ??
            docs.where((d) => d.data()['status'] == 'scheduled').firstOrNull ??
            docs.first;
        String label(QueryDocumentSnapshot<Map<String, dynamic>> d) {
          final name = d.data()['name'];
          final title = name is String && name.isNotEmpty ? name : 'Round ${docs.indexOf(d) + 1}';
          return '$title · ${d.data()['date']} · ${d.data()['status']}';
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Score', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () => openRoundMode(context, tournamentId: widget.tournamentId, roundId: selected.id, uid: widget.uid, isAdmin: widget.isAdmin),
                icon: const Icon(Icons.sports_golf),
                label: const Text('Open round mode (new)'),
              ),
            ),
            const SizedBox(height: 8),
            if (docs.length > 1)
              DropdownButtonFormField<String>(
                initialValue: selected.id,
                decoration: const InputDecoration(labelText: 'Round'),
                items: [for (final d in docs) DropdownMenuItem(value: d.id, child: Text(label(d), overflow: TextOverflow.ellipsis))],
                onChanged: (id) => setState(() => _roundId = id),
              )
            else
              Text(label(selected), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            _RoundScoring(
              key: ValueKey(selected.id),
              tournamentId: widget.tournamentId,
              roundId: selected.id,
              round: selected.data(),
              uid: widget.uid,
              isAdmin: widget.isAdmin,
            ),
          ],
        );
      },
    );
  }
}

class _RoundScoring extends StatefulWidget {
  const _RoundScoring({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.round,
    required this.uid,
    required this.isAdmin,
  });

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;

  @override
  State<_RoundScoring> createState() => _RoundScoringState();
}

class _RoundScoringState extends State<_RoundScoring> {
  late final DocumentReference<Map<String, dynamic>> _round =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId);
  late Stream<QuerySnapshot<Map<String, dynamic>>> _groups = _round.collection('groups').orderBy('order').snapshots();
  late Stream<QuerySnapshot<Map<String, dynamic>>> _scores = _round.collection('scores').snapshots();
  // Only my own submissions can be read (the rule), which is all this screen needs: the status of what I sent.
  late Stream<QuerySnapshot<Map<String, dynamic>>> _mine = _round
      .collection('submissions')
      .where('enteredBy', isEqualTo: widget.uid)
      .snapshots(includeMetadataChanges: true);

  // Starts the three streams again, for a loading spinner that has waited too long.
  void _reload() => setState(() {
        _groups = _round.collection('groups').orderBy('order').snapshots();
        _scores = _round.collection('scores').snapshots();
        _mine = _round.collection('submissions').where('enteredBy', isEqualTo: widget.uid).snapshots(includeMetadataChanges: true);
      });

  String? _groupId;
  int? _hole;
  final Map<String, int> _draft = {}; // '$playerId|$hole' -> the number being stepped to, before Save

  // Each player's tee pick for this round (rounds/{id}/roundPlayers), for the yardage shown on their card.
  Map<String, Map<String, dynamic>> _picks = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _picksSub;

  // A scramble / alternate shot round: each side's current score and shots (sideCards) and the side board (handicaps, drive counts).
  Map<String, Map<String, dynamic>> _sideCards = {};
  Map<String, dynamic>? _board;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sideCardsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _boardSub;

  @override
  void initState() {
    super.initState();
    _picksSub = _round.collection('roundPlayers').snapshots().listen(
      (snap) {
        if (mounted) setState(() => _picks = {for (final d in snap.docs) d.id: d.data()});
      },
      // The yardage line is a nicety: if the picks cannot be read, the card simply shows no tee.
      onError: (Object _) {},
    );
    _sideCardsSub = _round.collection('sideCards').snapshots().listen(
      (snap) {
        if (mounted) setState(() => _sideCards = {for (final d in snap.docs) d.id: d.data()});
      },
      onError: (Object _) {},
    );
    _boardSub = _round.collection('standings').doc('sideScore').snapshots().listen(
      (snap) {
        if (mounted) setState(() => _board = snap.data());
      },
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _picksSub?.cancel();
    _sideCardsSub?.cancel();
    _boardSub?.cancel();
    super.dispose();
  }

  // "Blue tees · 168 yds" for this player on this hole, or null when the course has no tees. A player who has not picked
  // plays the round's default tee until they do.
  String? _teeNote(String playerId, int hole) {
    final tees = (widget.round['course'] as Map?)?['tees'];
    if (tees is! List || tees.isEmpty) return null;
    final teeId = (_picks[playerId]?['teeId'] as String?) ?? (widget.round['defaultTeeId'] as String?);
    final tee = tees.cast<Map>().where((t) => t['id'] == teeId).firstOrNull;
    if (tee == null) return null;
    final yards = (tee['yards'] as List?)?.elementAtOrNull(hole - 1) as num?;
    return '${tee['name']} tees${yards == null ? '' : ' · ${yards.toInt()} yds'}';
  }

  // The yardage of a hole from the round's default tee (or its first), for the "drove the green" hint.
  int? _yardsFor(int hole) {
    final tees = (widget.round['course'] as Map?)?['tees'];
    if (tees is! List || tees.isEmpty) return null;
    final teeId = widget.round['defaultTeeId'] as String?;
    final tee = tees.cast<Map>().where((t) => t['id'] == teeId).firstOrNull ?? tees.first as Map;
    return ((tee['yards'] as List?)?.elementAtOrNull(hole - 1) as num?)?.toInt();
  }

  // The round's own data, read from the document that was handed in (it updates with the round stream above).
  int get _firstHole => (widget.round['firstHole'] as num?)?.toInt() ?? 1;
  int get _holesPlanned => (widget.round['holesPlanned'] as num?)?.toInt() ?? 18;
  List<int> get _skipped => [for (final h in (widget.round['skippedHoles'] as List?) ?? const []) (h as num).toInt()];
  List<int> get _holes => holesOfRound(_firstHole, _holesPlanned, _skipped);
  List<int>? get _pars {
    final holes = (widget.round['course'] as Map?)?['holes'] as List?;
    if (holes == null) return null;
    return [for (final h in holes) ((h as Map)['par'] as num).toInt()];
  }

  int _parOf(int hole) {
    final pars = _pars;
    return pars != null && hole >= 1 && hole <= pars.length ? pars[hole - 1] : 4;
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

  // A save is one small write to the inbox. It is not awaited: with no signal the write waits on the phone and
  // goes when the connection returns, and the row says so. A refusal by the security rules shows at once.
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
    setState(() => _draft.remove('$playerId|$hole'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _groups,
      builder: (context, groupSnap) {
        if (groupSnap.hasError) return Text('${groupSnap.error}', style: TextStyle(color: theme.colorScheme.error));
        final groups = groupSnap.data?.docs ?? [];
        if (groupSnap.connectionState == ConnectionState.waiting) {
          return SlowLoad(onRetry: _reload);
        }
        if (groups.isEmpty) {
          return const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('This round has no groups yet. Set them on the Rounds tab.'));
        }
        final mine = groups.where((g) => (g.data()['playerIds'] as List).contains(widget.uid)).firstOrNull;
        // A player enters for their own group; an organizer can pick any group.
        final group = groups.where((g) => g.id == _groupId).firstOrNull ?? mine ?? (widget.isAdmin ? groups.first : null);
        if (group == null) {
          return const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text("You are not in a group for this round, so there is nothing for you to score."));
        }
        final groupIds = List<String>.from(group.data()['playerIds'] as List);
        final allIds = [for (final g in groups) ...List<String>.from(g.data()['playerIds'] as List)];
        // A one-ball round (scramble, alternate shot) is scored by side: each side of this group has one card.
        final sideOn = sideFormatOn(widget.round);
        final sides = sideOn
            ? [for (final s in (group.data()['teamSides'] as List?) ?? const []) if (s is Map && s['id'] is String) Map<String, dynamic>.from(s)]
            : <Map<String, dynamic>>[];
        final entryIds = sideOn ? [for (final s in sides) s['id'] as String] : groupIds;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _scores,
          builder: (context, scoreSnap) {
            if (scoreSnap.hasError) return Text('${scoreSnap.error}', style: TextStyle(color: theme.colorScheme.error));
            final latest = latestScores(_rows(scoreSnap.data));
            final holes = _holes;
            // Start on the first hole this group has not finished.
            if (_hole == null && scoreSnap.hasData) {
              _hole = entryIds.isEmpty
                  ? holes.first
                  : holes.firstWhere(
                      (h) => entryIds.any((p) => latest[p]?[h] == null),
                      orElse: () => holes.last,
                    );
            }
            final hole = _hole ?? holes.first;
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _mine,
              builder: (context, mineSnap) {
                final subs = mineSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.isAdmin && groups.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DropdownButtonFormField<String>(
                          initialValue: group.id,
                          decoration: const InputDecoration(labelText: 'Group'),
                          items: [
                            for (final g in groups)
                              DropdownMenuItem(value: g.id, child: Text('Group ${g.data()['order']}${g.id == mine?.id ? ' (yours)' : ''}')),
                          ],
                          onChanged: (id) => setState(() {
                            _groupId = id;
                            _hole = null;
                          }),
                        ),
                      ),
                    if (_pars == null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('This round has no course yet, so par is assumed to be 4. Add a course in Round settings.', style: theme.textTheme.bodySmall),
                      ),
                    _HoleBar(
                      holes: holes,
                      hole: hole,
                      par: _parOf(hole),
                      note: _maxMode == 'none'
                          ? 'No maximum in this round: enter every real stroke.'
                          : _maxMode == 'netDoubleBogey'
                          ? 'Maximum: net double bogey (par + 2 + your handicap strokes on this hole, par + 5 with no handicap). Pick up when you reach it and the app records it.'
                          : 'Most you can score here: ${_maxOf(hole)}. Pickup records exactly ${_maxOf(hole)}.',
                      done: {for (final h in holes) h: entryIds.isNotEmpty && entryIds.every((p) => latest[p]?[h] != null)},
                      onPick: (h) => setState(() => _hole = h),
                    ),
                    const SizedBox(height: 8),
                    if (widget.round['status'] == 'finalized')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('This round has ended. Only the organizer can change scores now.', style: theme.textTheme.bodySmall),
                      ),
                    if (sideOn)
                      _sideBody(group.id, groupIds, group.data()['teamSides'], sides, hole, holes, latest, subs)
                    else
                    for (final playerId in groupIds)
                      _PlayerEntry(
                        key: ValueKey('$playerId|$hole'),
                        playerId: playerId,
                        isMe: playerId == widget.uid,
                        teeNote: _teeNote(playerId, hole),
                        par: _parOf(hole),
                        max: _maxOf(hole),
                        noPickups: _maxMode == 'none',
                        saved: latest[playerId]?[hole],
                        draft: _draft['$playerId|$hole'],
                        submissionState: _stateOf(subs, playerId, hole, latest[playerId]?[hole]),
                        onDraft: (n) => setState(() => _draft['$playerId|$hole'] = n),
                        onSave: (n) => _save(playerId, group.id, hole, n, 'played'),
                        onPickup: () => _save(playerId, group.id, hole, _maxMode == 'netDoubleBogey' ? _parOf(hole) + 2 : _maxOf(hole), 'pickup'),
                        locked: widget.round['status'] == 'finalized' && !widget.isAdmin,
                      ),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: holes.indexOf(hole) > 0 ? () => setState(() => _hole = holes[holes.indexOf(hole) - 1]) : null,
                          icon: const Icon(Icons.chevron_left),
                          label: const Text('Previous hole'),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: holes.indexOf(hole) < holes.length - 1 ? () => setState(() => _hole = holes[holes.indexOf(hole) + 1]) : null,
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Next hole'),
                        ),
                      ],
                    ),
                    if (widget.round['status'] == 'live' && groupIds.contains(widget.uid))
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FinishCardButton(tournamentId: widget.tournamentId, roundId: widget.roundId, groupId: group.id),
                      ),
                    const Divider(height: 32),
                    if (!sideOn) LeaderboardPanel(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, myId: widget.uid),
                    RoundSidePanel(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, myId: widget.uid),
                    RoundStablefordPanel(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, myId: widget.uid),
                    RoundBestBallPanel(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, myId: widget.uid),
                    if (matchEnabled(widget.round)) ...[
                      const Divider(height: 32),
                      MatchBoard(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round, uid: widget.uid, isAdmin: widget.isAdmin),
                    ],
                    const SizedBox(height: 16),
                    RoundTeamsBoard(tournamentId: widget.tournamentId, roundId: widget.roundId),
                    if (widget.isAdmin) ...[
                      const Divider(height: 32),
                      RoundEndPanel(tournamentId: widget.tournamentId, roundId: widget.roundId, round: widget.round),
                    ],
                    if (!sideOn) const Divider(height: 32),
                    if (!sideOn) _Scoreboard(ids: allIds, latest: latest, holes: holes, pars: _pars ?? [for (var i = 0; i < 18; i++) 4], myId: widget.uid, ended: widget.round['status'] == 'finalized'),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  // The cards of this group's sides for one hole (scramble, alternate shot).
  Widget _sideBody(
    String groupId,
    List<String> groupIds,
    Object? teamSides,
    List<Map<String, dynamic>> sides,
    int hole,
    List<int> holes,
    Map<String, Map<int, ScoreRow>> latest,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> subs,
  ) {
    final setup = sideSetupOf(widget.round)!;
    final theme = Theme.of(context);
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final id in groupIds) playerNameOf(id)]),
      builder: (context, snap) {
        final list = snap.data;
        if (list == null) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
        final names = {for (var i = 0; i < groupIds.length; i++) groupIds[i]: list[i]};
        String name(String id) => names[id] ?? '...';
        final without = playersWithoutSide(groupIds, teamSides);
        final index = holes.indexOf(hole);
        Map<String, dynamic>? sideHoles(String sideId) => _sideCards[sideId]?['holes'] as Map<String, dynamic>?;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sides.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('This group has no sides yet, so there is no score to enter. The organizer sets them on the Rounds tab (Set sides).', style: TextStyle(color: theme.colorScheme.error)),
              )
            else if (without.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${without.map(name).join(', ')} ${without.length == 1 ? 'is' : 'are'} not on a side, so their score is not counted. The organizer can fix that on the Rounds tab.', style: TextStyle(color: theme.colorScheme.error)),
              ),
            for (final side in sides)
              Builder(
                builder: (context) {
                  final sideId = side['id'] as String;
                  final members = [for (final id in (side['playerIds'] as List)) '$id'];
                  final saved = latest[sideId]?[hole];
                  final held = sideHoles(sideId);
                  CreditsDraft creditsAt(int h) => creditsFromMap((held?['$h'] as Map?)?['credits']);
                  final hcp = sideHandicapOf(_board, sideId);
                  final state = _stateOf(subs, sideId, hole, saved);
                  return SideEntry(
                    key: ValueKey('$sideId|$hole'),
                    title: sideTitle([for (final id in members) name(id)]),
                    members: members,
                    names: names,
                    par: _parOf(hole),
                    yards: _yardsFor(hole),
                    max: _maxOf(hole),
                    noPickups: _maxMode == 'none',
                    savedStrokes: saved?.strokes,
                    savedPickup: saved?.isPickup ?? false,
                    savedCredits: creditsAt(hole),
                    lastCredits: index > 0 ? creditsAt(holes[index - 1]) : null,
                    keepsCredits: setup.isScramble && setup.credits,
                    handicapNote: hcp == null ? null : 'Side handicap $hcp',
                    driveNotes: setup.isScramble && setup.minDrives > 0 ? driveLines(_board, sideId, name, setup.minDrives) : const [],
                    stateText: state?.text,
                    stateBad: state?.tone == _Tone.bad,
                    locked: widget.round['status'] == 'finalized' && !widget.isAdmin,
                    onSave: (n, credits) => _save(sideId, groupId, hole, n, 'played', side: true, credits: credits),
                    onPickup: (credits) => _save(sideId, groupId, hole, _maxMode == 'netDoubleBogey' ? _parOf(hole) + 2 : _maxOf(hole), 'pickup', side: true, credits: credits),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  // What happened to the last thing I sent for this player and hole: still on the phone, with the server, or
  // turned away (with the reason). Null when there is nothing to say.
  _SubState? _stateOf(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> subs,
    String playerId,
    int hole,
    ScoreRow? saved,
  ) {
    QueryDocumentSnapshot<Map<String, dynamic>>? last;
    for (final s in subs) {
      final d = s.data();
      if (d['playerId'] != playerId || (d['hole'] as num?)?.toInt() != hole) continue;
      if (last == null || ((d['clientTime'] as num?) ?? 0) > ((last.data()['clientTime'] as num?) ?? 0)) last = s;
    }
    if (last == null) return null;
    final d = last.data();
    if (last.metadata.hasPendingWrites) return const _SubState('Not sent yet. It will go when you have signal.', _Tone.warn);
    if (d['outcome'] == null) return const _SubState('Sending...', _Tone.warn);
    if (d['outcome'] == 'rejected') {
      // A turned-away score only matters while it is the newest word on this hole.
      final newerSaved = saved != null && saved.clientTime > ((d['clientTime'] as num?) ?? 0).toInt();
      if (newerSaved) return null;
      return _SubState('Not saved: ${d['reason'] ?? d['reasonCode']}', _Tone.bad);
    }
    if (d['outcome'] == 'accepted_late') return _SubState('${d['reason']}', _Tone.warn);
    return null;
  }
}

enum _Tone { warn, bad }

class _SubState {
  const _SubState(this.text, this.tone);
  final String text;
  final _Tone tone;
}

// The hole picker: the current hole, its par, and a chip per hole (ticked once everyone in the group has one).
class _HoleBar extends StatelessWidget {
  const _HoleBar({required this.holes, required this.hole, required this.par, required this.note, required this.done, required this.onPick});

  final List<int> holes;
  final int hole;
  final int par;
  final String note;
  final Map<int, bool> done;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Hole $hole · Par $par', style: theme.textTheme.titleLarge),
        Text(note, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final h in holes)
              ChoiceChip(
                label: Text('$h'),
                avatar: done[h] == true ? const Icon(Icons.check, size: 16) : null,
                selected: h == hole,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onPick(h),
              ),
          ],
        ),
      ],
    );
  }
}

class _PlayerEntry extends StatelessWidget {
  const _PlayerEntry({
    super.key,
    required this.playerId,
    required this.isMe,
    required this.teeNote,
    required this.par,
    required this.max,
    required this.noPickups,
    required this.saved,
    required this.draft,
    required this.submissionState,
    required this.onDraft,
    required this.onSave,
    required this.onPickup,
    required this.locked,
  });

  final String playerId;
  final bool isMe;
  final String? teeNote;
  final int par;
  final int max;
  final bool noPickups;
  final ScoreRow? saved;
  final int? draft;
  final _SubState? submissionState;
  final ValueChanged<int> onDraft;
  final ValueChanged<int> onSave;
  final VoidCallback onPickup;
  // The round has ended and this person is not an organizer: the card is read-only.
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = draft ?? saved?.strokes ?? par;
    final over = value > max;
    final unchanged = saved != null && !saved!.isPickup && saved!.strokes == value && draft == null;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: FutureBuilder<String>(
                    future: playerNameOf(playerId),
                    builder: (context, snap) => Text('${snap.data ?? '...'}${isMe ? ' (you)' : ''}', style: theme.textTheme.titleMedium),
                  ),
                ),
                Text(
                  saved == null ? 'No score yet' : (saved!.isPickup ? 'Saved: pickup (${saved!.strokes})' : 'Saved: ${saved!.strokes}'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            if (teeNote != null) Text(teeNote!, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  iconSize: 28,
                  onPressed: !locked && value > 1 ? () => onDraft(value - 1) : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 72,
                  child: Text('$value', textAlign: TextAlign.center, style: theme.textTheme.displaySmall),
                ),
                IconButton.filledTonal(
                  iconSize: 28,
                  onPressed: !locked && value < maxStrokes ? () => onDraft(value + 1) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: locked || over || unchanged ? null : () => onSave(value),
                    child: Text(saved == null ? 'Save $value' : 'Change to $value'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: locked || noPickups || (saved?.isPickup ?? false) ? null : onPickup,
                  child: Text(noPickups ? 'No pickups' : (max >= 30 ? 'Pickup' : 'Pickup ($max)')),
                ),
              ],
            ),
            if (over)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Over this round\'s maximum of $max on a par $par. Use Pickup, or change the round\'s maximum.', style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (submissionState != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  submissionState!.text,
                  style: TextStyle(color: submissionState!.tone == _Tone.bad ? theme.colorScheme.error : Colors.orange.shade800),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Everyone in the round: thru, total, to par, and a hole-by-hole grid. A pickup shows with a star.
class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.ids, required this.latest, required this.holes, required this.pars, required this.myId, required this.ended});

  final bool ended;

  final List<String> ids;
  final Map<String, Map<int, ScoreRow>> latest;
  final List<int> holes;
  final List<int> pars;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = [
      for (final id in ids.toSet())
        (
          id: id,
          total: totalFor(latest[id]),
          par: parOfScoredHoles(latest[id], pars),
        ),
    ]..sort((a, b) {
        if (a.total.holes == 0 && b.total.holes == 0) return 0;
        if (a.total.holes == 0) return 1;
        if (b.total.holes == 0) return -1;
        return (a.total.strokes - a.par).compareTo(b.total.strokes - b.par);
      });
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final e in entries) playerNameOf(e.id)]),
      builder: (context, snap) {
        final names = snap.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Scoreboard', style: theme.textTheme.titleLarge),
            Text('Gross strokes${ended ? '' : ', live'}. * = pickup, recorded as the round maximum.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            if (names == null)
              const LinearProgressIndicator()
            else
              StretchTable(
 child: DataTable(                  horizontalMargin: 8,
                  headingRowHeight: 36,
                  dataRowMinHeight: 32,
                  dataRowMaxHeight: 36,
                  columns: [
                    const DataColumn(label: Text('Player')),
                    const DataColumn(label: Text('Thru')),
                    const DataColumn(label: Text('Tot')),
                    const DataColumn(label: Text('+/-')),
                    for (final h in holes) DataColumn(label: Text('$h')),
                  ],
                  rows: [
                    for (var i = 0; i < entries.length; i++)
                      DataRow(
                        cells: [
                          DataCell(Text('${names[i]}${entries[i].id == myId ? ' (you)' : ''}')),
                          DataCell(Text('${entries[i].total.holes}')),
                          DataCell(Text(entries[i].total.holes == 0 ? '-' : '${entries[i].total.strokes}')),
                          DataCell(Text(entries[i].total.holes == 0 ? '-' : toParLabel(entries[i].total.strokes, entries[i].par))),
                          for (final h in holes) DataCell(_cell(latest[entries[i].id]?[h], h, theme)),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _cell(ScoreRow? row, int hole, ThemeData theme) {
    if (row == null) return const Text('');
    final par = hole >= 1 && hole <= pars.length ? pars[hole - 1] : 4;
    final color = row.strokes < par ? Colors.green.shade700 : (row.strokes > par ? theme.colorScheme.error : null);
    return Text('${row.strokes}${row.isPickup ? '*' : ''}', style: TextStyle(color: color, fontWeight: row.strokes < par ? FontWeight.bold : null));
  }
}
