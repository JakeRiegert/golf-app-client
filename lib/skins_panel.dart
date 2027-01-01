import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'rounds_section.dart' show playerNameOf;
import 'side_score_model.dart' show sideFormatOn;
import 'skins_model.dart';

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

class SkinsSetupDialog extends StatefulWidget {
  const SkinsSetupDialog({super.key, required this.current, required this.entryCents, required this.roundNet, this.forEvent = false, this.eventMode = 'same'});

  final Map<String, dynamic> current;
  final int? entryCents;
  final bool roundNet;
  // True when this sets skins for the whole event ("same setup every round?") instead of one round.
  final bool forEvent;
  final String eventMode;

  @override
  State<SkinsSetupDialog> createState() => SkinsSetupDialogState();
}

class SkinsSetupDialogState extends State<SkinsSetupDialog> {
  late final bool _wasOn = widget.current['enabled'] == true;
  late String _mode = widget.eventMode;
  late bool _onRound = true;
  bool get _on => widget.forEvent ? _mode == 'same' : _onRound;
  late bool _everyone = widget.current['participation'] == 'everyone';
  late bool _unansweredIn = _wasOn && widget.current['unanswered'] == 'in';
  late bool _net = _wasOn ? widget.current['scoring'] == 'net' : widget.roundNet;
  late bool _grossBreaks = _wasOn && widget.current['grossBreaksTie'] == true;
  late bool _carry = _wasOn && widget.current['carryOver'] == true;
  late bool _understood = _wasOn && !_everyone;
  late final _entry = TextEditingController(text: widget.entryCents == null ? '' : money(widget.entryCents).substring(1));

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  Widget _choice(String a, String b, bool second, ValueChanged<bool> onChanged) => SegmentedButton<bool>(
        showSelectedIcon: true,
        segments: [ButtonSegment(value: false, label: Text(a)), ButtonSegment(value: true, label: Text(b))],
        selected: {second},
        onSelectionChanged: (v) => onChanged(v.first),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = parseEntry(_entry.text);
    final ready = !_on || (entry != null && (_everyone || _understood));
    return AlertDialog(
      title: Text(widget.forEvent ? 'Skins for the whole event' : 'Skins for this round'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Skins are played round by round. Each round has its own pot, made of that round\'s entries, split among the skins won that round. '
              'If you sit a round out, you do not pay for it. All the money is settled once, at the end of the event.',
            ),
            if (widget.forEvent) ...[
              const SizedBox(height: 8),
              Text('Want to set up skins? Same setup every round?', style: theme.textTheme.labelLarge),
              RadioGroup<String>(
                groupValue: _mode,
                onChanged: (v) => setState(() => _mode = v ?? _mode),
                child: const Column(
                  children: [
                    RadioListTile<String>(contentPadding: EdgeInsets.zero, dense: true, value: 'same', title: Text('Yes, the same setup every round')),
                    RadioListTile<String>(contentPadding: EdgeInsets.zero, dense: true, value: 'each', title: Text('Yes, but I will set up each round myself')),
                    RadioListTile<String>(contentPadding: EdgeInsets.zero, dense: true, value: 'none', title: Text('No skins')),
                  ],
                ),
              ),
              if (_mode == 'same')
                const Text(
                  'It applies to every round that has not started, and to rounds you add later. The entry is still paid per round. '
                  'It replaces any skins setup already on those rounds, and clears players\' answers if the terms change.',
                ),
              if (_mode != 'same') const Text('This changes no round that is already set up. Use "Change skins" on a round for that.'),
            ] else
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Skins on'),
                value: _onRound,
                onChanged: (v) => setState(() => _onRound = v),
              ),
            if (_on) ...[
              Text('How players get in', style: theme.textTheme.labelLarge),
              _choice('Players choose', 'Everyone is in', _everyone, (v) => setState(() => _everyone = v)),
              if (!_everyone) ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('I understand: players must answer in or out before play starts, and nobody can change after.'),
                  value: _understood,
                  onChanged: (v) => setState(() => _understood = v == true),
                ),
                Text('If someone has not answered when play starts, they are:', style: theme.textTheme.labelLarge),
                _choice('OUT', 'IN', _unansweredIn, (v) => setState(() => _unansweredIn = v)),
                Text(_unansweredIn
                    ? 'Anyone who does not answer will be entered in skins and will owe the entry.'
                    : 'Anyone who does not answer will be left out of skins.'),
              ],
              TextField(
                controller: _entry,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Entry per player', prefixText: '\$'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              _choice('Gross', 'Net', _net, (v) => setState(() => _net = v)),
              const SizedBox(height: 8),
              Text('Ties', style: theme.textTheme.labelLarge),
              if (_net)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Low gross breaks a net tie'),
                  subtitle: const Text('If players tie on the net score, the lowest gross score among them wins the hole.'),
                  value: _grossBreaks,
                  onChanged: (v) => setState(() => _grossBreaks = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Carry over if still tied'),
                subtitle: const Text('A hole nobody wins adds its skin to the next hole. A carry still running after the last hole is dead.'),
                value: _carry,
                onChanged: (v) => setState(() => _carry = v),
              ),
              if (!_grossBreaks && !_carry) Text('With ${_net ? 'both off' : 'carry off'}, a tied hole is washed out and nobody gets it.'),
              const SizedBox(height: 8),
              if (_net) const Text('Anyone with no handicap plays with no strokes.'),
              if (!_net) const Text('If players use different tees, the shorter tees have an advantage in a gross game.'),
              const SizedBox(height: 8),
              Text(
                termsLine(
                  everyone: _everyone,
                  unansweredIn: _unansweredIn,
                  net: _net,
                  grossBreaksTie: _grossBreaks,
                  carryOver: _carry,
                  entryCents: entry == null ? null : (entry * 100).round(),
                ),
                style: theme.textTheme.labelLarge,
              ),
              if (_wasOn) const Text('Changing the entry, net or gross, how ties are settled, or how players get in clears everyone\'s answer.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ready
              ? null
              : () => popDialog(context, <String, Object?>{
                    if (widget.forEvent) 'mode': _mode else 'enabled': _on,
                    if (_on) ...{
                      'participation': _everyone ? 'everyone' : 'choose',
                      'unanswered': _unansweredIn ? 'in' : 'out',
                      'scoring': _net ? 'net' : 'gross',
                      'grossBreaksTie': _net && _grossBreaks,
                      'carryOver': _carry,
                      'entry': entry,
                      'acknowledged': _understood,
                    },
                  }),
          child: const Text('Submit'),
        ),
      ],
    );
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
