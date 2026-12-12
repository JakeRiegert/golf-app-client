import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'leaderboard_model.dart';
import 'rounds_section.dart' show playerNameOf;

// The tournament leaderboard (debug harness, throwaway UI): every round's result added up in one document the
// server keeps current, with the same Gross | Net switch as a round, and each round's score to par in its own
// column. Players the organizer marked incomplete in a round, or who missed an ended round, show "Inc" with their
// scores and no position. Nothing here computes a score.
class TournamentLeaderboardPanel extends StatefulWidget {
  const TournamentLeaderboardPanel({super.key, required this.tournamentId, required this.myId});

  final String tournamentId;
  final String myId;

  @override
  State<TournamentLeaderboardPanel> createState() => _TournamentLeaderboardPanelState();
}

class _TournamentLeaderboardPanelState extends State<TournamentLeaderboardPanel> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('standings').doc('strokePlay').snapshots();

  LeaderboardView? _chosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _standings,
      builder: (context, snapshot) {
        final standings = snapshot.data?.data();
        // Nothing to show until a round has scores; the tournament page stays as it was.
        if (snapshot.hasError || standings == null || standings['ready'] != true) return const SizedBox.shrink();
        final view = _chosen ?? (standings['rows'] is List && (standings['rows'] as List).any((r) => (r as Map)['net'] != null) ? LeaderboardView.net : LeaderboardView.gross);
        final entries = entriesFor(standings, view);
        final rounds = overallRounds(standings);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Tournament leaderboard', style: theme.textTheme.titleLarge)),
                    SegmentedButton<LeaderboardView>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: LeaderboardView.gross, label: Text('Gross')),
                        ButtonSegment(value: LeaderboardView.net, label: Text('Net')),
                      ],
                      selected: {view},
                      onSelectionChanged: (v) => setState(() => _chosen = v.first),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(overallStatusLine(standings), style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                if (entries.isEmpty)
                  const Text('Nothing to rank yet.')
                else
                  FutureBuilder<List<String>>(
                    future: Future.wait([for (final e in entries) playerNameOf(e.playerId)]),
                    builder: (context, names) {
                      final list = names.data;
                      if (list == null) return const LinearProgressIndicator();
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 14,
                          horizontalMargin: 8,
                          headingRowHeight: 36,
                          dataRowMinHeight: 34,
                          dataRowMaxHeight: 38,
                          columns: [
                            const DataColumn(label: Text('Pos')),
                            const DataColumn(label: Text('Player')),
                            const DataColumn(label: Text('+/-')),
                            const DataColumn(label: Text('Thru')),
                            const DataColumn(label: Text('Tot')),
                            for (final r in rounds) DataColumn(label: Text(r.label)),
                          ],
                          rows: [
                            for (var i = 0; i < entries.length; i++)
                              DataRow(
                                color: entries[i].playerId == widget.myId ? WidgetStatePropertyAll(theme.colorScheme.primaryContainer.withValues(alpha: 0.4)) : null,
                                cells: [
                                  DataCell(Text(rankLabel(entries[i].rank, entries[i].tied, incomplete: entries[i].incomplete))),
                                  DataCell(Text('${list[i]}${entries[i].playerId == widget.myId ? ' (you)' : ''}${entries[i].withdrawn ? ' (withdrawn)' : ''}')),
                                  DataCell(
                                    entries[i].noHandicap
                                        ? const Text('no handicap', style: TextStyle(fontStyle: FontStyle.italic))
                                        : Text(toParText(entries[i].toPar), style: const TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                  DataCell(Text(entries[i].thru == 0 ? '-' : '${entries[i].thru}')),
                                  DataCell(Text(entries[i].total == null ? '-' : '${entries[i].total}')),
                                  for (final r in rounds) DataCell(Text(toParText(roundToPar(standings, entries[i].playerId, r.id, view)))),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
