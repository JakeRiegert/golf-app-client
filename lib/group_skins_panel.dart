import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'rounds_section.dart' show playerNameOf;
import 'skins_model.dart';
import 'skins_panel.dart' show sendCall;

// A playing group's own skins game (debug harness, throwaway UI): setup, in or out, and the results. The server decides
// everything (functions/src/groupSkins.ts); this only reads its documents and calls it. Everything about a group game is
// for the roster and the organizers, so a spectator never gets this far.

const _lockWarning =
    "Group skins lock when your group's first score is entered. You cannot opt in or out afterwards. It needs two players in.";

class GroupSkinsPanel extends StatefulWidget {
  const GroupSkinsPanel({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.groupId,
    required this.round,
    required this.playerIds,
    required this.uid,
    required this.canEdit,
  });

  final String tournamentId;
  final String roundId;
  final String groupId;
  final Map<String, dynamic> round;
  final List<String> playerIds;
  final String uid;
  final bool canEdit;

  @override
  State<GroupSkinsPanel> createState() => _GroupSkinsPanelState();
}

class _GroupSkinsPanelState extends State<GroupSkinsPanel> {
  late final DocumentReference<Map<String, dynamic>> _round = FirebaseFirestore
      .instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds')
      .doc(widget.roundId);
  late final _game = _round
      .collection('groupSkins')
      .doc(widget.groupId)
      .snapshots();
  late final _entries = _round
      .collection('groupSkins')
      .doc(widget.groupId)
      .collection('entries')
      .snapshots();
  late final _results = _round
      .collection('groupSkinsResults')
      .doc(widget.groupId)
      .snapshots();

  // The group's cards, read only while there is no game yet (a game's own lock says when the group started).
  late final _cards = _round
      .collection('cards')
      .where(FieldPath.documentId, whereIn: widget.playerIds)
      .snapshots();

  bool _busy = false;
  final Map<String, String> _names = {};

  Map<String, Object?> get _ids => {
    'tournamentId': widget.tournamentId,
    'roundId': widget.roundId,
    'groupId': widget.groupId,
  };
  String _name(String id) => id == widget.uid ? 'You' : (_names[id] ?? '...');
  bool get _member => widget.playerIds.contains(widget.uid);

  void _loadNames(Iterable<String> ids) {
    for (final id in ids.where((id) => !_names.containsKey(id)).toList()) {
      _names[id] = '...';
      playerNameOf(id).then((name) {
        if (mounted) setState(() => _names[id] = name);
      });
    }
  }

  Future<void> _do(Future<bool> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    _loadNames(widget.playerIds);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _game,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        final game = snapshot.data!.data();
        final open = status == 'scheduled' || status == 'live';
        if (game == null) {
          if (!open || widget.playerIds.isEmpty) return const SizedBox.shrink();
          // Once the group has a score its skins can no longer be set up (the server refuses), so the button goes.
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _cards,
            builder: (context, cards) {
              if (!cards.hasData || groupHasScores(cards.data!.docs.map((d) => d.data()))) return const SizedBox.shrink();
              return Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => _setUp(null),
                  icon: const Icon(Icons.attach_money),
                  label: const Text('Set up group skins'),
                ),
              );
            },
          );
        }
        final theme = Theme.of(context);
        final cents = (game['entryCents'] as num?)?.toInt();
        final locked = game['lockAtMs'] != null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Group skins', style: theme.textTheme.titleSmall),
            Text(
              groupTermsLine(
                net: game['scoring'] == 'net',
                entryCents: cents,
                grossBreaksTie: game['grossBreaksTie'] == true,
                carryOver: game['carryOver'] == true,
              ),
              style: theme.textTheme.bodySmall,
            ),
            if (locked)
              _resultsView(context)
            else if (open)
              _before(context, game, cents)
            else
              const Text('This group never started, so there was no game.'),
          ],
        );
      },
    );
  }

  // Before the group tees off: answering, who has answered, and changing the terms.
  Widget _before(BuildContext context, Map<String, dynamic> game, int? cents) {
    final theme = Theme.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _entries,
      builder: (context, entries) {
        final answers = {
          for (final d
              in entries.data?.docs ??
                  const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            d.id: d.data(),
        };
        final mine = answers[widget.uid];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_member) ...[
              const SizedBox(height: 4),
              Text(
                mine == null
                    ? 'Group skins: in or out?'
                    : 'You are ${mine['in'] == true ? 'IN' : 'OUT'}.',
                style: theme.textTheme.bodyLarge,
              ),
              Text(_lockWarning, style: theme.textTheme.bodySmall),
              if (mine?['byAdmin'] == true)
                Text(
                  'The organizer answered for you. Ask them to change it.',
                  style: theme.textTheme.bodySmall,
                )
              else
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : () => _answer(true),
                      child: const Text("I'm in"),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _answer(false),
                      child: const Text("I'm out"),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 4),
            Text(
              'Answered ${widget.playerIds.where(answers.containsKey).length} of ${widget.playerIds.length}',
              style: theme.textTheme.labelLarge,
            ),
            for (final id in widget.playerIds)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_name(id)}: ${answers[id] == null ? 'no answer' : '${answers[id]!['in'] == true ? 'in' : 'out'}${answers[id]!['byAdmin'] == true ? ' (set by the organizer)' : ''}'}',
                    ),
                  ),
                  if (widget.canEdit && id != widget.uid) ...[
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _answer(true, playerId: id),
                      child: const Text('In'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _answer(false, playerId: id),
                      child: const Text('Out'),
                    ),
                  ],
                ],
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : () => _setUp(game),
                icon: const Icon(Icons.tune),
                label: const Text('Change group skins'),
              ),
            ),
          ],
        );
      },
    );
  }

  // Once the group has teed off: who won each hole and the money.
  Widget _resultsView(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _results,
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (data == null) {
          return const Text('Entries are locked. Results appear with the next scores.');
        }
        if (data['status'] == 'calledOff') {
          return Text(
            'Called off: fewer than two players were in, so nobody owes anything.',
            style: theme.textTheme.bodyLarge,
          );
        }
        final holes = [
          for (final h in (data['holes'] as List?) ?? const [])
            Map<String, dynamic>.from(h as Map),
        ];
        final balances = Map<String, dynamic>.from(
          (data['balances'] as Map?) ?? const {},
        );
        final ids = balances.keys.toList()
          ..sort(
            (a, b) => ((balances[b] as Map)['net'] as num).compareTo(
              (balances[a] as Map)['net'] as num,
            ),
          );
        _loadNames({
          for (final h in holes) ...[
            for (final id in (h['leaders'] as List?) ?? const []) '$id',
          ],
          ...ids,
        });
        final total = (data['totalSkins'] as num?)?.toInt() ?? 0;
        final perSkin = (data['perSkinCents'] as num?)?.toInt() ?? 0;
        final status = switch (data['status']) {
          'final' => 'final',
          'cancelled' => 'cancelled, entries returned',
          _ => 'so far',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 4),
            Text(
              '$total ${total == 1 ? 'skin' : 'skins'} won · $status',
              style: theme.textTheme.bodyLarge,
            ),
            for (final hole in holes)
              Text(holeLine(hole, _name), style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Text(
              'Pot ${money(data['potCents'] as num?)}${perSkin > 0 ? ' · ${money(perSkin)} a skin' : ''}',
              style: theme.textTheme.labelLarge,
            ),
            for (final id in ids)
              Text(
                '${_name(id)}: ${money((balances[id] as Map)['net'] as num?, signed: true)}',
              ),
          ],
        );
      },
    );
  }

  Future<void> _answer(bool value, {String? playerId}) => _do(
    () => sendCall(context, 'setGroupSkinsEntry', {
      ..._ids,
      'in': value,
      'playerId': ?playerId,
    }, done: value ? 'In.' : 'Out.'),
  );

  Future<void> _setUp(Map<String, dynamic>? game) async {
    final field = Map<String, dynamic>.from(
      (widget.round['skins'] as Map?) ?? const {},
    );
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => GroupSkinsDialog(
        current: game,
        // A new game starts from the field's terms when there are any, so the group sees the usual ones first.
        start: field['enabled'] == true
            ? field
            : {
                'scoring':
                    (widget.round['scoring'] as Map?)?['handicapMode'] ==
                        'gross'
                    ? 'gross'
                    : 'net',
              },
      ),
    );
    if (values == null || !mounted) return;
    await _do(
      () => sendCall(
        context,
        'setGroupSkins',
        {..._ids, ...values},
        done: values['enabled'] == false
            ? 'Group skins turned off.'
            : 'Group skins saved.',
      ),
    );
  }
}

class GroupSkinsDialog extends StatefulWidget {
  const GroupSkinsDialog({
    super.key,
    required this.current,
    required this.start,
  });

  // The game as it stands, or null when the group has none yet.
  final Map<String, dynamic>? current;
  // Where a new game starts: the field's net or gross and tie switches.
  final Map<String, dynamic> start;

  @override
  State<GroupSkinsDialog> createState() => _GroupSkinsDialogState();
}

class _GroupSkinsDialogState extends State<GroupSkinsDialog> {
  late final Map<String, dynamic> _from = widget.current ?? widget.start;
  late bool _on = true;
  late bool _net = _from['scoring'] != 'gross';
  late bool _grossBreaks = _from['grossBreaksTie'] == true;
  late bool _carry = _from['carryOver'] == true;
  late final _entry = TextEditingController(
    text: widget.current?['entryCents'] == null
        ? ''
        : money(widget.current!['entryCents'] as num).substring(1),
  );

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = parseEntry(_entry.text);
    final ready = !_on || entry != null;
    return AlertDialog(
      title: const Text('Skins for your group'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'A skins game just for your group, on top of any skins for the whole field. Anyone in the group can set it up. '
              'Each player says in or out before the group tees off, it needs two players in, and the money is settled with everything else at the end of the event.',
            ),
            if (widget.current != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Group skins on'),
                value: _on,
                onChanged: (v) => setState(() => _on = v),
              ),
            if (_on) ...[
              TextField(
                controller: _entry,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Entry per player',
                  prefixText: '\$',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: true,
                segments: const [
                  ButtonSegment(value: false, label: Text('Gross')),
                  ButtonSegment(value: true, label: Text('Net')),
                ],
                selected: {_net},
                onSelectionChanged: (v) => setState(() => _net = v.first),
              ),
              const SizedBox(height: 8),
              Text('Ties', style: theme.textTheme.labelLarge),
              if (_net)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Low gross breaks a net tie'),
                  subtitle: const Text(
                    'If players tie on the net score, the lowest gross score among them wins the hole.',
                  ),
                  value: _grossBreaks,
                  onChanged: (v) => setState(() => _grossBreaks = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Carry over if still tied'),
                subtitle: const Text(
                  'A hole nobody wins adds its skin to the next hole. A carry still running after the last hole is dead.',
                ),
                value: _carry,
                onChanged: (v) => setState(() => _carry = v),
              ),
              if (!_grossBreaks && !_carry)
                Text(
                  'With ${_net ? 'both off' : 'carry off'}, a tied hole is washed out and nobody gets it.',
                ),
              const SizedBox(height: 8),
              if (_net)
                const Text('Anyone with no handicap plays with no strokes.'),
              const SizedBox(height: 8),
              Text(
                groupTermsLine(
                  net: _net,
                  grossBreaksTie: _grossBreaks,
                  carryOver: _carry,
                  entryCents: entry == null ? null : (entry * 100).round(),
                ),
                style: theme.textTheme.labelLarge,
              ),
              if (widget.current != null)
                const Text(
                  "Changing the entry, net or gross, or how ties are settled clears everyone's answer.",
                ),
              if (widget.current == null)
                const Text(
                  'Saving puts you in. The others answer for themselves.',
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => popDialog(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: !ready
              ? null
              : () => popDialog(context, <String, Object?>{
                  'enabled': _on,
                  if (_on) ...{
                    'scoring': _net ? 'net' : 'gross',
                    'grossBreaksTie': _net && _grossBreaks,
                    'carryOver': _carry,
                    'entry': entry,
                  },
                }),
          child: const Text('Submit'),
        ),
      ],
    );
  }
}
