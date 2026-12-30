import 'package:cloud_firestore/cloud_firestore.dart';
import 'stableford_card_model.dart' show roundYards;
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'match_card_model.dart';
import 'match_model.dart';
import 'round_mode/match_card.dart';
import 'rounds_section.dart' show playerNameOf;
import 'side_score_model.dart' show sideSetupOf;
import 'skins_panel.dart' show sendCall;

// Match play (debug harness, throwaway UI). The same screens as every other round: this adds a settings line to the round,
// a way to pair players inside a group, a board of the matches on the Score tab and for spectators, a Concede button, and
// the organizer's choice for matches that were not finished when the round ends. The server decides everything
// (functions/src/matchRules.ts, match.ts, matchActions.ts); this only reads standings/match and calls it.

const _valueChoices = <double>[0, 0.5, 1, 1.5, 2, 2.5, 3, 4, 5];

Future<List<String>> _namesOf(Iterable<String> ids) => Future.wait([for (final id in ids) playerNameOf(id)]);

// ---- the round's match play settings ---------------------------------------------------------------------------

class MatchSettingsPanel extends StatefulWidget {
  const MatchSettingsPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.canEdit});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final bool canEdit;

  @override
  State<MatchSettingsPanel> createState() => _MatchSettingsPanelState();
}

class _MatchSettingsPanelState extends State<MatchSettingsPanel> {
  bool _busy = false;

  Future<void> _setUp() async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _SetupDialog(current: matchSetupOf(widget.round), stakeLocked: (widget.round['status'] as String?) != 'scheduled'),
    );
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await sendCall(context, 'setRoundMatch', {'tournamentId': widget.tournamentId, 'roundId': widget.roundId, ...values}, done: 'Match play saved.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setup = matchSetupOf(widget.round);
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    final open = status == 'scheduled' || status == 'live';
    final editable = widget.canEdit && open;
    if (!setup.enabled && !editable) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Match play', style: theme.textTheme.titleSmall),
        Text(setupLine(setup), style: theme.textTheme.bodySmall),
        if (setup.enabled)
          Text(
            sideSetupOf(widget.round) != null
                ? 'The sides in each group play each other in the order they are listed (side 1 v side 2, side 3 v side 4). Anyone in a match can concede a hole from the Score tab.'
                : 'Pair players into matches inside each group (Groups, below). Anyone in a match can concede a hole from the Score tab.',
            style: theme.textTheme.bodySmall,
          ),
        if (editable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _setUp,
              icon: const Icon(Icons.sports_golf),
              label: Text(setup.enabled ? 'Change match play' : 'Set up match play'),
            ),
          ),
      ],
    );
  }
}

class _SetupDialog extends StatefulWidget {
  const _SetupDialog({required this.current, required this.stakeLocked});

  final MatchSetup current;
  // The stake cannot change once the round has started.
  final bool stakeLocked;

  @override
  State<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends State<_SetupDialog> {
  late bool _on = true;
  late bool _net = widget.current.net;
  late bool _three = widget.current.three;
  late double _front = widget.current.front.toDouble();
  late double _back = widget.current.back.toDouble();
  late double _total = widget.current.total.toDouble();
  late final TextEditingController _stake = TextEditingController(text: widget.current.stakeCents > 0 ? stakeText(widget.current.stakeCents).replaceFirst('\$', '') : '');
  String? _stakeError;

  @override
  void dispose() {
    _stake.dispose();
    super.dispose();
  }

  Widget _points(String label, double value, ValueChanged<double> onChanged) => DropdownButtonFormField<double>(
    initialValue: _valueChoices.contains(value) ? value : 1,
    decoration: InputDecoration(labelText: label),
    items: [for (final v in _valueChoices) DropdownMenuItem(value: v, child: Text(pointsText(v)))],
    onChanged: (v) => onChanged(v ?? 1),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Match play'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Match play on this round'), value: _on, onChanged: (v) => setState(() => _on = v)),
          if (_on) ...[
            const Text('Scoring'),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: true, label: Text('Net')), ButtonSegment(value: false, label: Text('Gross'))],
              selected: {_net},
              onSelectionChanged: (v) => setState(() => _net = v.first),
            ),
            if (_net) ...[
              const SizedBox(height: 4),
              const Text('Everyone plays off the lowest handicap in their match.'),
            ],
            const SizedBox(height: 12),
            const Text('Points'),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: false, label: Text('One per match')), ButtonSegment(value: true, label: Text('Front, back, total'))],
              selected: {_three},
              onSelectionChanged: (v) => setState(() => _three = v.first),
            ),
            const SizedBox(height: 8),
            if (_three) ...[
              _points('Front nine', _front, (v) => setState(() => _front = v)),
              _points('Back nine', _back, (v) => setState(() => _back = v)),
              _points('Whole round', _total, (v) => setState(() => _total = v)),
              const Text('A nine-hole round has only the whole round. A halved part splits its points.'),
            ] else
              _points('Points for the match', _total, (v) => setState(() => _total = v)),
            const SizedBox(height: 8),
            TextField(
              controller: _stake,
              enabled: !widget.stakeLocked,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Stake per player per point, in dollars (optional)',
                helperText: widget.stakeLocked ? 'Locked: the round has started.' : 'Each point lost costs a player this much, paid to the other side. Locks when the round starts.',
                errorText: _stakeError,
              ),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          final stake = parseStakeCents(_stake.text);
          if (_on && !widget.stakeLocked && stake == null) {
            setState(() => _stakeError = 'An amount from \$0.01 to \$100,000, or leave it empty for no money.');
            return;
          }
          popDialog(context, <String, Object?>{
            'enabled': _on,
            if (_on) ...{
              'scoring': _net ? 'net' : 'gross',
              'pointsMode': _three ? 'three' : 'one',
              'values': {'front': _front, 'back': _back, 'total': _total},
              if (!widget.stakeLocked) 'stakeCents': stake,
            },
          });
        },
        child: const Text('Save'),
      ),
    ],
  );
}

// ---- pairing the players of a group ---------------------------------------------------------------------------------

/// Asks who plays whom inside one group. Returns the matches to save: [{id?, sides: [{playerIds}, {playerIds}]}].
class MatchesDialog extends StatefulWidget {
  const MatchesDialog({super.key, required this.playerIds, required this.names, required this.existing});

  final List<String> playerIds;
  final List<String> names;
  // The group's matches now ({id, sides}), so a match keeps its id when it is only re-saved.
  final List<Map<String, dynamic>> existing;

  @override
  State<MatchesDialog> createState() => _MatchesDialogState();
}

class _MatchesDialogState extends State<MatchesDialog> {
  // player id -> "<match number>:<side 0 or 1>", or absent for a player who is not in a match.
  final Map<String, String> _slot = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    for (var m = 0; m < widget.existing.length; m++) {
      final sides = widget.existing[m]['sides'] as List;
      for (var s = 0; s < 2; s++) {
        for (final id in (sides[s] as Map)['playerIds'] as List) {
          _slot['$id'] = '$m:$s';
        }
      }
    }
  }

  int get _slots => (widget.playerIds.length ~/ 2).clamp(1, 4);

  // Singles: players paired in order. Best ball: the first half of the group against the second half.
  void _fill({required bool bestBall}) {
    _slot.clear();
    final ids = widget.playerIds;
    if (bestBall) {
      final half = ids.length ~/ 2;
      for (var i = 0; i < half * 2; i++) {
        _slot[ids[i]] = '0:${i < half ? 0 : 1}';
      }
    } else {
      for (var i = 0; i + 1 < ids.length; i += 2) {
        _slot[ids[i]] = '${i ~/ 2}:0';
        _slot[ids[i + 1]] = '${i ~/ 2}:1';
      }
    }
    setState(() => _error = null);
  }

  List<Map<String, Object?>>? _result() {
    final matches = <Map<String, Object?>>[];
    for (var m = 0; m < _slots; m++) {
      final a = [for (final id in widget.playerIds) if (_slot[id] == '$m:0') id];
      final b = [for (final id in widget.playerIds) if (_slot[id] == '$m:1') id];
      if (a.isEmpty && b.isEmpty) continue;
      if (a.isEmpty || b.isEmpty || a.length != b.length) {
        setState(() => _error = 'Match ${m + 1} needs the same number of players on each side.');
        return null;
      }
      final id = m < widget.existing.length ? widget.existing[m]['id'] : null;
      matches.add({'id': ?id, 'sides': [{'playerIds': a}, {'playerIds': b}]});
    }
    return matches;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Matches in this group'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Pick each player\'s match and side. Sides in a match must be the same size.'),
          Wrap(
            spacing: 8,
            children: [
              TextButton(onPressed: () => _fill(bestBall: false), child: const Text('Singles (pair in order)')),
              TextButton(onPressed: () => _fill(bestBall: true), child: const Text('Best ball (first half v second half)')),
              TextButton(onPressed: () => setState(_slot.clear), child: const Text('No matches')),
            ],
          ),
          for (var i = 0; i < widget.playerIds.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DropdownButtonFormField<String?>(
                initialValue: _slot[widget.playerIds[i]],
                key: ValueKey('${widget.playerIds[i]}|${_slot[widget.playerIds[i]]}'),
                decoration: InputDecoration(labelText: widget.names[i], isDense: true),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Not in a match')),
                  for (var m = 0; m < _slots; m++)
                    for (var s = 0; s < 2; s++) DropdownMenuItem<String?>(value: '$m:$s', child: Text('Match ${m + 1}, side ${s == 0 ? 'A' : 'B'}')),
                ],
                onChanged: (v) => setState(() {
                  if (v == null) {
                    _slot.remove(widget.playerIds[i]);
                  } else {
                    _slot[widget.playerIds[i]] = v;
                  }
                  _error = null;
                }),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          final result = _result();
          if (result != null) popDialog(context, result);
        },
        child: const Text('Save matches'),
      ),
    ],
  );
}

// ---- when the round ends with matches unfinished ---------------------------------------------------------------------

/// Asks the organizer what happens to every part that was not finished. Null when they back out; otherwise
/// a map from the part key (matchId, underscore, part) to "leader", "halve" or "drop", for every part listed.
Future<Map<String, String>?> showMatchDecisionsDialog(BuildContext context, List<Map<String, dynamic>> pending, {required bool three}) async {
  final ids = {
    for (final p in pending)
      for (final side in p['sides'] as List) ...[for (final id in (side as Map)['playerIds'] as List) '$id'],
  };
  final list = ids.toList();
  final names = await _namesOf(list);
  if (!context.mounted) return null;
  final byId = {for (var i = 0; i < list.length; i++) list[i]: names[i]};
  return showDialog<Map<String, String>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DecisionsDialog(pending: pending, name: (id) => byId[id] ?? '...', three: three),
  );
}

class _DecisionsDialog extends StatefulWidget {
  const _DecisionsDialog({required this.pending, required this.name, required this.three});

  final List<Map<String, dynamic>> pending;
  final String Function(String id) name;
  final bool three;

  @override
  State<_DecisionsDialog> createState() => _DecisionsDialogState();
}

class _DecisionsDialogState extends State<_DecisionsDialog> {
  final Map<String, String> _chosen = {};

  @override
  Widget build(BuildContext context) {
    final all = widget.pending.every((p) => _chosen.containsKey('${p['key']}'));
    return AlertDialog(
      title: Text('${widget.pending.length} unfinished match ${widget.pending.length == 1 ? 'part' : 'parts'}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('The round cannot end until you decide what each of these is worth.'),
            const SizedBox(height: 8),
            const Text('Same answer for all:'),
            Wrap(
              spacing: 8,
              children: [
                for (final d in const ['leader', 'halve', 'drop'])
                  OutlinedButton(
                    onPressed: () => setState(() {
                      for (final p in widget.pending) {
                        _chosen['${p['key']}'] = d;
                      }
                    }),
                    child: Text(decisionLabel(d)),
                  ),
              ],
            ),
            const Divider(height: 24),
            for (final p in widget.pending) ...[
              Text(pendingLine(p, widget.name, three: widget.three), style: const TextStyle(fontWeight: FontWeight.w600)),
              RadioGroup<String>(
                groupValue: _chosen['${p['key']}'],
                onChanged: (v) => setState(() {
                  if (v != null) _chosen['${p['key']}'] = v;
                }),
                child: Column(
                  children: [
                    for (final d in const ['leader', 'halve', 'drop']) RadioListTile<String>(dense: true, contentPadding: EdgeInsets.zero, title: Text(decisionLabel(d)), value: d),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => popDialog(context), child: const Text('Back')),
        FilledButton(onPressed: all ? () => popDialog(context, Map<String, String>.from(_chosen)) : null, child: const Text('End round')),
      ],
    );
  }
}

// ---- the board ---------------------------------------------------------------------------------------------------

class MatchBoard extends StatefulWidget {
  const MatchBoard({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.round,
    required this.uid,
    this.isAdmin = false,
    this.spectator = false,
    this.roundMode = false,
  });

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;
  final bool spectator;
  // Draws each match with the round-mode cards (three-score row, hole tiles) instead of the plain harness text.
  final bool roundMode;

  @override
  State<MatchBoard> createState() => _MatchBoardState();
}

class _MatchBoardState extends State<MatchBoard> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _doc = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds')
      .doc(widget.roundId)
      .collection('standings')
      .doc('match')
      .snapshots();

  final Map<String, String> _names = {};
  bool _busy = false;

  Map<String, Object?> get _ids => {'tournamentId': widget.tournamentId, 'roundId': widget.roundId};
  String _name(String id) => _names[id] ?? '...';

  void _load(Iterable<String> ids) {
    for (final id in ids.where((id) => !_names.containsKey(id)).toList()) {
      _names[id] = '...';
      playerNameOf(id).then((name) {
        if (mounted) setState(() => _names[id] = name);
      });
    }
  }

  List<String> _side(Map<String, dynamic> match, int i) => [for (final id in ((match['sides'] as List)[i] as Map)['playerIds'] as List) '$id'];

  Future<void> _do(Future<bool> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _concede(Map<String, dynamic> match) async {
    final holes = [for (final h in ((match['result'] as Map)['holes'] as List)) (h as Map)['hole'] as int];
    final a = sideText([for (final id in _side(match, 0)) _name(id)]);
    final b = sideText([for (final id in _side(match, 1)) _name(id)]);
    final pick = await showDialog<({int hole, int side})>(
      context: context,
      builder: (_) => _ConcedeDialog(holes: holes, a: a, b: b),
    );
    if (pick == null || !mounted) return;
    await _do(
      () => sendCall(
        context,
        'concedeHole',
        {..._ids, 'groupId': match['groupId'], 'matchId': match['matchId'], 'hole': pick.hole, 'side': pick.side},
        done: 'Hole ${pick.hole} conceded. It goes to ${pick.side == 0 ? b : a}.',
      ),
    );
  }

  Future<void> _undo(Map<String, dynamic> match, int hole) => _do(
    () => sendCall(context, 'undoConcession', {..._ids, 'groupId': match['groupId'], 'matchId': match['matchId'], 'hole': hole}, done: 'Concession taken back.'),
  );

  Future<void> _decide(String matchId, String part) async {
    final decision = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('What is the ${partName(part, three: matchSetupOf(widget.round).three).toLowerCase()} worth?'),
        children: [for (final d in const ['leader', 'halve', 'drop']) SimpleDialogOption(onPressed: () => popDialog(context, d), child: Text(decisionLabel(d)))],
      ),
    );
    if (decision == null || !mounted) return;
    await _do(() => sendCall(context, 'setMatchDecision', {..._ids, 'matchId': matchId, 'part': part, 'decision': decision}, done: 'Decision saved. Everyone can see it.'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setup = matchSetupOf(widget.round);
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: theme.colorScheme.error));
        final data = snapshot.data?.data();
        final matches = [for (final m in (data?['matches'] as List?) ?? const []) Map<String, dynamic>.from(m as Map)];
        _load([for (final m in matches) for (var i = 0; i < 2; i++) ..._side(m, i)]);
        if (widget.roundMode) {
          if (matches.isEmpty) {
            return Text(status == 'scheduled' ? 'Matches show here once the round starts.' : 'No matches are set up in this round.', style: theme.textTheme.bodySmall);
          }
          return TeamMatchColors(
            tournamentId: widget.tournamentId,
            roundId: widget.roundId,
            builder: (context, teamColors) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(setupLine(setup, showMoney: !widget.spectator), style: theme.textTheme.bodySmall)),
                for (final m in matchesMineFirst(matches, widget.uid)) _detailCard(m, setup, status, teamColors['${m['matchId']}']),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Matches', style: theme.textTheme.titleLarge),
            Text(setupLine(setup, showMoney: !widget.spectator), style: theme.textTheme.bodySmall),
            if (matches.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  status == 'scheduled' ? 'Matches show here once the round starts.' : 'No matches are set up in this round.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            for (final m in matches) _card(context, m, setup, status),
          ],
        );
      },
    );
  }

  String _shown(String id) => id == widget.uid ? 'You' : _name(id);

  Widget _detailCard(Map<String, dynamic> match, MatchSetup setup, String status, List<Color>? teamColors) {
    final summary = MatchSummary.from(match, setup);
    final result = match['result'] is Map;
    final mine = summary.involves(widget.uid);
    final canConcede = !widget.spectator && result && (widget.isAdmin || (mine && status == 'live')) && (status == 'live' || (widget.isAdmin && status == 'finalized'));
    return MatchDetailCard(
      summary: summary,
      match: match,
      setup: setup,
      uid: widget.uid,
      name: _shown,
      canConcede: canConcede,
      canDecide: widget.isAdmin && status == 'finalized',
      busy: _busy,
      onConcede: () => _concede(match),
      onUndo: (hole) => _undo(match, hole),
      onDecide: (part) => _decide('${match['matchId']}', part),
      colors: teamColors,
      yards: roundYards(widget.round),
    );
  }

  Widget _card(BuildContext context, Map<String, dynamic> match, MatchSetup setup, String status) {
    final theme = Theme.of(context);
    final a = [for (final id in _side(match, 0)) _name(id)];
    final b = [for (final id in _side(match, 1)) _name(id)];
    final result = match['result'] is Map ? Map<String, dynamic>.from(match['result'] as Map) : null;
    final mine = _side(match, 0).contains(widget.uid) || _side(match, 1).contains(widget.uid);
    final canConcede = !widget.spectator && result != null && (widget.isAdmin || (mine && status == 'live')) && (status == 'live' || (widget.isAdmin && status == 'finalized'));
    final segments = [for (final s in (result?['segments'] as List?) ?? const []) Map<String, dynamic>.from(s as Map)];
    final points = result?['points'] as List?;
    final settled = segments.any((s) => s['points'] != null);
    final strokes = result == null || !setup.net ? null : strokesLine(result, _name, sides: [_side(match, 0), _side(match, 1)]);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: mine ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${matchTitle(a, b)} · Group ${match['groupOrder']}', style: theme.textTheme.titleSmall),
          if (match['blocked'] == 'mixedTables')
            Text("Not scored: these players play different hole rankings (men's and women's). Match play does not compare those yet.", style: theme.textTheme.bodySmall)
          else if (match['blocked'] == 'noCourse')
            Text('Not scored: the round has no course yet.', style: theme.textTheme.bodySmall),
          for (final s in segments) ...[
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${partName('${s['key']}', three: setup.three)}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: segmentLine(s, sideText(a), sideText(b))),
                  if (segmentPoints(s, sideText(a), sideText(b)) != null) TextSpan(text: ' · ${segmentPoints(s, sideText(a), sideText(b))}'),
                ],
              ),
            ),
            if (widget.isAdmin && s['state'] == 'unfinished' && status == 'finalized')
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : () => _decide('${match['matchId']}', '${s['key']}'),
                  child: Text(s['decision'] == null ? 'Decide what it is worth' : 'Change the decision'),
                ),
              ),
          ],
          if (settled && points != null) Text('Points: ${sideText(a)} ${pointsText(points[0] as num)}, ${sideText(b)} ${pointsText(points[1] as num)}', style: theme.textTheme.bodySmall),
          if (strokes != null) Text('Strokes: $strokes', style: theme.textTheme.bodySmall),
          if (result != null && (result['handicapMissing'] as List?)?.isNotEmpty == true)
            Text('No handicap for ${sideText([for (final id in result['handicapMissing'] as List) _name('$id')])}: counted as 0.', style: theme.textTheme.bodySmall),
          if (result != null)
            for (final c in concededHoles(result))
              Row(
                children: [
                  Expanded(child: Text('Hole ${c['hole']} conceded by ${sideText(c['side'] == 0 ? a : b)}')),
                  if (canConcede)
                    TextButton(onPressed: _busy ? null : () => _undo(match, c['hole']!), child: const Text('Take back')),
                ],
              ),
          if (canConcede)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: _busy ? null : () => _concede(match), icon: const Icon(Icons.flag_outlined), label: const Text('Concede a hole')),
            ),
        ],
      ),
    );
  }
}

class _ConcedeDialog extends StatefulWidget {
  const _ConcedeDialog({required this.holes, required this.a, required this.b});

  final List<int> holes;
  final String a;
  final String b;

  @override
  State<_ConcedeDialog> createState() => _ConcedeDialogState();
}

class _ConcedeDialogState extends State<_ConcedeDialog> {
  int? _hole;
  int? _side;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Concede a hole'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('The hole goes to the other side whatever the scores are. The scores stay on the cards. Everyone sees it in the feed.'),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          initialValue: _hole,
          decoration: const InputDecoration(labelText: 'Hole'),
          items: [for (final h in widget.holes) DropdownMenuItem(value: h, child: Text('Hole $h'))],
          onChanged: (v) => setState(() => _hole = v),
        ),
        RadioGroup<int>(
          groupValue: _side,
          onChanged: (v) => setState(() => _side = v),
          child: Column(
            children: [
              RadioListTile<int>(dense: true, contentPadding: EdgeInsets.zero, title: Text('${widget.a} concede${widget.a.contains(' & ') ? '' : 's'}'), value: 0),
              RadioListTile<int>(dense: true, contentPadding: EdgeInsets.zero, title: Text('${widget.b} concede${widget.b.contains(' & ') ? '' : 's'}'), value: 1),
            ],
          ),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      FilledButton(onPressed: _hole == null || _side == null ? null : () => popDialog(context, (hole: _hole!, side: _side!)), child: const Text('Concede')),
    ],
  );
}
