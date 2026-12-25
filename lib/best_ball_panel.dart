import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'best_ball_model.dart';
import 'dialog_utils.dart';
import 'rounds_section.dart' show playerNameOf;
import 'skins_panel.dart' show sendCall;

// Best ball between sides (debug harness, throwaway UI). The server works out every score and place
// (functions/src/bestBallRules.ts); these widgets only read its documents and send the setup.

String _sideName(List<String> names) => names.join(' & ');

/// A round's best ball board: gross or net, side by side. Shows nothing when the round does not play best ball.
class RoundBestBallPanel extends StatefulWidget {
  const RoundBestBallPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.myId});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String myId;

  @override
  State<RoundBestBallPanel> createState() => _RoundBestBallPanelState();
}

class _RoundBestBallPanelState extends State<RoundBestBallPanel> {
  bool _net = true;

  @override
  Widget build(BuildContext context) {
    final setup = bestBallSetupOf(widget.round);
    if (setup == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId).collection('standings').doc('bestBall').snapshots(),
      builder: (context, snapshot) {
        final standings = snapshot.data?.data();
        final entries = bestBallOrdered(bestBallEntries(standings), net: _net);
        final ids = {for (final e in entries) ...e.playerIds};
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Best ball', style: theme.textTheme.titleLarge),
              Text(bestBallLine(setup), style: theme.textTheme.bodySmall),
              Text(bestBallStatus(standings), style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: false, label: Text('Gross')), ButtonSegment(value: true, label: Text('Net'))],
                selected: {_net},
                onSelectionChanged: (v) => setState(() => _net = v.first),
              ),
              const SizedBox(height: 8),
              if (entries.isEmpty)
                const Text('No sides yet. The organizer sets them on each group (Set sides).')
              else
                FutureBuilder<List<String>>(
                  future: Future.wait([for (final id in ids) playerNameOf(id)]),
                  builder: (context, names) {
                    final list = names.data;
                    if (list == null) return const LinearProgressIndicator();
                    final byId = {for (var i = 0; i < ids.length; i++) ids.elementAt(i): list[i]};
                    final scratch = bestBallScratch(standings);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columnSpacing: 14,
                            horizontalMargin: 8,
                            headingRowHeight: 36,
                            dataRowMinHeight: 34,
                            dataRowMaxHeight: 38,
                            columns: const [DataColumn(label: Text('Pos')), DataColumn(label: Text('Side')), DataColumn(label: Text('Score')), DataColumn(label: Text('Thru'))],
                            rows: [
                              for (final e in entries)
                                DataRow(
                                  color: e.playerIds.contains(widget.myId) ? WidgetStatePropertyAll(theme.colorScheme.primaryContainer.withValues(alpha: 0.4)) : null,
                                  cells: [
                                    DataCell(Text(bestBallPos(e, net: _net))),
                                    DataCell(Text(_sideName([for (final id in e.playerIds) byId[id] ?? '...']))),
                                    DataCell(Text(bestBallScore(e, net: _net), style: const TextStyle(fontWeight: FontWeight.bold))),
                                    DataCell(Text(e.thru == 0 ? '-' : '${e.thru}')),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (_net && scratch.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('No handicap, played as scratch: ${scratch.map((id) => byId[id] ?? '...').join(', ')}.', style: theme.textTheme.bodySmall),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The organizer's setup box on a round card: best ball on or off, how many balls count, the handicap allowance, and the tie-break.
class BestBallSettingsPanel extends StatefulWidget {
  const BestBallSettingsPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.canEdit});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final bool canEdit;

  @override
  State<BestBallSettingsPanel> createState() => _BestBallSettingsPanelState();
}

class _BestBallSettingsPanelState extends State<BestBallSettingsPanel> {
  bool _busy = false;

  Future<void> _setUp() async {
    final setup = bestBallSetupOf(widget.round);
    final choice = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _SetupDialog(setup: setup, tiebreak: (widget.round['scoring'] as Map?)?['tiebreak']),
    );
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final off = choice['off'] == true;
      await sendCall(context, 'updateRound', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'formats': formatsWith(widget.round, 'bestBall', off ? null : {'count': choice['count'], 'allowancePercent': choice['allowancePercent']}),
        if (!off) 'scoring': {'tiebreak': choice['tiebreak'] == 'none' ? null : choice['tiebreak']},
      }, done: off ? 'Best ball is off.' : 'Best ball saved.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setup = bestBallSetupOf(widget.round);
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    final editable = widget.canEdit && (status == 'scheduled' || status == 'live');
    if (setup == null && !editable) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Best ball', style: theme.textTheme.titleSmall),
        Text(setup == null ? 'Best ball is off.' : '${bestBallLine(setup)} ${tiebreakLine((widget.round['scoring'] as Map?)?['tiebreak'])}', style: theme.textTheme.bodySmall),
        if (editable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _setUp,
              icon: const Icon(Icons.group_work_outlined),
              label: Text(setup == null ? 'Set up best ball' : 'Change best ball'),
            ),
          ),
      ],
    );
  }
}

class _SetupDialog extends StatefulWidget {
  const _SetupDialog({required this.setup, required this.tiebreak});

  final BestBallSetup? setup;
  final Object? tiebreak;

  @override
  State<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends State<_SetupDialog> {
  late int _count = widget.setup?.count ?? 1;
  late final TextEditingController _allowance = TextEditingController(text: '${widget.setup?.allowancePercent ?? 85}');
  late String _tiebreak = widget.tiebreak is String ? widget.tiebreak as String : (widget.setup == null ? 'hardestHoles' : 'none');
  String? _error;

  @override
  void dispose() {
    _allowance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Best ball'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Sides of 2 to 4 players in a group, each playing their own ball. Set the sides on each group.'),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            initialValue: _count,
            decoration: const InputDecoration(labelText: 'Balls that count on each hole'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('Best 1 (classic best ball)')),
              DropdownMenuItem(value: 2, child: Text('Best 2')),
              DropdownMenuItem(value: 3, child: Text('Best 3')),
            ],
            onChanged: (v) => setState(() => _count = v ?? 1),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _allowance,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Handicap allowance, % (USGA recommends 85)'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _tiebreak,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tie-break'),
            items: [for (final e in tiebreakChoices.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _tiebreak = v ?? 'none'),
          ),
          const SizedBox(height: 8),
          const Text('A player with no handicap plays as scratch (0).'),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      if (widget.setup != null) TextButton(onPressed: () => popDialog(context, <String, Object?>{'off': true}), child: const Text('Turn off')),
      FilledButton(
        onPressed: () {
          final pct = int.tryParse(_allowance.text.trim());
          if (pct == null || pct < 0 || pct > 100) {
            setState(() => _error = 'The allowance is a whole number from 0 to 100.');
            return;
          }
          popDialog(context, <String, Object?>{'count': _count, 'allowancePercent': pct, 'tiebreak': _tiebreak});
        },
        child: const Text('Save'),
      ),
    ],
  );
}

/// The sides inside one group, and the organizer's button to change them.
class GroupSides extends StatelessWidget {
  const GroupSides({super.key, required this.playerIds, required this.sides, required this.onEdit});

  final List<String> playerIds;
  final Object? sides;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final list = [for (final s in (sides as List?) ?? const []) Map<String, dynamic>.from(s as Map)];
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final id in playerIds) playerNameOf(id)]),
      builder: (context, snapshot) {
        final names = snapshot.data;
        String name(String id) {
          final i = playerIds.indexOf(id);
          return names == null || i < 0 ? '...' : names[i];
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (list.isEmpty)
              Text('No sides set in this group.', style: Theme.of(context).textTheme.bodySmall)
            else
              for (var i = 0; i < list.length; i++) Text('Side ${i + 1}: ${_sideName([for (final id in list[i]['playerIds'] as List) name('$id')])}'),
            if (onEdit != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: onEdit, icon: const Icon(Icons.group_work_outlined), label: Text(list.isEmpty ? 'Set sides' : 'Change sides')),
              ),
          ],
        );
      },
    );
  }
}

/// Pick each player's side inside a group: pairs in order in one tap, or by hand. Hands back the `teamSides` list.
class SidesDialog extends StatefulWidget {
  const SidesDialog({super.key, required this.playerIds, required this.names, required this.existing});

  final List<String> playerIds;
  final List<String> names;
  final List<Map<String, dynamic>> existing;

  @override
  State<SidesDialog> createState() => _SidesDialogState();
}

class _SidesDialogState extends State<SidesDialog> {
  // player id -> side number (0-based), or absent for a player who is not on a side.
  final Map<String, int> _slot = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    for (var s = 0; s < widget.existing.length; s++) {
      for (final id in widget.existing[s]['playerIds'] as List) {
        _slot['$id'] = s;
      }
    }
  }

  int get _slots => ((widget.playerIds.length + 1) ~/ 2).clamp(1, 4);

  void _pairs() {
    _slot.clear();
    final ids = widget.playerIds;
    // Pairs in order; a leftover player joins the last pair (a side of three).
    final pairs = ids.length ~/ 2;
    if (pairs == 0) return;
    for (var i = 0; i < ids.length; i++) {
      _slot[ids[i]] = (i ~/ 2).clamp(0, pairs - 1);
    }
    setState(() => _error = null);
  }

  List<Map<String, Object?>>? _result() {
    final out = <Map<String, Object?>>[];
    for (var s = 0; s < _slots; s++) {
      final ids = [for (final id in widget.playerIds) if (_slot[id] == s) id];
      if (ids.isEmpty) continue;
      if (ids.length < 2 || ids.length > 4) {
        setState(() => _error = 'Side ${s + 1} needs 2 to 4 players.');
        return null;
      }
      final known = widget.existing.where((e) => (e['playerIds'] as List).toSet().containsAll(ids) && (e['playerIds'] as List).length == ids.length);
      out.add({if (known.isNotEmpty) 'id': known.first['id'], 'playerIds': ids});
    }
    return out;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Sides in this group'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Pick each player\'s side. A side is 2 to 4 players who play as one.'),
          Wrap(
            spacing: 8,
            children: [
              TextButton(onPressed: _pairs, child: const Text('Pairs in order')),
              TextButton(onPressed: () => setState(_slot.clear), child: const Text('No sides')),
            ],
          ),
          for (var i = 0; i < widget.playerIds.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DropdownButtonFormField<int?>(
                initialValue: _slot[widget.playerIds[i]],
                key: ValueKey('${widget.playerIds[i]}|${_slot[widget.playerIds[i]]}'),
                decoration: InputDecoration(labelText: widget.names[i], isDense: true),
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('Not on a side')),
                  for (var s = 0; s < _slots; s++) DropdownMenuItem<int?>(value: s, child: Text('Side ${s + 1}')),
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
        child: const Text('Save sides'),
      ),
    ],
  );
}
