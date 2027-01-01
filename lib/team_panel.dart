import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';
import 'leaderboard_model.dart' as lb;
import 'match_model.dart' show pointsText;
import 'rounds_section.dart' show playerNameOf;
import 'skins_panel.dart' show sendCall;
import 'team_model.dart';

// The team competition (debug harness, throwaway UI): a scoreboard on the Overview, the organizer's switch, a Team points
// box on each round, and a small board of how a round's team points came about. The server decides everything
// (functions/src/teamRules.ts, teamPoints.ts); this only reads its documents and calls it.

Stream<DocumentSnapshot<Map<String, dynamic>>> _tournamentTeams(String tournamentId) =>
    FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('standings').doc('teams').snapshots();

String _par(num? v) => lb.toParText(v?.round());

Color? _colorOf(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

// ---- the tournament scoreboard, and the switch ------------------------------------------------------------------------

class TeamScoreboard extends StatefulWidget {
  const TeamScoreboard({super.key, required this.tournamentId, required this.isAdmin, this.entryDollars, this.spectator = false});

  final String tournamentId;
  final bool isAdmin;
  // The team pot entry per player (the tournament's Team pot field), in dollars; null when there is no pot.
  final num? entryDollars;
  final bool spectator;

  @override
  State<TeamScoreboard> createState() => _TeamScoreboardState();
}

class _TeamScoreboardState extends State<TeamScoreboard> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _doc = _tournamentTeams(widget.tournamentId);
  bool _busy = false;

  Future<void> _set(bool on) async {
    setState(() => _busy = true);
    try {
      await sendCall(context, 'setTeamCompetition', {'tournamentId': widget.tournamentId, 'enabled': on}, done: on ? 'Team competition is on.' : 'Team competition is off.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snapshot) {
        final board = teamBoardOf(snapshot.data?.data());
        if (!board.enabled && !widget.isAdmin) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Team competition', style: theme.textTheme.titleLarge)),
                    if (widget.isAdmin) Switch(value: board.enabled, onChanged: _busy ? null : _set),
                  ],
                ),
                if (!board.enabled)
                  Text(
                    "Off. Turn it on to add up team points across the rounds: from each round's matches, or from each team's best scores. Needs at least two teams.",
                    style: theme.textTheme.bodySmall,
                  )
                else ...[
                  if (board.banner != null) CupBanner(banner: board.banner!),
                  Text(standingLine(board) + (board.provisional ? ' (provisional)' : ''), style: theme.textTheme.titleMedium),
                  if (toPlayLine(board) != null) Text(toPlayLine(board)!, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  for (final r in board.rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Container(width: 12, height: 12, margin: const EdgeInsets.only(right: 8), decoration: BoxDecoration(color: _colorOf(r.color) ?? theme.colorScheme.outline, shape: BoxShape.circle)),
                          Expanded(child: Text(r.name)),
                          Text('${pointsText(r.points)}${projectedNote(r)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  if (widget.isAdmin)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Set where each round\'s points come from in its Team points box (Rounds tab).', style: theme.textTheme.bodySmall),
                    ),
                  if (!widget.spectator) TeamPotSection(tournamentId: widget.tournamentId, isAdmin: widget.isAdmin, entryDollars: widget.entryDollars, board: board),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---- a round's setting ----------------------------------------------------------------------------------------------------

class RoundTeamPointsPanel extends StatefulWidget {
  const RoundTeamPointsPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.canEdit});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final bool canEdit;

  @override
  State<RoundTeamPointsPanel> createState() => _RoundTeamPointsPanelState();
}

class _RoundTeamPointsPanelState extends State<RoundTeamPointsPanel> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _doc = _tournamentTeams(widget.tournamentId);
  bool _busy = false;

  Future<void> _edit() async {
    // A round that has not set how many scores count starts at the smallest team's size.
    final saved = ((widget.round['teamPoints'] as Map?)?['aggregate'] as Map?)?['count'] is num;
    int? startCount;
    if (!saved) {
      try {
        final roster = await FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('players').get();
        final sizes = <String, int>{};
        for (final d in roster.docs) {
          final team = d.data()['teamId'];
          if (team is String && d.data()['withdrawn'] != true) sizes[team] = (sizes[team] ?? 0) + 1;
        }
        startCount = defaultTeamCount(sizes.values);
      } catch (_) {}
    }
    if (!mounted) return;
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _TeamPointsDialog(source: sourceOf(widget.round), aggregate: aggregateSetupOf(widget.round), startCount: startCount, matchOn: widget.round['match'] is Map && (widget.round['match'] as Map)['enabled'] == true),
    );
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await sendCall(context, 'setRoundTeamPoints', {'tournamentId': widget.tournamentId, 'roundId': widget.roundId, ...values}, done: 'Team points saved.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snapshot) {
        if (!teamBoardOf(snapshot.data?.data()).enabled) return const SizedBox.shrink();
        final status = (widget.round['status'] as String?) ?? 'scheduled';
        final editable = widget.canEdit && (status == 'scheduled' || status == 'live');
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Team points', style: theme.textTheme.titleSmall),
              Text(sourceLine(widget.round), style: theme.textTheme.bodySmall),
              if (editable)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(onPressed: _busy ? null : _edit, icon: const Icon(Icons.groups_2_outlined), label: const Text('Change team points')),
                ),
              const Divider(height: 24),
            ],
          ),
        );
      },
    );
  }
}

class _TeamPointsDialog extends StatefulWidget {
  const _TeamPointsDialog({required this.source, required this.aggregate, required this.matchOn, this.startCount});

  final String source;
  final AggregateSetup aggregate;
  // Where the count box starts when the round has none saved; null keeps the saved or built-in number.
  final int? startCount;
  final bool matchOn;

  @override
  State<_TeamPointsDialog> createState() => _TeamPointsDialogState();
}

class _TeamPointsDialogState extends State<_TeamPointsDialog> {
  late String _source = widget.source;
  late int _count = (widget.startCount ?? widget.aggregate.count).clamp(1, 12);
  late bool _net = widget.aggregate.net;
  late bool _stableford = widget.aggregate.stableford;
  late final TextEditingController _places = TextEditingController(text: placesText(widget.aggregate.places));
  String? _error;

  @override
  void dispose() {
    _places.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Team points for this round'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'match', label: Text('Matches')),
              ButtonSegment(value: 'aggregate', label: Text('Best scores')),
              ButtonSegment(value: 'none', label: Text('None')),
            ],
            selected: {_source},
            onSelectionChanged: (v) => setState(() => _source = v.first),
          ),
          const SizedBox(height: 8),
          if (_source == 'match')
            Text(widget.matchOn ? 'Each match part is worth its points to the team of the side that wins it.' : 'Turn on match play for this round too, or there is nothing to count.')
          else if (_source == 'none')
            const Text('This round does not count for the teams.')
          else ...[
            DropdownButtonFormField<int>(
              initialValue: _count,
              decoration: const InputDecoration(labelText: "How many of a team's scores count"),
              items: [for (var i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text('$i'))],
              onChanged: (v) => setState(() => _count = v ?? 4),
            ),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: false, label: Text('Stroke play')), ButtonSegment(value: true, label: Text('Stableford'))],
              selected: {_stableford},
              onSelectionChanged: (v) => setState(() => _stableford = v.first),
            ),
            if (_stableford)
              const Text('Uses each player\'s Stableford total for the round (points, plus handicap if the round adds it). The round needs Stableford turned on. Highest team total wins.')
            else
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: true, label: Text('Net')), ButtonSegment(value: false, label: Text('Gross'))],
                selected: {_net},
                onSelectionChanged: (v) => setState(() => _net = v.first),
              ),
            TextField(
              controller: _places,
              decoration: InputDecoration(labelText: 'Points for 1st, 2nd, 3rd place', helperText: 'Like "2, 1" or "3, 2, 1". Teams that tie share the places.', errorText: _error),
            ),
            const SizedBox(height: 4),
            const Text('A team with fewer scores than that counts the missing ones as the worst score of the round.'),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          if (_source != 'aggregate') return popDialog(context, <String, Object?>{'source': _source});
          final places = parsePlaces(_places.text);
          if (places == null) {
            setState(() => _error = 'Use up to 8 numbers, halves only, highest first.');
            return;
          }
          popDialog(context, <String, Object?>{'source': 'aggregate', 'count': _count, 'scoring': _net ? 'net' : 'gross', 'format': _stableford ? 'stableford' : 'strokePlay', 'places': places});
        },
        child: const Text('Save'),
      ),
    ],
  );
}

// ---- how a round's team points came about -----------------------------------------------------------------------------

class RoundTeamsBoard extends StatefulWidget {
  const RoundTeamsBoard({super.key, required this.tournamentId, required this.roundId});

  final String tournamentId;
  final String roundId;

  @override
  State<RoundTeamsBoard> createState() => _RoundTeamsBoardState();
}

class _RoundTeamsBoardState extends State<RoundTeamsBoard> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _teams = _tournamentTeams(widget.tournamentId);
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _round = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds')
      .doc(widget.roundId)
      .collection('standings')
      .doc('teams')
      .snapshots();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _teams,
      builder: (context, teamSnap) {
        final board = teamBoardOf(teamSnap.data?.data());
        if (!board.enabled) return const SizedBox.shrink();
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _round,
          builder: (context, snapshot) {
            final doc = snapshot.data?.data();
            if (doc == null) return const SizedBox.shrink();
            final names = {for (final r in board.rows) r.teamId: r.name};
            final ended = doc['ended'] == true;
            final totals = doc['totals'] is Map ? Map<String, dynamic>.from(doc['totals'] as Map) : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Team points this round', style: theme.textTheme.titleLarge),
                Text(
                  ended ? roundTotalsLine(totals, board.rows) : '${roundTotalsLine(totals, board.rows)} so far, heading for ${roundTotalsLine(totals, board.rows, projected: true)}',
                  style: theme.textTheme.titleMedium,
                ),
                if (doc['source'] == 'match') ..._matchLines(context, doc, names) else ..._aggregateLines(context, doc, names),
              ],
            );
          },
        );
      },
    );
  }

  List<Widget> _matchLines(BuildContext context, Map<String, dynamic> doc, Map<String, String> names) {
    final theme = Theme.of(context);
    final lines = [for (final m in (doc['matches'] as List?) ?? const []) Map<String, dynamic>.from(m as Map)];
    final inMatches = doc['playersInMatches'] is Map ? Map<String, dynamic>.from(doc['playersInMatches'] as Map) : const <String, dynamic>{};
    final counts = inMatches.values.whereType<num>().toSet();
    return [
      for (final m in lines)
        if (m['teams'] is List)
          Text(
            '${names[(m['teams'] as List)[0]] ?? '?'} v ${names[(m['teams'] as List)[1]] ?? '?'}'
            ': '
            '${pointsText((m['points'] as List)[0] as num)}-${pointsText((m['points'] as List)[1] as num)}'
            '${(m['unsettled'] as num? ?? 0) > 0 ? ', still playing for ${pointsText(m['unsettled'] as num)}' : ''}',
            style: theme.textTheme.bodySmall,
          )
        else
          Text('A match does not count: ${problemText(m['problem'] as String?)}.', style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
      if (counts.length > 1)
        Text(
          'The teams have different numbers of players in matches (${[for (final e in inMatches.entries) '${names[e.key] ?? e.key} ${e.value}'].join(', ')}). A team with more players in matches can win more points.',
          style: theme.textTheme.bodySmall,
        ),
    ];
  }

  List<Widget> _aggregateLines(BuildContext context, Map<String, dynamic> doc, Map<String, String> names) {
    final theme = Theme.of(context);
    final agg = doc['aggregate'] is Map ? Map<String, dynamic>.from(doc['aggregate'] as Map) : null;
    if (agg == null) return const [];
    final teams = [for (final t in (agg['teams'] as List?) ?? const []) Map<String, dynamic>.from(t as Map)];
    final ids = {for (final t in teams) for (final c in (t['counted'] as List?) ?? const []) '${(c as Map)['playerId']}'}.toList();
    // Stroke play totals are shown to par (+2, E); a Stableford total is just a number.
    final stableford = agg['format'] == 'stableford';
    String fmt(num? v) => stableford ? (v == null ? '-' : '${v.round()}') : _par(v);
    return [
      FutureBuilder<List<String>>(
        future: Future.wait([for (final id in ids) playerNameOf(id)]),
        builder: (context, snap) {
          final byId = snap.data == null ? <String, String>{} : {for (var i = 0; i < ids.length; i++) ids[i]: snap.data![i]};
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final t in teams)
                Text(
                  '${names[t['teamId']] ?? t['teamId']}: ${t['total'] == null ? 'no scores yet' : fmt(t['total'] as num?)}'
                  '${((t['counted'] as List?) ?? const []).isEmpty ? '' : ' (${[for (final c in t['counted'] as List) '${byId['${(c as Map)['playerId']}'] ?? '...'} ${fmt(c['toPar'] as num?)}'].join(', ')})'}'
                  '${(t['missing'] as num? ?? 0) > 0 ? ', ${t['missing']} missing counted as ${fmt(agg['fill'] as num?)}' : ''}',
                  style: theme.textTheme.bodySmall,
                ),
              if (agg['missingFormat'] == true)
                Text('This round is set to count Stableford but does not play it, so nothing counts. Turn Stableford on for the round.', style: theme.textTheme.bodySmall),
              if (((agg['noHandicap'] as List?) ?? const []).isNotEmpty)
                Text(
                  stableford
                      ? '${(agg['noHandicap'] as List).length} player(s) have no handicap, so their Stableford total does not count.'
                      : '${(agg['noHandicap'] as List).length} player(s) have no handicap, so their net score does not count.',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          );
        },
      ),
    ];
  }
}

// ---- the team pot ------------------------------------------------------------------------------------------------------

// What the pot is, who would be paid, and (for the organizer) how it pays and the tiebreaker. The server builds the result
// (functions/src/teamPot.ts); roster members and organizers can read it, spectators cannot (it is money).
class TeamPotSection extends StatefulWidget {
  const TeamPotSection({super.key, required this.tournamentId, required this.isAdmin, required this.entryDollars, required this.board});

  final String tournamentId;
  final bool isAdmin;
  final num? entryDollars;
  final TeamBoard board;

  @override
  State<TeamPotSection> createState() => _TeamPotSectionState();
}

class _TeamPotSectionState extends State<TeamPotSection> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _pot = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('teamPot')
      .doc('current')
      .snapshots();
  bool _busy = false;

  Future<void> _call(String name, Map<String, Object?> data, String done) async {
    setState(() => _busy = true);
    try {
      await sendCall(context, name, {'tournamentId': widget.tournamentId, ...data}, done: done);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editSplit(PotView? pot) async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _PotSplitDialog(places: pot?.places ?? const [100], tiebreak: pot?.tie == 'tiebreak'),
    );
    if (values != null && mounted) await _call('setTeamPot', values, 'Team pot saved.');
  }

  Future<void> _nameWinner(PotView pot) async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _TiebreakDialog(teams: widget.board.rows, current: pot.tiebreakTeamId, note: pot.tiebreakNote),
    );
    if (values != null && mounted) await _call('setTeamPotTiebreak', values, 'Tiebreaker saved.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = widget.entryDollars;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _pot,
      builder: (context, snapshot) {
        final pot = potViewOf(snapshot.data?.data());
        if (entry == null || entry <= 0) {
          if (!widget.isAdmin) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('No team pot. To play for one, set a Team pot entry per player in Edit (below). It locks when the first round starts.', style: theme.textTheme.bodySmall),
          );
        }
        final names = {for (final r in widget.board.rows) r.teamId: r.name};
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(),
              Text('Team pot', style: theme.textTheme.titleMedium),
              if (pot == null || pot.potCents == 0)
                Text('\$$entry each, ${potPlacesText(pot?.places ?? const [100])}. Players are in once they have a score. Nobody is in yet.', style: theme.textTheme.bodySmall)
              else ...[
                Text(potHeadline(pot), style: theme.textTheme.bodySmall),
                for (final line in potShareLines(pot, names)) Text(line),
                if (pot.tie == 'tiebreak' && pot.tiebreakTeamId != null)
                  Text('Tiebreaker won by ${names[pot.tiebreakTeamId] ?? 'a team'}${pot.tiebreakNote == null ? '' : ' (${pot.tiebreakNote})'}.', style: theme.textTheme.bodySmall),
              ],
              if (widget.isAdmin)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(onPressed: _busy ? null : () => _editSplit(pot), icon: const Icon(Icons.pie_chart_outline), label: const Text('How the pot pays')),
                    if (pot != null && pot.tie == 'tiebreak')
                      TextButton.icon(onPressed: _busy ? null : () => _nameWinner(pot), icon: const Icon(Icons.emoji_events_outlined), label: Text(pot.tiebreakTeamId == null ? 'Name the tiebreaker winner' : 'Change the tiebreaker winner')),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PotSplitDialog extends StatefulWidget {
  const _PotSplitDialog({required this.places, required this.tiebreak});

  final List<num> places;
  final bool tiebreak;

  @override
  State<_PotSplitDialog> createState() => _PotSplitDialogState();
}

class _PotSplitDialogState extends State<_PotSplitDialog> {
  late final TextEditingController _places = TextEditingController(text: widget.places.map((p) => '${p.round()}').join(', '));
  late bool _tiebreak = widget.tiebreak;
  String? _error;

  @override
  void dispose() {
    _places.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('How the team pot pays'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _places,
            decoration: InputDecoration(
              labelText: 'Percent for 1st, 2nd, 3rd place',
              helperText: '"100" is winner takes all. "70, 30" pays two places. Must add up to 100. Locks when the first round starts.',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          const Text('If teams tie for first'),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('Split the money')), ButtonSegment(value: true, label: Text('Tiebreaker'))],
            selected: {_tiebreak},
            onSelectionChanged: (v) => setState(() => _tiebreak = v.first),
          ),
          Text(
            _tiebreak
                ? 'At the end you name the team that won a tiebreaker (longest putt made, say) and it takes first place.'
                : 'The tied teams share the money of the places they span.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          final places = parsePotPlaces(_places.text);
          if (places == null) {
            setState(() => _error = 'Whole percents adding up to 100, highest first.');
            return;
          }
          popDialog(context, <String, Object?>{'places': places, 'tie': _tiebreak ? 'tiebreak' : 'split'});
        },
        child: const Text('Save'),
      ),
    ],
  );
}

class _TiebreakDialog extends StatefulWidget {
  const _TiebreakDialog({required this.teams, required this.current, required this.note});

  final List<TeamRow> teams;
  final String? current;
  final String? note;

  @override
  State<_TiebreakDialog> createState() => _TiebreakDialogState();
}

class _TiebreakDialogState extends State<_TiebreakDialog> {
  late String? _team = widget.current ?? (widget.teams.isEmpty ? null : widget.teams.first.teamId);
  late final TextEditingController _note = TextEditingController(text: widget.note ?? '');

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Who won the tiebreaker?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _team,
            decoration: const InputDecoration(labelText: 'Winning team'),
            items: [for (final t in widget.teams) DropdownMenuItem(value: t.teamId, child: Text(t.name))],
            onChanged: (v) => setState(() => _team = v),
          ),
          TextField(controller: _note, maxLength: 120, decoration: const InputDecoration(labelText: 'What decided it (optional)', hintText: 'Longest putt made')),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      if (widget.current != null) TextButton(onPressed: () => popDialog(context, <String, Object?>{'teamId': null}), child: const Text('Take it back')),
      FilledButton(
        onPressed: _team == null ? null : () => popDialog(context, <String, Object?>{'teamId': _team, 'note': _note.text.trim().isEmpty ? null : _note.text.trim()}),
        child: const Text('Save'),
      ),
    ],
  );
}

// ---- the cup announcement ------------------------------------------------------------------------------------------------

// "Aces win the cup! ... Jake sealed it by winning hole 16 (3&2) against Sam." Shown to everyone who can see the scoreboard
// while it still stands (a correction that takes it back removes it). The same sentence goes to the feed.
class CupBanner extends StatelessWidget {
  const CupBanner({super.key, required this.banner});

  final Map<String, dynamic> banner;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ids = cupPeople(banner).toList();
    final kind = '${banner['kind']}';
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final id in ids) playerNameOf(id)]),
      builder: (context, snap) {
        final names = snap.data == null ? <String, String>{} : {for (var i = 0; i < ids.length; i++) ids[i]: snap.data![i]};
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(8)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(kind == 'dormant' ? Icons.shield_outlined : Icons.emoji_events, color: theme.colorScheme.onPrimaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  cupLine(kind, banner, (id) => names[id] ?? 'a player'),
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
