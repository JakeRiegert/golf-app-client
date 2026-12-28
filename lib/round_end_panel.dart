import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'match_model.dart';
import 'match_panel.dart' show showMatchDecisionsDialog;
import 'rounds_section.dart' show playerNameOf;
import 'side_score_model.dart' show sideSetupOf, sideTitle;

// Ending a round and fixing it afterwards (debug harness, throwaway UI). Players get one button, Finish card; the
// organizer gets a panel under the leaderboard: which cards still need attention, mark them incomplete, End round,
// Cancel round, and (also after the end) correct a score or override a handicap. Every rule lives on the server.

FirebaseFunctions get _functions => FirebaseFunctions.instanceFor(region: 'us-central1');

Future<bool> _run(BuildContext context, String name, Map<String, Object?> data, {String? done}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final errorColor = Theme.of(context).colorScheme.error;
  try {
    await _functions.httpsCallable(name).call(data);
    if (done != null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done), backgroundColor: Colors.green.shade700));
    }
    return true;
  } on FirebaseFunctionsException catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(friendlyError(e)), backgroundColor: errorColor, duration: const Duration(seconds: 6)));
    return false;
  }
}

class FinishCardButton extends StatefulWidget {
  const FinishCardButton({super.key, required this.tournamentId, required this.roundId, required this.groupId, this.label = 'Finish card'});

  final String tournamentId;
  final String roundId;
  final String groupId;
  final String label;

  @override
  State<FinishCardButton> createState() => _FinishCardButtonState();
}

class _FinishCardButtonState extends State<FinishCardButton> {
  bool _busy = false;

  Future<void> _finish() async {
    setState(() => _busy = true);
    try {
      final result = await _functions.httpsCallable('finishCard').call({
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'groupId': widget.groupId,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      final message = data['complete'] == true
          ? 'Card finished. Every hole is in.'
          : 'Card finished with holes missing. The organizer has been told.';
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.green.shade700));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) showErrorMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _busy ? null : _finish,
    icon: const Icon(Icons.flag_outlined),
    label: Text(widget.label),
  );
}

class RoundEndPanel extends StatefulWidget {
  const RoundEndPanel({super.key, required this.tournamentId, required this.roundId, required this.round});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;

  @override
  State<RoundEndPanel> createState() => _RoundEndPanelState();
}

class _RoundEndPanelState extends State<RoundEndPanel> {
  bool _busy = false;

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds')
      .doc(widget.roundId)
      .collection('standings')
      .doc('strokePlay')
      .snapshots();

  Map<String, Object?> get _ids => {'tournamentId': widget.tournamentId, 'roundId': widget.roundId};

  Future<void> _do(Future<bool> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _ask(String title, String body, String action) async => await _askReason(title, body, action, withReason: false) != null;

  // A confirmation with an optional reason that everyone can see. Null when cancelled, else the reason ('' if none).
  Future<String?> _askReason(String title, String body, String action, {bool withReason = true}) {
    final reason = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(body),
            if (withReason) TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason (optional, everyone sees it)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => popDialog(context, reason.text.trim()), child: Text(action)),
        ],
      ),
    ).whenComplete(reason.dispose);
  }

  bool get _skins => (widget.round['skins'] as Map?)?['enabled'] == true;

  Future<void> _end() async {
    final skins = _skins ? ' Skins pay out on the holes every group played.' : '';
    if (!await _ask('End the round?', 'Players can no longer change scores. You can still correct anything, and everyone is told.$skins', 'End round') || !mounted) return;
    await _do(_endRound);
  }

  // Ends the round. If matches are unfinished the server refuses and lists them: the organizer decides each one, then it is
  // sent again with the decisions.
  Future<bool> _endRound([Map<String, String>? decisions]) async {
    try {
      await _functions.httpsCallable('endRound').call({..._ids, 'matchDecisions': ?decisions});
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: const Text('Round ended.'), backgroundColor: Colors.green.shade700));
      }
      return true;
    } on FirebaseFunctionsException catch (e) {
      final pending = decisions == null ? matchPendingFrom(e.details) : const <Map<String, dynamic>>[];
      if (pending.isNotEmpty && mounted) {
        final chosen = await showMatchDecisionsDialog(context, pending, three: matchSetupOf(widget.round).three);
        if (chosen == null || !mounted) return false;
        return _endRound(chosen);
      }
      if (mounted) showErrorMessage(context, friendlyError(e));
      return false;
    }
  }

  Future<void> _cancel() async {
    final skins = _skins ? ' Every skins entry is returned.' : '';
    final reason = await _askReason('Cancel the round?', 'Scores stay on record but do not count, and everyone is told.$skins', 'Cancel round');
    if (reason == null || !mounted) return;
    await _do(() => _run(context, 'cancelRound', {..._ids, if (reason.isNotEmpty) 'reason': reason}, done: 'Round cancelled.'));
  }

  Future<void> _markAll() async {
    final reason = await _askReason('Mark unfinished cards incomplete?', 'Each of these players is listed with their score so far and gets no final position. Everyone is told.', 'Mark incomplete');
    if (reason == null || !mounted) return;
    await _do(() => _run(context, 'markIncomplete', {..._ids, 'allMissing': true, if (reason.isNotEmpty) 'reason': reason}, done: 'Marked incomplete.'));
  }

  Future<void> _markOne(String playerId) async {
    final reason = await _askReason('Mark this card incomplete?', 'The player is listed with their score so far and gets no final position. Everyone is told.', 'Mark incomplete');
    if (reason == null || !mounted) return;
    await _do(() => _run(context, 'markIncomplete', {..._ids, 'playerId': playerId, if (reason.isNotEmpty) 'reason': reason}, done: 'Marked incomplete.'));
  }

  // On a scramble or alternate shot round a score belongs to a side, so the dialog says which side each player is on.
  Future<Map<String, List<String>>> _sidesOfPlayers() async {
    if (sideSetupOf(widget.round) == null) return const {};
    final groups = await FirebaseFirestore.instance
        .collection('tournaments')
        .doc('${_ids['tournamentId']}')
        .collection('rounds')
        .doc('${_ids['roundId']}')
        .collection('groups')
        .get();
    final out = <String, List<String>>{};
    for (final g in groups.docs) {
      for (final s in (g.data()['teamSides'] as List?) ?? const []) {
        final ids = [for (final id in ((s as Map)['playerIds'] as List?) ?? const []) '$id'];
        for (final id in ids) {
          out[id] = ids;
        }
      }
    }
    return out;
  }

  Future<void> _correct(List<Map<String, dynamic>> rows, {required bool handicap}) async {
    // Only a label: if the groups cannot be read the correction still works, just without the side names.
    var sides = const <String, List<String>>{};
    if (!handicap) {
      try {
        sides = await _sidesOfPlayers();
      } catch (_) {}
    }
    if (!mounted) return;
    final values = await showDialog<_CorrectionValues>(
      context: context,
      builder: (context) => _CorrectionDialog(rows: rows, handicap: handicap, ended: widget.round['status'] == 'finalized', sides: sides),
    );
    if (values == null || !mounted) return;
    // A handicap override is deliberate: show what will change before sending it.
    if (handicap) {
      final name = await playerNameOf(values.playerId);
      if (!mounted) return;
      final change = values.remove ? 'Remove the handicap override for $name.' : "Set $name's handicap for this round to ${values.number}.";
      if (!await _ask('Change the handicap?', '$change Skins keep the handicap from the start of the round. Everyone is told.', 'Change it') || !mounted) return;
    }
    await _do(
      () => handicap
          ? _run(context, 'setPlayingHandicap', {
              ..._ids,
              'playerId': values.playerId,
              'handicap': values.remove ? null : values.number,
              if (values.reason.isNotEmpty) 'reason': values.reason,
            }, done: 'Handicap changed for this round.')
          : _run(context, 'correctScore', {
              ..._ids,
              'playerId': values.playerId,
              'hole': values.hole,
              'strokes': values.number,
              if (values.reason.isNotEmpty) 'reason': values.reason,
            }, done: 'Score corrected. Everyone can see the change.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    if (status == 'scheduled' || status == 'cancelled') return const SizedBox.shrink();
    final ended = status == 'finalized';
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _standings,
      builder: (context, snapshot) {
        final standings = snapshot.data?.data();
        final rows = [for (final r in (standings?['rows'] as List?) ?? const []) Map<String, dynamic>.from(r as Map)];
        final needing = [for (final r in rows) if (r['withdrawn'] != true && r['incomplete'] != true && ((r['holesMissing'] as num?)?.toInt() ?? 0) > 0) r];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(ended ? 'Round ended (organizer)' : 'Finish the round (organizer)', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            if (!ended) ...[
              if (needing.isEmpty)
                Text('Every card is complete or marked incomplete. You can end the round.', style: theme.textTheme.bodySmall)
              else ...[
                Text('${needing.length} ${needing.length == 1 ? 'card needs' : 'cards need'} attention before the round can end. Enter the missing scores (Correct a score) or mark the card incomplete.', style: theme.textTheme.bodySmall),
                for (final r in needing)
                  FutureBuilder<String>(
                    future: playerNameOf('${r['playerId']}'),
                    builder: (context, name) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${name.data ?? '...'}: ${r['holesMissing']} ${r['holesMissing'] == 1 ? 'hole' : 'holes'} missing'),
                      trailing: TextButton(
                        onPressed: _busy ? null : () => _markOne('${r['playerId']}'),
                        child: const Text('Mark incomplete'),
                      ),
                    ),
                  ),
                if (needing.length > 1)
                  Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _busy ? null : _markAll, child: const Text('Mark all incomplete'))),
              ],
            ],
            Wrap(
              spacing: 8,
              children: [
                if (!ended) FilledButton(onPressed: _busy || needing.isNotEmpty ? null : _end, child: const Text('End round')),
                OutlinedButton(onPressed: _busy || rows.isEmpty ? null : () => _correct(rows, handicap: false), child: const Text('Correct a score')),
                OutlinedButton(onPressed: _busy || rows.isEmpty ? null : () => _correct(rows, handicap: true), child: const Text('Override handicap')),
                if (!ended) TextButton(onPressed: _busy ? null : _cancel, child: const Text('Cancel round')),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _CorrectionValues {
  const _CorrectionValues(this.playerId, this.hole, this.number, this.reason, {this.remove = false});

  final String playerId;
  final int hole;
  // Strokes for a score correction, the handicap index for an override.
  final double number;
  final String reason;
  // Handicap override only: take the override away so the roster handicap applies again.
  final bool remove;
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({required this.rows, required this.handicap, required this.ended, this.sides = const {}});

  final Map<String, List<String>> sides;
  final List<Map<String, dynamic>> rows;
  final bool handicap;
  final bool ended;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  late String _player = '${widget.rows.first['playerId']}';
  final _hole = TextEditingController();
  final _number = TextEditingController();
  final _reason = TextEditingController();
  bool _remove = false;
  late final Future<List<String>> _names = Future.wait([for (final r in widget.rows) _label('${r['playerId']}')]);

  // A player's name, plus the side whose score a correction would change (scramble and alternate shot).
  Future<String> _label(String id) async {
    final name = await playerNameOf(id);
    final side = widget.sides[id];
    if (side == null || side.length < 2) return name;
    return '$name, side ${sideTitle(await Future.wait([for (final s in side) playerNameOf(s)]))}';
  }

  @override
  void dispose() {
    _hole.dispose();
    _number.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final number = double.tryParse(_number.text.trim());
    final hole = int.tryParse(_hole.text.trim());
    final removing = widget.handicap && _remove;
    if (!removing && (number == null || (!widget.handicap && hole == null))) {
      showErrorMessage(context, widget.handicap ? 'Enter a handicap, for example 12.4, or tick Remove the override.' : 'Enter the hole and the strokes.');
      return;
    }
    // Kept inside the dialog so what was typed is not lost when the reason is missing.
    if ((widget.ended || widget.handicap) && _reason.text.trim().isEmpty) {
      showErrorMessage(context, 'Add a short reason: everyone in the tournament will see this change');
      return;
    }
    popDialog(context, _CorrectionValues(_player, hole ?? 0, number ?? 0, _reason.text.trim(), remove: removing));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.handicap ? 'Override handicap for this round' : 'Correct a score'),
    content: FutureBuilder<List<String>>(
      future: _names,
      builder: (context, names) {
        final list = names.data;
        if (list == null) return const SizedBox(height: 48, child: Center(child: CircularProgressIndicator()));
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _player,
                decoration: const InputDecoration(labelText: 'Player'),
                items: [for (var i = 0; i < widget.rows.length; i++) DropdownMenuItem(value: '${widget.rows[i]['playerId']}', child: Text(list[i]))],
                onChanged: (v) => setState(() => _player = v ?? _player),
              ),
              if (!widget.handicap && widget.sides.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('One ball per side: the strokes you enter replace the whole side\'s score on that hole.'),
                ),
              if (!widget.handicap)
                TextField(controller: _hole, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Hole')),
              if (widget.handicap)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Remove the override (use the roster handicap again)'),
                  value: _remove,
                  onChanged: (v) => setState(() => _remove = v ?? false),
                ),
              TextField(
                controller: _number,
                enabled: !_remove,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: widget.handicap ? 'Handicap index (this round only)' : 'Strokes'),
              ),
              TextField(
                controller: _reason,
                decoration: InputDecoration(labelText: widget.ended || widget.handicap
                    ? 'Reason (required, everyone sees it)'
                    : 'Reason (required for your own score, everyone sees it)'),
              ),
            ],
          ),
        );
      },
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}
