import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../leaderboard_model.dart' show toParText;
import '../scoring_helpers.dart';
import 'group_scorecard_tab.dart' show NineTable;
import 'rm_model.dart';
import 'rm_theme.dart';

// One player's scorecard, opened by tapping their row on the LEADERBOARD tab. Read only, and the same for players and
// spectators: it reads the player's derived card (the current score on each hole), which everyone who can see the round
// may read, not the raw score entries.

/// What a card adds up to so far: gross strokes, the score against the par of the holes played, and the net total when
/// the player has a playing handicap.
class CardSummary {
  const CardSummary({required this.holesPlayed, required this.gross, required this.toPar, required this.net, required this.pickups});
  final int holesPlayed;
  final int? gross;
  final int? toPar;
  final int? net;
  final int pickups;
}

/// [strokes] is each played hole's score; [parOf] and [strokeIndexOf] read the course; [holesInPlay] is the round's holes in
/// play order, which is the order the handicap strokes are handed out over.
CardSummary summarizeCard({
  required Map<int, ScoreRow> strokes,
  required List<int> holesInPlay,
  required int Function(int hole) parOf,
  required int? Function(int hole) strokeIndexOf,
  required int? playingHandicap,
}) {
  final played = [for (final h in holesInPlay) if (strokes[h] != null) h];
  if (played.isEmpty) return const CardSummary(holesPlayed: 0, gross: null, toPar: null, net: null, pickups: 0);
  final gross = played.fold(0, (a, h) => a + strokes[h]!.strokes);
  final par = played.fold(0, (a, h) => a + parOf(h));
  int? net;
  if (playingHandicap != null) {
    final given = allocateStrokes(playingHandicap, [for (final h in holesInPlay) strokeIndexOf(h) ?? h]);
    final received = played.fold(0, (a, h) => a + given[holesInPlay.indexOf(h)]);
    net = gross - received;
  }
  return CardSummary(holesPlayed: played.length, gross: gross, toPar: gross - par, net: net, pickups: played.where((h) => strokes[h]!.isPickup).length);
}

Future<void> showPlayerCard(
  BuildContext context, {
  required String tournamentId,
  required String roundId,
  required Map<String, dynamic> round,
  required String playerId,
  required String name,
  required int? playingHandicap,
  required bool assumed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.rm.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => PlayerCardSheet(tournamentId: tournamentId, roundId: roundId, round: round, playerId: playerId, name: name, playingHandicap: playingHandicap, assumed: assumed),
  );
}

class PlayerCardSheet extends StatelessWidget {
  const PlayerCardSheet({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.round,
    required this.playerId,
    required this.name,
    required this.playingHandicap,
    required this.assumed,
  });

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String playerId;
  final String name;
  final int? playingHandicap;
  final bool assumed;

  List<Map> get _courseHoles => [for (final h in ((round['course'] as Map?)?['holes'] as List?) ?? const []) h as Map];

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final firstHole = (round['firstHole'] as num?)?.toInt() ?? 1;
    final planned = (round['holesPlanned'] as num?)?.toInt() ?? 18;
    final skipped = [for (final h in (round['skippedHoles'] as List?) ?? const []) (h as num).toInt()];
    final holes = holesOfRound(firstHole, planned, skipped);
    final chunks = splitNines(holes);
    final courseHoles = _courseHoles;
    int parOf(int hole) => hole >= 1 && hole <= courseHoles.length ? (courseHoles[hole - 1]['par'] as num).toInt() : 4;
    int? strokeIndexOf(int hole) => hole >= 1 && hole <= courseHoles.length ? (courseHoles[hole - 1]['strokeIndex'] as num?)?.toInt() : null;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      builder: (context, controller) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('cards').doc(playerId).snapshots(),
        builder: (context, snap) {
          final raw = (snap.data?.data()?['holes'] as Map?) ?? const {};
          final strokes = <int, ScoreRow>{};
          raw.forEach((key, value) {
            final hole = int.tryParse('$key');
            if (hole == null || value is! Map || value['strokes'] is! num) return;
            strokes[hole] = ScoreRow(
              playerId: playerId,
              hole: hole,
              strokes: (value['strokes'] as num).toInt(),
              kind: (value['kind'] as String?) ?? 'played',
              clientTime: ((value['clientTime'] as num?) ?? 0).toInt(),
            );
          });
          final summary = summarizeCard(strokes: strokes, holesInPlay: holes, parOf: parOf, strokeIndexOf: strokeIndexOf, playingHandicap: playingHandicap);
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: rm.line, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Expanded(child: Text(name, key: const ValueKey('card-sheet-name'), overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 20, fontWeight: FontWeight.w800))),
                    IconButton(icon: Icon(Icons.close, color: rm.muted), onPressed: () => Navigator.of(context).pop()),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  summary.holesPlayed == 0
                      ? 'No score yet'
                      : 'Thru ${summary.holesPlayed} · Gross ${summary.gross} (${toParText(summary.toPar)})${summary.net != null ? ' · Net ${summary.net}' : ''}${playingHandicap != null ? ' · hcp $playingHandicap${assumed ? '~' : ''}' : ''}',
                  key: const ValueKey('card-sheet-summary'),
                  style: TextStyle(color: rm.muted, fontSize: 13),
                ),
              ),
              if (snap.hasError)
                Text('${snap.error}', style: TextStyle(color: rm.bogey))
              else
                for (var c = 0; c < chunks.length; c++) ...[
                  NineTable(
                    holes: chunks[c],
                    totalLabel: chunks.length == 1 ? null : (c == 0 ? 'OUT' : 'IN'),
                    grandTotal: c == chunks.length - 1,
                    allHoles: holes,
                    ids: [playerId],
                    names: [shortName(name)],
                    latest: {playerId: strokes},
                    parOf: parOf,
                    onTap: null,
                  ),
                  const SizedBox(height: 14),
                ],
              if (summary.pickups > 0) Text('* picked up: counted as the number shown', style: TextStyle(color: rm.muted, fontSize: 12)),
            ],
          );
        },
      ),
    );
  }
}
