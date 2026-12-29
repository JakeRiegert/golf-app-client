import 'package:cloud_firestore/cloud_firestore.dart';
import 'stretch_table.dart';
import 'package:flutter/material.dart';

import 'best_ball_model.dart' show formatsWith;
import 'dialog_utils.dart';
import 'rounds_section.dart' show playerNameOf;
import 'skins_panel.dart' show sendCall;
import 'stableford_model.dart';

// Stableford (debug harness, throwaway UI): a second leaderboard on the same scorecards as stroke play. The server
// works out every point (functions/src/stablefordRules.ts); these widgets only read its documents.

class _Table extends StatelessWidget {
  const _Table({required this.entries, required this.myId});

  final List<StablefordEntry> entries;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final e in entries) playerNameOf(e.playerId)]),
      builder: (context, names) {
        final list = names.data;
        if (list == null) return const LinearProgressIndicator();
        return StretchTable(
 child: DataTable(            horizontalMargin: 8,
            headingRowHeight: 36,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 38,
            columns: const [
              DataColumn(label: Text('Pos')),
              DataColumn(label: Text('Player')),
              DataColumn(label: Text('Total')),
              DataColumn(label: Text('Pts')),
              DataColumn(label: Text('Hcp')),
              DataColumn(label: Text('Thru')),
            ],
            rows: [
              for (var i = 0; i < entries.length; i++)
                DataRow(
                  color: entries[i].playerId == myId ? WidgetStatePropertyAll(theme.colorScheme.primaryContainer.withValues(alpha: 0.4)) : null,
                  cells: [
                    DataCell(Text(stablefordPos(entries[i]))),
                    DataCell(Text('${list[i]}${entries[i].playerId == myId ? ' (you)' : ''}${entries[i].withdrawn ? ' (withdrawn)' : ''}')),
                    DataCell(
                      entries[i].needsHandicap
                          ? const Text('no handicap', style: TextStyle(fontStyle: FontStyle.italic))
                          : Text(entries[i].total == null ? '-' : '${entries[i].total}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    DataCell(Text(entries[i].thru == 0 ? '-' : '${entries[i].points}')),
                    DataCell(Text(entries[i].handicap == 0 ? '-' : '+${entries[i].handicap}')),
                    DataCell(Text(entries[i].thru == 0 ? '-' : '${entries[i].thru}')),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A round's Stableford leaderboard. Shows nothing when the round does not play Stableford.
class RoundStablefordPanel extends StatelessWidget {
  const RoundStablefordPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.myId});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final setup = stablefordSetupOf(round);
    if (setup == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('standings').doc('stableford').snapshots(),
      builder: (context, snapshot) {
        final standings = snapshot.data?.data();
        final entries = stablefordEntries(standings);
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Stableford', style: theme.textTheme.titleLarge),
              Text(stablefordLine(setup), style: theme.textTheme.bodySmall),
              Text(stablefordStatus(standings), style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              if (entries.isEmpty) const Text('Nothing to rank yet.') else _Table(entries: entries, myId: myId),
            ],
          ),
        );
      },
    );
  }
}

/// The Stableford totals across the rounds that play it. Shows nothing until a round has scores.
class TournamentStablefordPanel extends StatelessWidget {
  const TournamentStablefordPanel({super.key, required this.tournamentId, required this.myId});

  final String tournamentId;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('standings').doc('stableford').snapshots(),
      builder: (context, snapshot) {
        final standings = snapshot.data?.data();
        if (snapshot.hasError || standings == null || standings['ready'] != true) return const SizedBox.shrink();
        final entries = stablefordEntries(standings);
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Stableford, all rounds', style: theme.textTheme.titleLarge),
                  Text('${standings['roundsCounted']} round${standings['roundsCounted'] == 1 ? '' : 's'} counted. ${stablefordStatus(standings)}', style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  if (entries.isEmpty) const Text('Nothing to rank yet.') else _Table(entries: entries, myId: myId),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The organizer's setup box on a round card: Stableford on or off, and which table.
class StablefordSettingsPanel extends StatefulWidget {
  const StablefordSettingsPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.canEdit});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final bool canEdit;

  @override
  State<StablefordSettingsPanel> createState() => _StablefordSettingsPanelState();
}

class _StablefordSettingsPanelState extends State<StablefordSettingsPanel> {
  bool _busy = false;

  Future<void> _setUp() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => _SetupDialog(on: stablefordOn(widget.round)),
    );
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final formats = formatsWith(widget.round, 'stableford', choice == 'off' ? null : {'preset': choice});
      await sendCall(context, 'updateRound', {'tournamentId': widget.tournamentId, 'roundId': widget.roundId, 'formats': formats}, done: choice == 'off' ? 'Stableford is off.' : 'Stableford saved.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setup = stablefordSetupOf(widget.round);
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    final editable = widget.canEdit && (status == 'scheduled' || status == 'live');
    if (setup == null && !editable) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Stableford', style: theme.textTheme.titleSmall),
        Text(setup == null ? 'Stableford is off.' : stablefordLine(setup), style: theme.textTheme.bodySmall),
        if (editable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _setUp,
              icon: const Icon(Icons.format_list_numbered),
              label: Text(setup == null ? 'Set up Stableford' : 'Change Stableford'),
            ),
          ),
      ],
    );
  }
}

class _SetupDialog extends StatefulWidget {
  const _SetupDialog({required this.on});

  final bool on;

  @override
  State<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends State<_SetupDialog> {
  String _preset = 'club';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Stableford'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('A second leaderboard on the same scores as stroke play.'),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _preset,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Points table'),
          items: [for (final e in stablefordPresets.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _preset = v ?? 'club'),
        ),
        const SizedBox(height: 8),
        const Text('A pickup scores the double bogey or worse points. Handicaps 19+ get 1 point for a holed-out double bogey in the club format.'),
      ],
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      if (widget.on) TextButton(onPressed: () => popDialog(context, 'off'), child: const Text('Turn off')),
      FilledButton(onPressed: () => popDialog(context, _preset), child: const Text('Save')),
    ],
  );
}
