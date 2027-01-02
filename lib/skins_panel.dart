import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'rounds_section.dart' show playerNameOf;
import 'side_score_model.dart' show sideFormatOn;
import 'skins_model.dart';

// The setup walk-through lives with the other setup screens; it is re-exported so existing imports keep working.
import 'setup/skins_setup_flow.dart';
export 'setup/skins_setup_flow.dart' show SkinsSetupDialog;

// Field skins on a round (debug harness, throwaway UI): setup, in or out, the Start screen and the results. The server
// decides everything (functions/src/skins.ts); this only reads its documents and calls it. A spectator sees who won
// each hole and nothing about money, because the rules refuse them the rest.

const _lockWarning = 'Skins entries lock when the round starts. You cannot opt in or out afterwards.';

final _functions = FirebaseFunctions.instanceFor(region: 'us-central1');

Future<bool> sendCall(BuildContext context, String name, Map<String, Object?> data, {String? done}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final errorColor = Theme.of(context).colorScheme.error;
  try {
    await _functions.httpsCallable(name).call(data);
    if (done != null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    }
    return true;
  } on FirebaseFunctionsException catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(friendlyError(e)), backgroundColor: errorColor, duration: const Duration(seconds: 6)));
    return false;
  }
}

class SkinsPanel extends StatefulWidget {
  const SkinsPanel({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.round,
    required this.uid,
    required this.canEdit,
    this.spectator = false,
    this.otherOpenRounds = 0,
  });

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool canEdit;
  final bool spectator;
  // Other rounds that have not started and where players choose: the "same answer for every round" tick covers them.
  final int otherOpenRounds;

  @override
  State<SkinsPanel> createState() => _SkinsPanelState();
}

class _SkinsPanelState extends State<SkinsPanel> {
  late final DocumentReference<Map<String, dynamic>> _tournament =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId);
  late final DocumentReference<Map<String, dynamic>> _round = _tournament.collection('rounds').doc(widget.roundId);

  late final _config = _round.collection('private').doc('skins').snapshots();
  late final _entries = _round.collection('skinsEntries').snapshots();
  late final _field = _round.collection('skins').doc('field').snapshots();
  late final _money = _round.collection('skins').doc('fieldMoney').snapshots();
  late final _roster = _tournament.collection('players').snapshots();
  late final _groups = _round.collection('groups').snapshots();

  bool _busy = false;
  bool _sameForAll = true;
  final Map<String, String> _names = {};

  Map<String, Object?> get _ids => {'tournamentId': widget.tournamentId, 'roundId': widget.roundId};
  Map<String, dynamic> get _skins => Map<String, dynamic>.from((widget.round['skins'] as Map?) ?? const {});
  String _name(String id) => id == widget.uid ? 'You' : (_names[id] ?? '...');

  void _loadNames(Iterable<String> ids) {
    final missing = ids.where((id) => !_names.containsKey(id)).toList();
    if (missing.isEmpty) return;
    for (final id in missing) {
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
    final enabled = _skins['enabled'] == true;
    if (!enabled) {
      // A scramble or alternate shot round has no individual scores, so there is nothing to offer skins on.
      if (!widget.canEdit || status != 'scheduled' || sideFormatOn(widget.round)) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _busy ? null : () => _setUp(null),
          icon: const Icon(Icons.attach_money),
          label: const Text('Set up skins'),
        ),
      );
    }
    if (widget.spectator) return _results(context, status, null);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _config,
      builder: (context, config) {
        final entryCents = (config.data?.data()?['entryCents'] as num?)?.toInt();
        final theme = Theme.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Skins', style: theme.textTheme.titleSmall),
            Text(
              termsLine(
                grossBreaksTie: _skins['grossBreaksTie'] == true,
                carryOver: _skins['carryOver'] == true,
                everyone: _skins['participation'] == 'everyone',
                unansweredIn: _skins['unanswered'] == 'in',
                net: _skins['scoring'] == 'net',
                entryCents: entryCents,
              ),
              style: theme.textTheme.bodySmall,
            ),
            if (status == 'scheduled') _before(context, entryCents) else _results(context, status, entryCents),
          ],
        );
      },
    );
  }

  // Before the round: answering, the organizer's list, and the Start screen.
  Widget _before(BuildContext context, int? entryCents) {
    final theme = Theme.of(context);
    final everyone = _skins['participation'] == 'everyone';
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _roster,
      builder: (context, roster) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _groups,
        builder: (context, groups) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _entries,
          builder: (context, entries) {
            final players = {
              for (final d in roster.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                if (d.data()['withdrawn'] != true) d.id: d.data(),
            };
            final grouped = {for (final g in groups.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) ...List<String>.from(g.data()['playerIds'] as List)};
            // Who the server asks at the start: everyone in a group, or the whole roster when there are no groups.
            final field = [for (final id in players.keys) if (grouped.isEmpty || grouped.contains(id)) id];
            final answers = {for (final d in entries.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
            _loadNames(field);
            final mine = answers[widget.uid];
            final net = _skins['scoring'] == 'net';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!everyone && players.containsKey(widget.uid)) ...[
                  const SizedBox(height: 8),
                  Text(mine == null ? 'Skins: in or out?' : 'You are ${mine['in'] == true ? 'IN' : 'OUT'}.', style: theme.textTheme.bodyLarge),
                  Text(_lockWarning, style: theme.textTheme.bodySmall),
                  if (net && players[widget.uid]?['handicap'] == null)
                    Text('You have no handicap, so you play these skins with no strokes.', style: TextStyle(color: theme.colorScheme.error)),
                  if (mine?['byAdmin'] == true)
                    Text('The organizer answered for you. Ask them to change it.', style: theme.textTheme.bodySmall)
                  else
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(onPressed: _busy ? null : () => _answer(true), child: const Text("I'm in")),
                        OutlinedButton(onPressed: _busy ? null : () => _answer(false), child: const Text("I'm out")),
                      ],
                    ),
                  if (mine?['byAdmin'] != true && widget.otherOpenRounds > 0)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(sameAnswerLine(widget.otherOpenRounds), style: theme.textTheme.bodySmall),
                      value: _sameForAll,
                      onChanged: (v) => setState(() => _sameForAll = v == true),
                    ),
                ],
                if (widget.canEdit) ...[
                  const SizedBox(height: 8),
                  if (!everyone) ...[
                    Text('Answered ${field.where(answers.containsKey).length} of ${field.length}', style: theme.textTheme.labelLarge),
                    for (final id in field)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_name(id)}: ${answers[id] == null ? 'no answer' : '${answers[id]!['in'] == true ? 'in' : 'out'}${answers[id]!['byAdmin'] == true ? ' (set by the organizer)' : ''}'}',
                            ),
                          ),
                          if (id != widget.uid) ...[
                            TextButton(onPressed: _busy ? null : () => _answer(true, playerId: id), child: const Text('In')),
                            TextButton(onPressed: _busy ? null : () => _answer(false, playerId: id), child: const Text('Out')),
                          ],
                        ],
                      ),
                  ],
                  Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: _busy ? null : () => _setUp(entryCents),
                        icon: const Icon(Icons.tune),
                        label: const Text('Change skins'),
                      ),
                      FilledButton.icon(
                        onPressed: _busy || field.isEmpty
                            ? null
                            : () => _start(
                                  unanswered: everyone ? const [] : [for (final id in field) if (!answers.containsKey(id)) id],
                                  handicaps: {for (final id in field) id: players[id]?['handicap'] as num?},
                                ),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Start round'),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  // Once play starts: who won each hole, and (for the roster) the money.
  Widget _results(BuildContext context, String status, int? entryCents) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _field,
      builder: (context, snapshot) {
        final field = snapshot.data?.data();
        if (field == null) {
          return Text(widget.spectator ? 'Skins: nothing to show yet.' : 'Entries are locked. Results appear with the first scores.');
        }
        final holes = [for (final h in (field['holes'] as List?) ?? const []) Map<String, dynamic>.from(h as Map)];
        _loadNames({for (final h in holes) ...[for (final id in (h['leaders'] as List?) ?? const []) '$id']});
        final total = (field['totalSkins'] as num?)?.toInt() ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 4),
            if (widget.spectator) Text('Skins (${field['scoring']})', style: theme.textTheme.titleSmall),
            Text(
              '$total ${total == 1 ? 'skin' : 'skins'} won · ${switch (field['status']) { 'final' => 'final', 'cancelled' => 'cancelled, entries returned', _ => 'so far' }}',
              style: theme.textTheme.bodyLarge,
            ),
            for (final hole in holes) Text(holeLine(hole, _name), style: theme.textTheme.bodySmall),
            if (!widget.spectator) _balances(context),
          ],
        );
      },
    );
  }

  Widget _balances(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _money,
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (data == null) return const SizedBox.shrink();
        final balances = Map<String, dynamic>.from((data['balances'] as Map?) ?? const {});
        final ids = balances.keys.toList()..sort((a, b) => ((balances[b] as Map)['net'] as num).compareTo((balances[a] as Map)['net'] as num));
        _loadNames(ids);
        final perSkin = (data['perSkinCents'] as num?)?.toInt() ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Text('Pot ${money(data['potCents'] as num?)}${perSkin > 0 ? ' · ${money(perSkin)} a skin' : ''}', style: theme.textTheme.labelLarge),
            for (final id in ids) Text('${_name(id)}: ${money((balances[id] as Map)['net'] as num?, signed: true)}'),
          ],
        );
      },
    );
  }

  Future<void> _answer(bool value, {String? playerId}) => _do(
        () => sendCall(
          context,
          'setSkinsEntry',
          {..._ids, 'in': value, 'playerId': ?playerId, if (playerId == null && _sameForAll && widget.otherOpenRounds > 0) 'allRounds': true},
          done: playerId == null && _sameForAll && widget.otherOpenRounds > 0 ? (value ? 'In, for every round.' : 'Out, for every round.') : (value ? 'In.' : 'Out.'),
        ),
      );

  Future<void> _setUp(int? entryCents) async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => SkinsSetupDialog(current: _skins, entryCents: entryCents, roundNet: (widget.round['scoring'] as Map?)?['handicapMode'] != 'gross'),
    );
    if (values == null || !mounted) return;
    await _do(() => sendCall(context, 'setRoundSkins', {..._ids, ...values}, done: 'Skins saved.'));
  }

  Future<void> _start({required List<String> unanswered, required Map<String, num?> handicaps}) async {
    final answers = await showDialog<Map<String, bool>>(
      context: context,
      builder: (_) => _StartDialog(unanswered: unanswered, handicaps: handicaps, name: _name, defaultIn: _skins['unanswered'] == 'in'),
    );
    if (answers == null || !mounted) return;
    await _do(() => sendCall(context, 'startRound', {..._ids, if (answers.isNotEmpty) 'skinsAnswers': answers}, done: 'Round started. Skins are locked.'));
  }
}

class _StartDialog extends StatefulWidget {
  const _StartDialog({required this.unanswered, required this.handicaps, required this.name, required this.defaultIn});

  final List<String> unanswered;
  final Map<String, num?> handicaps;
  final String Function(String id) name;
  final bool defaultIn;

  @override
  State<_StartDialog> createState() => _StartDialogState();
}

class _StartDialogState extends State<_StartDialog> {
  late final Map<String, bool> _answers = {for (final id in widget.unanswered) id: widget.defaultIn};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Start the round?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Skins lock now. Nobody can opt in or out afterwards, and these handicaps are the ones used.'),
            if (widget.unanswered.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Not answered. Choose for them:', style: theme.textTheme.titleSmall),
              Wrap(
                children: [
                  TextButton(onPressed: () => setState(() => _answers.updateAll((_, _) => true)), child: const Text('All in')),
                  TextButton(onPressed: () => setState(() => _answers.updateAll((_, _) => false)), child: const Text('All out')),
                ],
              ),
              for (final id in widget.unanswered)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(widget.name(id)),
                  subtitle: Text(_answers[id]! ? 'IN' : 'OUT'),
                  value: _answers[id]!,
                  onChanged: (v) => setState(() => _answers[id] = v),
                ),
            ],
            const SizedBox(height: 8),
            Text('Handicaps', style: theme.textTheme.titleSmall),
            for (final e in widget.handicaps.entries) Text('${widget.name(e.key)}: ${e.value ?? 'none'}'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => popDialog(context, _answers), child: const Text('Start round')),
      ],
    );
  }
}
