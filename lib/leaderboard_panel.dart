import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'leaderboard_model.dart';
import 'rounds_section.dart' show playerNameOf;

// The round's leaderboard (debug harness, throwaway UI): one document the server keeps up to date, with a
// Gross | Net switch. Gross is the strokes taken; Net takes off the handicap strokes (95% of the course handicap, from
// each player's tee and table). Ranked by score to par over the holes played, with Thru showing how far each player
// is, like a tour leaderboard. Nothing here computes a score: it only reads and sorts what the server wrote.

class LeaderboardPanel extends StatefulWidget {
  const LeaderboardPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.myId});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String myId;

  @override
  State<LeaderboardPanel> createState() => _LeaderboardPanelState();
}

class _LeaderboardPanelState extends State<LeaderboardPanel> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _standings = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds')
      .doc(widget.roundId)
      .collection('standings')
      .doc('strokePlay')
      .snapshots();

  // Null until the player taps the switch: then the round's own default (see defaultView) applies.
  LeaderboardView? _chosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _standings,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: theme.colorScheme.error));
        final standings = snapshot.data?.data();
        final view = _chosen ?? defaultView(standings, widget.round);
        final entries = entriesFor(standings, view);
        final net = view == LeaderboardView.net;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Leaderboard', style: theme.textTheme.titleLarge)),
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
            Text(statusLine(standings), style: theme.textTheme.bodySmall),
            if (net)
              Text(
                'Net = strokes minus handicap strokes (${(((standings?['allowance'] as num?) ?? 0.95) * 100).round()}% of course handicap). '
                '~ = tee and table not picked, so the round default is assumed.',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            if (standings == null || entries.isEmpty)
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
                        if (net) const DataColumn(label: Text('Hcp')),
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
                              if (net) DataCell(Text(entries[i].playingHandicap == null ? '-' : '${entries[i].playingHandicap}${entries[i].assumed ? '~' : ''}')),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}
