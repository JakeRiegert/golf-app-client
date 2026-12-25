import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'leaderboard_panel.dart';
import 'best_ball_panel.dart';
import 'side_score_model.dart';
import 'side_score_panel.dart';
import 'stableford_panel.dart';
import 'match_model.dart' show matchEnabled;
import 'match_panel.dart';
import 'recap_model.dart' show recapReady;
import 'round_recap_page.dart';
import 'skins_panel.dart';
import 'team_panel.dart';

// The Rounds page for someone watching a public tournament (debug harness, throwaway UI): each round's leaderboard and
// nothing else. A spectator cannot read scores, check-in or the organizer's tools (the rules refuse them), only the
// leaderboard documents the server builds, so this page asks for nothing more.
class SpectatorRounds extends StatefulWidget {
  const SpectatorRounds({super.key, required this.tournamentId, required this.uid});

  final String tournamentId;
  final String uid;

  @override
  State<SpectatorRounds> createState() => _SpectatorRoundsState();
}

class _SpectatorRoundsState extends State<SpectatorRounds> {
  String? _roundId;

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _rounds =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').snapshots();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _rounds,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: theme.colorScheme.error));
        final docs = [...(snapshot.data?.docs ?? [])]..sort((a, b) {
            final byDate = '${a.data()['date']}'.compareTo('${b.data()['date']}');
            return byDate != 0 ? byDate : ((a.data()['number'] as num?) ?? 0).compareTo((b.data()['number'] as num?) ?? 0);
          });
        if (docs.isEmpty) return const Text('No rounds yet.');
        final selected = docs.where((d) => d.id == _roundId).firstOrNull ??
            docs.where((d) => d.data()['status'] == 'live').firstOrNull ??
            docs.last;
        String label(QueryDocumentSnapshot<Map<String, dynamic>> d) {
          final name = d.data()['name'];
          final title = name is String && name.isNotEmpty ? name : 'Round ${docs.indexOf(d) + 1}';
          return '$title · ${d.data()['date']} · ${d.data()['status']}';
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Rounds', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: selected.id,
              decoration: const InputDecoration(labelText: 'Round'),
              items: [for (final d in docs) DropdownMenuItem(value: d.id, child: Text(label(d), overflow: TextOverflow.ellipsis))],
              onChanged: (id) => setState(() => _roundId = id),
            ),
            const SizedBox(height: 12),
            if (!sideFormatOn(selected.data()))
            LeaderboardPanel(
              key: ValueKey(selected.id),
              tournamentId: widget.tournamentId,
              roundId: selected.id,
              round: selected.data(),
              myId: widget.uid,
            ),
            RoundStablefordPanel(tournamentId: widget.tournamentId, roundId: selected.id, round: selected.data(), myId: widget.uid),
            RoundBestBallPanel(tournamentId: widget.tournamentId, roundId: selected.id, round: selected.data(), myId: widget.uid),
            RoundSidePanel(tournamentId: widget.tournamentId, roundId: selected.id, round: selected.data(), myId: widget.uid),
            if (recapReady(selected.data()))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RoundRecapPage(
                        tournamentId: widget.tournamentId,
                        roundId: selected.id,
                        title: label(selected).split(' · ').first,
                        uid: widget.uid,
                        spectator: true,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.insights),
                  label: const Text('Round recap'),
                ),
              ),
            if (matchEnabled(selected.data())) ...[
              const SizedBox(height: 16),
              MatchBoard(
                key: ValueKey('match-${selected.id}'),
                tournamentId: widget.tournamentId,
                roundId: selected.id,
                round: selected.data(),
                uid: widget.uid,
                spectator: true,
              ),
            ],
            const SizedBox(height: 16),
            RoundTeamsBoard(key: ValueKey('teams-${selected.id}'), tournamentId: widget.tournamentId, roundId: selected.id),
            const SizedBox(height: 16),
            SkinsPanel(
              key: ValueKey('skins-${selected.id}'),
              tournamentId: widget.tournamentId,
              roundId: selected.id,
              round: selected.data(),
              uid: widget.uid,
              canEdit: false,
              spectator: true,
            ),
          ],
        );
      },
    );
  }
}
