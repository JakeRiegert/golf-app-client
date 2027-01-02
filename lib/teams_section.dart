import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'setup/team_colors.dart';

// Debug-harness slice for teams inside one tournament: a live list read from Firestore, an
// "add team" row (createTeams) and a rename dialog (updateTeam). Only the tournament's
// organizer or co-admin can write; everyone else gets the function's permission-denied error.
class TeamsSection extends StatefulWidget {
  const TeamsSection({
    super.key,
    required this.tournamentId,
    required this.canEdit,
  });

  final String tournamentId;

  // Only organizers and co-admins can change teams (the functions enforce it; this just hides
  // the controls from everyone else).
  final bool canEdit;

  @override
  State<TeamsSection> createState() => _TeamsSectionState();
}

class _TeamsSectionState extends State<TeamsSection> {
  final _name = TextEditingController();
  // The colour picked for the next team; null means "the first colour no team has".
  String? _picked;
  List<String?> _used = const [];
  bool _busy = false;
  String? _error;

  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  CollectionReference<Map<String, dynamic>> get _teams => FirebaseFirestore
      .instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('teams');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(() => _error = friendlyError(e));
        showErrorMessage(context, friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addTeam(String color) => _run(() async {
    await _functions.httpsCallable('createTeams').call({
      'tournamentId': widget.tournamentId,
      'teams': [
        {
          'name': _name.text,
          'color': color,
        },
      ],
    });
    _name.clear();
    setState(() => _picked = null);
  });

  // Tap a team's dot to pick another colour for it.
  Future<void> _recolor(String teamId, String? current) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Team colour', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            TeamColorSwatches(selected: current, onSelect: (hex) => Navigator.of(context).pop(hex)),
          ],
        ),
      ),
    );
    if (picked == null || picked == current) return;
    await _run(() async {
      await _functions.httpsCallable('updateTeam').call({'tournamentId': widget.tournamentId, 'teamId': teamId, 'color': picked});
    });
  }

  Future<void> _rename(String teamId, String current) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(initial: current),
    );
    if (name == null) return;
    await _run(() async {
      await _functions.httpsCallable('updateTeam').call({
        'tournamentId': widget.tournamentId,
        'teamId': teamId,
        'name': name,
      });
    });
  }

  // Before the start a team can go and its players return to "No team"; after the start the server
  // only deletes a team nobody is on, and says so if someone still is.
  Future<void> _delete(String teamId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete team "$name"?'),
        content: const Text(
          'Players on it go back to "No team". Once the tournament has started, '
          'a team with players on it cannot be deleted: move them off first.',
        ),
        actions: [
          TextButton(
            onPressed: () => popDialog(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => popDialog(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() async {
      await _functions.httpsCallable('deleteTeam').call({
        'tournamentId': widget.tournamentId,
        'teamId': teamId,
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Teams', style: theme.textTheme.titleSmall),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _teams.orderBy('createdAt').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(
                '${snapshot.error}',
                style: TextStyle(color: theme.colorScheme.error),
              );
            }
            final docs = snapshot.data?.docs ?? [];
            final used = [for (final d in docs) d.data()['color'] as String?];
            if (used.join(',') != _used.join(',')) {
              // The add row below sits outside this builder: tell it the colours in use changed.
              _used = used;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() {});
              });
            }
            if (docs.isEmpty) return const Text('No teams yet.');
            return Column(
              children: [
                for (final doc in docs)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: GestureDetector(
                      onTap: widget.canEdit && !_busy ? () => _recolor(doc.id, doc.data()['color'] as String?) : null,
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: parseTeamColor(doc.data()['color']) ?? theme.disabledColor,
                        child: widget.canEdit ? const Icon(Icons.edit, size: 13, color: Colors.black54) : null,
                      ),
                    ),
                    title: Text('${doc.data()['name']}'),
                    trailing: widget.canEdit
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _rename(
                                        doc.id,
                                        '${doc.data()['name']}',
                                      ),
                                child: const Text('Rename'),
                              ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _delete(
                                        doc.id,
                                        '${doc.data()['name']}',
                                      ),
                                child: const Text('Delete'),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            );
          },
        ),
        if (widget.canEdit) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Team name', isDense: true),
          ),
          const SizedBox(height: 12),
          StatefulBuilder(
            builder: (context, _) {
              final color = _picked ?? nextUnusedTeamColor(_used);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TeamColorSwatches(selected: color, onSelect: (hex) => setState(() => _picked = hex)),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: _busy ? null : () => _addTeam(color), child: const Text('Add team')),
                ],
              );
            },
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
      ],
    );
  }
}

// Owns its own controller so it is disposed only after the dialog has finished animating out
// (disposing it from the caller while the route is closing trips a framework assertion).
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename team'),
      content: TextField(controller: _controller, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => popDialog(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => popDialog(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
