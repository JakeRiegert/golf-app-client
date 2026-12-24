import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'leaderboard_model.dart' show toParText;
import 'recap_model.dart';
import 'rounds_section.dart' show playerNameOf;

// The round recap (debug harness, throwaway UI): what a round looked like once it ended. Three layers, each one document
// the server wrote when the round ended and rebuilt after every correction (functions/src/recap.ts): the whole field,
// the people you played with, and your own round. A spectator of a public tournament may read the field layer only (the
// rules refuse the rest), so for them this page is just that. Nothing here computes a score.

class RoundRecapPage extends StatelessWidget {
  const RoundRecapPage({super.key, required this.tournamentId, required this.roundId, required this.title, required this.uid, this.spectator = false});

  final String tournamentId;
  final String roundId;
  final String title;
  final String uid;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    final recap = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('recap');
    final field = _FieldLayer(recap: recap, spectator: spectator);
    if (spectator) {
      return Scaffold(appBar: AppBar(title: Text('$title recap')), body: _Page(child: field));
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text('$title recap'),
          bottom: const TabBar(tabs: [Tab(text: 'The round'), Tab(text: 'Your group'), Tab(text: 'You')]),
        ),
        body: TabBarView(
          children: [
            _Page(child: field),
            _Page(child: _GroupLayer(recap: recap, uid: uid)),
            _Page(child: _PersonalLayer(recap: recap, uid: uid)),
          ],
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child)),
      );
}

/// Loads the display names of [ids] once, then builds with a lookup.
class _WithNames extends StatelessWidget {
  const _WithNames({required this.ids, required this.uid, required this.builder});
  final Iterable<String> ids;
  final String uid;
  final Widget Function(BuildContext context, String Function(String id) name) builder;

  @override
  Widget build(BuildContext context) {
    final list = ids.toSet().toList()..sort();
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final id in list) playerNameOf(id)]),
      builder: (context, snapshot) {
        final names = snapshot.data;
        if (names == null) return const LinearProgressIndicator();
        final byId = {for (var i = 0; i < list.length; i++) list[i]: names[i]};
        return builder(context, (id) => id == uid ? 'You' : (byId[id] ?? 'Player'));
      },
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(text));
}

// ---- the whole field ----------------------------------------------------------------------------------------------

class _FieldLayer extends StatelessWidget {
  const _FieldLayer({required this.recap, required this.spectator});
  final CollectionReference<Map<String, dynamic>> recap;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('summary').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: Theme.of(context).colorScheme.error));
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final field = snapshot.data!.data();
        if (field == null) return const _Missing('The recap is not ready yet. It is built when the round ends.');
        final ids = <String>{
          for (final key in ['gross', 'net']) ...[for (final id in ((field['winner'] as Map?)?[key] as Map?)?['playerIds'] as List? ?? const []) '$id'],
          for (final h in (field['highlights'] as List?) ?? const []) '${(h as Map)['playerId']}',
          for (final h in (field['holes'] as List?) ?? const []) ...[
            for (final key in ['best', 'worst']) ...[for (final id in ((h as Map)[key] as Map?)?['playerIds'] as List? ?? const []) '$id'],
          ],
        };
        return _WithNames(
          ids: ids,
          uid: '',
          builder: (context, name) => _fieldBody(context, field, name),
        );
      },
    );
  }

  Widget _fieldBody(BuildContext context, Map<String, dynamic> field, String Function(String id) name) {
    final theme = Theme.of(context);
    final winners = [
      winnerLine((field['winner'] as Map?)?['gross'], 'Gross', name),
      winnerLine((field['winner'] as Map?)?['net'], 'Net', name),
    ].whereType<String>().toList();
    final highlights = [for (final h in (field['highlights'] as List?) ?? const []) highlightLine(h as Map, name)];
    final holes = [for (final h in (field['holes'] as List?) ?? const []) Map<String, dynamic>.from(h as Map)];
    final tough = {for (final h in (field['toughest'] as List?) ?? const []) (h as num).toInt()};
    final easy = {for (final h in (field['easiest'] as List?) ?? const []) (h as num).toInt()};
    final players = (field['players'] as num?)?.toInt() ?? 0;
    final finished = (field['finished'] as num?)?.toInt() ?? 0;
    final pickups = (field['pickups'] as num?)?.toInt() ?? 0;
    final morePlus = (field['moreHighlights'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('The round', style: theme.textTheme.headlineSmall),
        Text('$players ${players == 1 ? 'player' : 'players'} scored, $finished finished all ${field['holesInPlay']} holes.${pickups > 0 ? ' $pickups ${pickups == 1 ? 'pickup' : 'pickups'}.' : ''}', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        if (winners.isEmpty) const Text('Nobody has a ranked score.') else for (final w in winners) Text(w, style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        if (hardestEasiest(field).isNotEmpty) Text(hardestEasiest(field)),
        if (halvesLine(field).isNotEmpty) Text(halvesLine(field)),
        Text(countsLine(field['counts']), style: theme.textTheme.bodySmall),
        if (highlights.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Highlights', style: theme.textTheme.titleMedium),
          for (final line in highlights) Text('• $line'),
          if (morePlus > 0) Text('and $morePlus more'),
        ],
        const SizedBox(height: 16),
        Text('Hole by hole', style: theme.textTheme.titleMedium),
        Text(
          spectator ? 'How the field scored each hole.' : 'How the field scored each hole. Tap a hole to see every score on it.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            showCheckboxColumn: false,
            columnSpacing: 14,
            horizontalMargin: 8,
            headingRowHeight: 36,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 38,
            columns: const [
              DataColumn(label: Text('Hole')),
              DataColumn(label: Text('Par')),
              DataColumn(label: Text('SI')),
              DataColumn(label: Text('Avg')),
              DataColumn(label: Text('+/-')),
              DataColumn(label: Text('Rank')),
              DataColumn(label: Text('Best')),
              DataColumn(label: Text('')),
            ],
            rows: [
              for (final h in holes)
                DataRow(
                  onSelectChanged: spectator ? null : (_) => _showHole(context, h['hole'] as int),
                  cells: [
                    DataCell(Text('${h['hole']}')),
                    DataCell(Text('${h['par']}')),
                    DataCell(Text(h['strokeIndex'] == null ? '-' : '${h['strokeIndex']}')),
                    DataCell(Text(h['avgStrokes'] == null ? '-' : (h['avgStrokes'] as num).toStringAsFixed(2))),
                    DataCell(Text(averageToPar(h['avgToPar'] as num?))),
                    DataCell(Text(h['rank'] == null ? '-' : '${h['rank']}')),
                    DataCell(Text(h['best'] == null ? '-' : '${(h['best'] as Map)['strokes']} ${listedPlayers(h['best'], name)}')),
                    DataCell(Text(tough.contains(h['hole']) ? 'toughest' : (easy.contains(h['hole']) ? 'easiest' : ''), style: theme.textTheme.bodySmall)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text('Rank 1 is the toughest hole. +/- is the average score against par.', style: theme.textTheme.bodySmall),
        _SkinsSection(recap: recap, spectator: spectator),
        _StablefordSection(recap: recap),
      ],
    );
  }

  Future<void> _showHole(BuildContext context, int hole) async {
    final doc = await recap.doc('hole_$hole').get();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) {
        final data = doc.data();
        return AlertDialog(
          title: Text('Hole $hole'),
          content: data == null
              ? const Text('No scores on this hole.')
              : _WithNames(
                  ids: [for (final s in (data['scores'] as List?) ?? const []) '${(s as Map)['playerId']}'],
                  uid: '',
                  builder: (context, name) => SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Par ${data['par']}${data['yards'] == null ? '' : ' · ${data['yards']} yards'}${data['strokeIndex'] == null ? '' : ' · stroke index ${data['strokeIndex']}'}'),
                        const SizedBox(height: 8),
                        for (final s in (data['scores'] as List).cast<Map>())
                          Text('${name('${s['playerId']}')}: ${s['strokes']}${s['kind'] == 'pickup' ? ' (pickup)' : ''} (${toParText((s['toPar'] as num).toInt())})${s['net'] == null ? '' : ', net ${s['net']}'}'),
                      ],
                    ),
                  ),
                ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        );
      },
    );
  }
}

/// The skins section of the field layer: who won what (public) and, for the roster, the money. A round without skins
/// has neither document and shows nothing.
class _SkinsSection extends StatelessWidget {
  const _SkinsSection({required this.recap, required this.spectator});
  final CollectionReference<Map<String, dynamic>> recap;
  final bool spectator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('skins').snapshots(),
      builder: (context, snapshot) {
        final skins = snapshot.data?.data();
        if (skins == null) return const SizedBox.shrink();
        final ids = {
          for (final s in (skins['standings'] as List?) ?? const []) '${(s as Map)['playerId']}',
          for (final w in (skins['wins'] as List?) ?? const []) '${(w as Map)['playerId']}',
        };
        return Padding(
          padding: const EdgeInsets.only(top: 20),
          child: _WithNames(
            ids: ids,
            uid: '',
            builder: (context, name) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Skins', style: theme.textTheme.titleMedium),
                Text(skinsSummary(skins, name)),
                for (final w in (skins['wins'] as List?) ?? const [])
                  Text(
                    '• Hole ${(w as Map)['hole']}: ${name('${w['playerId']}')}${(w['skins'] as num? ?? 1) > 1 ? ', ${w['skins']} skins' : ''}${w['score'] == null ? '' : ' with ${w['score']}'}${w['grossBreak'] == true ? ' (low gross broke the tie)' : ''}',
                    style: theme.textTheme.bodySmall,
                  ),
                if (!spectator) _SkinsMoney(recap: recap),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The Stableford section of the field layer (public). A round that did not play Stableford has no document and shows nothing.
class _StablefordSection extends StatelessWidget {
  const _StablefordSection({required this.recap});
  final CollectionReference<Map<String, dynamic>> recap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('stableford').snapshots(),
      builder: (context, snapshot) {
        final doc = snapshot.data?.data();
        if (doc == null) return const SizedBox.shrink();
        final rows = [for (final r in (doc['standings'] as List?) ?? const []) r as Map];
        return Padding(
          padding: const EdgeInsets.only(top: 20),
          child: _WithNames(
            ids: [for (final r in rows) '${r['playerId']}'],
            uid: '',
            builder: (context, name) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Stableford', style: theme.textTheme.titleMedium),
                for (final line in stablefordSummaryLines(doc, name)) Text(line),
                const SizedBox(height: 4),
                for (final r in rows) Text(stablefordBoardLine(r, name), style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SkinsMoney extends StatelessWidget {
  const _SkinsMoney({required this.recap});
  final CollectionReference<Map<String, dynamic>> recap;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('skinsMoney').snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (data == null) return const SizedBox.shrink();
        // Players who only lost have no skin, so the money recap brings its own names.
        return _WithNames(
          ids: [for (final p in (data['players'] as List?) ?? const []) '${(p as Map)['playerId']}'],
          uid: '',
          builder: (context, name) {
            final lines = skinsMoneyLines(data, name);
            if (lines.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("This round's skins money", style: Theme.of(context).textTheme.labelLarge),
                  for (final line in lines) Text(line),
                  Text('Everything settles once at the end of the event, on the Overview tab.', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

// ---- the people you played with -----------------------------------------------------------------------------------

class _GroupLayer extends StatelessWidget {
  const _GroupLayer({required this.recap, required this.uid});
  final CollectionReference<Map<String, dynamic>> recap;
  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('player_$uid').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: Theme.of(context).colorScheme.error));
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final mine = snapshot.data!.data();
        final group = [for (final m in (mine?['group'] as List?) ?? const []) Map<String, dynamic>.from(m as Map)];
        if (mine == null || group.isEmpty) return const _Missing('You were not in a group with scores in this round.');
        final theme = Theme.of(context);
        return _WithNames(
          ids: [for (final m in group) '${m['playerId']}'],
          uid: uid,
          builder: (context, name) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your group', style: theme.textTheme.headlineSmall),
              Text('The people you played with, best gross score first.', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 14,
                  horizontalMargin: 8,
                  headingRowHeight: 36,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 38,
                  columns: const [
                    DataColumn(label: Text('Player')),
                    DataColumn(label: Text('Gross')),
                    DataColumn(label: Text('+/-')),
                    DataColumn(label: Text('Net')),
                    DataColumn(label: Text('+/-')),
                    DataColumn(label: Text('Thru')),
                  ],
                  rows: [
                    for (final m in group)
                      DataRow(
                        color: m['playerId'] == uid ? WidgetStatePropertyAll(theme.colorScheme.primaryContainer.withValues(alpha: 0.4)) : null,
                        cells: [
                          DataCell(Text(name('${m['playerId']}'))),
                          DataCell(Text(m['grossTotal'] == null ? '-' : '${m['grossTotal']}')),
                          DataCell(Text(toParText((m['grossToPar'] as num?)?.toInt()))),
                          DataCell(Text(m['netTotal'] == null ? '-' : '${m['netTotal']}')),
                          DataCell(Text(toParText((m['netToPar'] as num?)?.toInt()))),
                          DataCell(Text('${m['thru']}')),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---- your own round -----------------------------------------------------------------------------------------------

/// Your Stableford line and your points hole by hole (the second part is for the roster only; shows nothing without Stableford).
class _StablefordYou extends StatelessWidget {
  const _StablefordYou({required this.recap, required this.uid});
  final CollectionReference<Map<String, dynamic>> recap;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('stableford').snapshots(),
      builder: (context, snapshot) {
        final line = stablefordYouLine(snapshot.data?.data(), uid);
        if (line.isEmpty) return const SizedBox.shrink();
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: recap.doc('stablefordHoles').snapshots(),
          builder: (context, holes) {
            final byHole = stablefordYouHoles(holes.data?.data(), uid);
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Stableford: $line', style: theme.textTheme.titleSmall),
                  if (byHole.isNotEmpty) Text(byHole, style: theme.textTheme.bodySmall),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _PersonalLayer extends StatelessWidget {
  const _PersonalLayer({required this.recap, required this.uid});
  final CollectionReference<Map<String, dynamic>> recap;
  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: recap.doc('player_$uid').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}', style: TextStyle(color: Theme.of(context).colorScheme.error));
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final me = snapshot.data!.data();
        if (me == null) return const _Missing('You have no scores in this round, so there is no personal recap.');
        final theme = Theme.of(context);
        final holes = [for (final h in (me['holes'] as List?) ?? const []) Map<String, dynamic>.from(h as Map)];
        final hasNet = me['net'] != null;
        final lines = [
          resultLine('Gross', me['gross']),
          resultLine('Net', me['net']),
        ].whereType<String>().toList();
        final halves = [halfLine('Front', me['front']), halfLine('Back', me['back'])].whereType<String>().toList();
        final pickups = (me['pickups'] as num?)?.toInt() ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your round', style: theme.textTheme.headlineSmall),
            if (me['incomplete'] == true) const Text('The organizer marked your card incomplete, so you have no final position.'),
            const SizedBox(height: 8),
            for (final line in lines) Text(line, style: theme.textTheme.titleMedium),
            if (me['net'] == null) Text('No net score: you have no handicap for this round.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Text(countsLine(me['counts']), style: theme.textTheme.bodySmall),
            _StablefordYou(recap: recap, uid: uid),
            for (final h in halves) Text(h),
            if (pickups > 0) Text('$pickups ${pickups == 1 ? 'pickup' : 'pickups'}, counted at the score you were given.'),
            if (bestWorstLine('Best hole', me['bestHole']).isNotEmpty) Text(bestWorstLine('Best hole', me['bestHole'])),
            if (bestWorstLine('Worst hole', me['worstHole']).isNotEmpty) Text(bestWorstLine('Worst hole', me['worstHole'])),
            const SizedBox(height: 16),
            Text('Hole by hole', style: theme.textTheme.titleMedium),
            Text('Against the average of everyone else on the hole.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 14,
                horizontalMargin: 8,
                headingRowHeight: 36,
                dataRowMinHeight: 34,
                dataRowMaxHeight: 38,
                columns: [
                  const DataColumn(label: Text('Hole')),
                  const DataColumn(label: Text('Par')),
                  const DataColumn(label: Text('Score')),
                  if (hasNet) const DataColumn(label: Text('Net')),
                  const DataColumn(label: Text('+/-')),
                  const DataColumn(label: Text('Vs field')),
                ],
                rows: [
                  for (final h in holes)
                    DataRow(cells: [
                      DataCell(Text('${h['hole']}')),
                      DataCell(Text('${h['par']}')),
                      DataCell(Text('${h['strokes']}${h['kind'] == 'pickup' ? ' (pickup)' : ''}')),
                      if (hasNet) DataCell(Text(h['net'] == null ? '-' : '${h['net']}')),
                      DataCell(Text(toParText((h['toPar'] as num?)?.toInt()))),
                      DataCell(Text(vsFieldWords(h['vsField'] as num?))),
                    ]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
