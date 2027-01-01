import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../best_ball_model.dart' show bestBallOn;
import '../match_model.dart' show matchEnabled;
import '../side_score_model.dart' show sideFormatOn;
import '../skins_panel.dart' show SkinsPanel;
import '../stableford_model.dart' show stablefordOn;
import 'best_ball_card.dart';
import 'cup_card.dart';
import 'match_game.dart';
import 'rm_theme.dart';
import 'team_card.dart';
import 'side_card.dart';
import 'skins_hub.dart' show SkinsHub;
import 'stableford_card.dart';

// The Games tab: every game this round plays, each in its own colour (skins amber, match play violet, team points
// pink). The boards inside are the existing ones, themed dark, until each gets its own design.

class GamesTab extends StatelessWidget {
  const GamesTab({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.isAdmin, required this.inRound});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;
  // False for a spectator: the boards show their read-only view.
  final bool inRound;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final skinsOn = (round['skins'] as Map?)?['enabled'] == true;
    final matchOn = matchEnabled(round);
    final stablefordIsOn = stablefordOn(round);
    final bestBallIsOn = bestBallOn(round);
    final sideIsOn = sideFormatOn(round);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        CupGame(tournamentId: tournamentId, uid: uid, isAdmin: isAdmin, spectator: !inRound && !isAdmin),
        // A scramble or alternate shot round has no skins (or group skins) to set up or show, unless it was switched on earlier.
        if (skinsOn || (!sideIsOn && (inRound || isAdmin)))
          SkinsHub(
            tournamentId: tournamentId,
            roundId: roundId,
            round: round,
            uid: uid,
            isAdmin: isAdmin,
            inRound: inRound,
            before: _GameCard(
              color: rm.skins,
              title: 'SKINS',
              child: SkinsPanel(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid, canEdit: false, spectator: !inRound && !isAdmin),
            ),
          ),
        if (stablefordIsOn) StablefordGame(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid),
        if (sideIsOn) SideScoreGame(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid),
        if (bestBallIsOn) BestBallGame(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid),
        if (matchOn) MatchGame(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid, isAdmin: isAdmin, spectator: !inRound && !isAdmin),
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).snapshots(),
          builder: (context, snap) {
            final teamsOn = (snap.data?.data()?['teamCompetition'] as Map?)?['enabled'] == true;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (teamsOn) TeamPointsGame(tournamentId: tournamentId, roundId: roundId, uid: uid, isAdmin: isAdmin, spectator: !inRound && !isAdmin),
                if (!skinsOn && !matchOn && !stablefordIsOn && !bestBallIsOn && !sideIsOn && !teamsOn)
                  // A group's own skins game still counts as a game in the round.
                  StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: inRound || isAdmin ? FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('groupSkins').snapshots() : const Stream.empty(),
                    builder: (context, groupGames) => (groupGames.data?.docs.isNotEmpty ?? false)
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('No games in this round.', style: TextStyle(color: rm.muted, fontSize: 12)),
                          ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.color, required this.title, required this.child});
  final Color color;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: color)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}
