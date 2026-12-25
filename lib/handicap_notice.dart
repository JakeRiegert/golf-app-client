import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'best_ball_model.dart';
import 'rounds_section.dart' show playerNameOf;

/// Heads-up on the Overview: in an event where handicaps are used, anyone on the roster without one plays as scratch (0).
/// The organizer sees everyone affected; a player sees it only when it is about them. Plain words, no action taken.
class NoHandicapNotice extends StatelessWidget {
  const NoHandicapNotice({super.key, required this.tournamentId, required this.uid, required this.isAdmin});

  final String tournamentId;
  final String uid;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('players').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const [];
        final playing = [for (final d in docs) if (d.data()['withdrawn'] != true) d];
        final without = noHandicapIds([for (final d in playing) (d.id, d.data()['handicap'])]);
        // Only an event where somebody has a handicap is a handicapped event.
        if (without.isEmpty || without.length == playing.length) return const SizedBox.shrink();
        if (!isAdmin && !without.contains(uid)) return const SizedBox.shrink();
        return FutureBuilder<List<String>>(
          future: Future.wait([for (final id in without) playerNameOf(id)]),
          builder: (context, names) {
            final list = names.data;
            if (list == null) return const SizedBox.shrink();
            final byId = {for (var i = 0; i < without.length; i++) without[i]: list[i]};
            final text = noHandicapWarning(without, (id) => byId[id] ?? '...', me: uid);
            final theme = Theme.of(context);
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Card(
                color: theme.colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.warning_amber_rounded, color: theme.colorScheme.onTertiaryContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAdmin ? '$text Set it on the Players tab.' : text,
                          style: TextStyle(color: theme.colorScheme.onTertiaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
