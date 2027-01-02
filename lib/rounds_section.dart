import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'checkin_panel.dart';
import 'course_model.dart';
import 'course_page.dart';
import 'date_field.dart';
import 'group_skins_panel.dart';
import 'match_model.dart';
import 'match_panel.dart';
import 'recap_model.dart' show recapReady;
import 'round_recap_page.dart';
import 'dialog_utils.dart';
import 'setup/tournament_groups.dart' show suggestRoundDate;
import 'round_planning.dart';
import 'skins_model.dart' show openChooseRounds;
import 'skins_panel.dart';
import 'best_ball_model.dart';
import 'best_ball_panel.dart';
import 'side_score_model.dart';
import 'side_score_panel.dart';
import 'stableford_model.dart';
import 'stableford_panel.dart';
import 'team_panel.dart';

// The Rounds page of a tournament (debug harness): a live list of its rounds, each with its groups,
// read from Firestore; every change goes through the createRound, updateRound and setGroups functions.
// Only the organizer and co-admin see the controls; everyone else sees the same information read-only,
// with their own group marked. The functions enforce all of it; the screen only hides what you cannot do.

FirebaseFunctions get _functions =>
    FirebaseFunctions.instanceFor(region: 'us-central1');

// Display names are read once per person and remembered, so a long group list does not re-read profiles.
final Map<String, Future<String>> _names = {};

Future<String> playerNameOf(String uid) => _names.putIfAbsent(uid, () async {
  try {
    final snap = await FirebaseFirestore.instance
        .collection('players')
        .doc(uid)
        .get();
    final name = (snap.data()?['displayName'] as String?)?.trim();
    return (name == null || name.isEmpty)
        ? 'Player ${uid.substring(0, min(4, uid.length))}'
        : name;
  } catch (_) {
    return 'Player ${uid.substring(0, min(4, uid.length))}';
  }
});

void _showDone(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.green.shade700),
    );
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String body,
  String action,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => popDialog(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => popDialog(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result == true;
}

// Calls a function and shows the outcome where it is seen at once. A round dated outside the tournament's
// dates is refused by the server until the admin agrees to widen them, so that one refusal becomes a
// question and a retry. Returns whether the call went through.
Future<bool> _call(
  BuildContext context,
  String name,
  Map<String, Object?> payload, {
  String? done,
}) async {
  try {
    try {
      await _functions.httpsCallable(name).call(payload);
    } on FirebaseFunctionsException catch (e) {
      final needsAgreement =
          e.code == 'failed-precondition' &&
          (e.message ?? '').contains('extendTournamentDates');
      if (!needsAgreement || !context.mounted) rethrow;
      final agreed = await _confirm(
        context,
        'Widen the tournament dates?',
        'This date is outside the tournament dates. Widen them to include it? Everyone is told.',
        'Widen and continue',
      );
      if (!agreed) return false;
      await _functions.httpsCallable(name).call({
        ...payload,
        'extendTournamentDates': true,
      });
    }
    if (context.mounted && done != null) _showDone(context, done);
    return true;
  } on FirebaseFunctionsException catch (e) {
    if (context.mounted) showErrorMessage(context, friendlyError(e));
    return false;
  }
}

class RoundsSection extends StatefulWidget {
  const RoundsSection({
    super.key,
    required this.tournamentId,
    required this.uid,
    required this.canEdit,
  });

  final String tournamentId;
  final String uid;
  final bool canEdit;

  @override
  State<RoundsSection> createState() => _RoundsSectionState();
}

class _RoundsSectionState extends State<RoundsSection> {
  bool _busy = false;

  CollectionReference<Map<String, dynamic>> get _rounds => FirebaseFirestore
      .instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('rounds');

  Future<void> _add() async {
    // A new round starts on the first tournament day that has no round yet.
    var suggested = '';
    try {
      final tournament = FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId);
      final results = await Future.wait([tournament.get(), _rounds.get()]);
      final t = (results[0] as DocumentSnapshot<Map<String, dynamic>>).data();
      final existing = (results[1] as QuerySnapshot<Map<String, dynamic>>).docs.map((d) => '${d.data()['date']}');
      suggested = suggestRoundDate(t?['startDate'] as String?, t?['endDate'] as String?, existing);
    } catch (_) {
      // No suggestion is fine: the date starts empty.
    }
    if (!mounted) return;
    final values = await Navigator.of(context).push<_RoundValues>(
      MaterialPageRoute(builder: (_) => _RoundDialog(suggestedDate: suggested)),
    );
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    await _call(context, 'createRound', {
      'tournamentId': widget.tournamentId,
      ...values.toPayload(),
    }, done: 'Round added.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Rounds', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          widget.canEdit
              ? 'One playing day each. Add rounds any time, even after the tournament has started.'
              : 'The playing days, and who you play with.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (widget.canEdit)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add),
              label: const Text('Add a round'),
            ),
          ),
        const SizedBox(height: 8),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _rounds.orderBy('number').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(
                '${snapshot.error}',
                style: TextStyle(color: theme.colorScheme.error),
              );
            }
            // Play order: by date, then the order they were added. The label 'Round N' is the position in this
            // order, so a round added later for an earlier day slots in without renaming the others.
            final docs = [...(snapshot.data?.docs ?? [])]
              ..sort((a, b) {
                final byDate = '${a.data()['date']}'.compareTo(
                  '${b.data()['date']}',
                );
                if (byDate != 0) return byDate;
                return ((a.data()['number'] as num?) ?? 0).compareTo(
                  (b.data()['number'] as num?) ?? 0,
                );
              });
            if (docs.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No rounds yet.'),
              );
            }
            return Column(
              children: [
                for (var i = 0; i < docs.length; i++)
                  _RoundCard(
                    key: ValueKey(docs[i].id),
                    position: i + 1,
                    tournamentId: widget.tournamentId,
                    roundId: docs[i].id,
                    data: docs[i].data(),
                    uid: widget.uid,
                    canEdit: widget.canEdit,
                    otherOpenRounds: openChooseRounds(
                      docs
                          .where((d) => d.id != docs[i].id)
                          .map((d) => d.data()),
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

class _RoundCard extends StatefulWidget {
  const _RoundCard({
    super.key,
    required this.position,
    required this.tournamentId,
    required this.roundId,
    required this.data,
    required this.uid,
    required this.canEdit,
    this.otherOpenRounds = 0,
  });

  // 1-based place in play order, shown as 'Round N' when the round has no name.
  final int position;
  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> data;
  final String uid;
  final bool canEdit;
  final int otherOpenRounds;

  @override
  State<_RoundCard> createState() => _RoundCardState();
}

class _RoundCardState extends State<_RoundCard> {
  bool _busy = false;

  DocumentReference<Map<String, dynamic>> get _tournament => FirebaseFirestore
      .instance
      .collection('tournaments')
      .doc(widget.tournamentId);

  DocumentReference<Map<String, dynamic>> get _round =>
      _tournament.collection('rounds').doc(widget.roundId);

  Map<String, dynamic>? get _course => widget.data['course'] == null
      ? null
      : Map<String, dynamic>.from(widget.data['course'] as Map);
  int get _maxGroupSize => (widget.data['maxGroupSize'] as num?)?.toInt() ?? 4;
  int get _firstHole => (widget.data['firstHole'] as num?)?.toInt() ?? 1;
  int get _holesPlanned => (widget.data['holesPlanned'] as num?)?.toInt() ?? 18;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editSettings() async {
    // Once any score exists the server refuses course and holes changes, so find out first and lock those controls
    // instead of letting the organizer do the work and lose it on Save. If the check fails the controls stay open
    // and the server still has the final say.
    var hasScores = false;
    try {
      final scores = await FirebaseFirestore.instance
          .collection('tournaments')
          .doc(widget.tournamentId)
          .collection('rounds')
          .doc(widget.roundId)
          .collection('scores')
          .limit(1)
          .get();
      hasScores = scores.docs.isNotEmpty;
    } catch (_) {}
    if (!mounted) return;
    final values = await Navigator.of(context).push<_RoundValues>(
      MaterialPageRoute(
        builder: (_) =>
            _RoundDialog(initial: widget.data, hasScores: hasScores),
      ),
    );
    if (values == null || !mounted) return;
    await _run(() async {
      await _call(context, 'updateRound', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        // The course is included only when it was entered, edited or removed on the page.
        ...values.toPayload(),
      }, done: 'Round updated.');
    });
  }

  // Replace the groups from the roster: everyone not withdrawn, in groups of at most the round's size.
  Future<void> _fill({required bool randomize, required bool hasGroups}) async {
    if (hasGroups) {
      final ok = await _confirm(
        context,
        'Replace the groups?',
        'The current groups, with their tee times, are replaced by new ones.',
        'Replace',
      );
      if (!ok || !mounted) return;
    }
    await _run(() async {
      final roster = await _tournament.collection('players').get();
      // In the order they joined (the roster comes back sorted by id, which is no order a person would expect).
      final joined = [
        for (final doc in roster.docs)
          if (doc.data()['withdrawn'] != true) doc,
      ]..sort((x, y) {
          final a = x.data()['joinedAt'];
          final b = y.data()['joinedAt'];
          if (a is Timestamp && b is Timestamp) return a.compareTo(b);
          return a is Timestamp ? -1 : (b is Timestamp ? 1 : 0);
        });
      final ids = [for (final doc in joined) doc.id];
      if (ids.isEmpty) {
        if (mounted) {
          showErrorMessage(context, 'There is nobody on the roster yet.');
        }
        return;
      }
      if (randomize) ids.shuffle(Random());
      final chunks = evenChunks(ids, _maxGroupSize);
      if (!mounted) return;
      await _call(context, 'setGroups', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'groups': [
          for (final chunk in chunks) {'playerIds': chunk},
        ],
      }, done: '${chunks.length} group${chunks.length == 1 ? '' : 's'} set.');
    });
  }

  Future<void> _clear() async {
    final ok = await _confirm(
      context,
      'Remove all groups?',
      'Every group in this round is removed.',
      'Remove',
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await _call(context, 'setGroups', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'groups': <Object?>[],
      }, done: 'Groups removed.');
    });
  }

  // The group payload the server takes, rebuilt from what is stored.
  Map<String, Object?> _groupPayload(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final teeTime = data['teeTime'];
    // Matches inside the group. When the group has none stored the key is left out, which keeps whatever the server has.
    final matches = data['matches'];
    return {
      'id': doc.id,
      'playerIds': List<String>.from(data['playerIds'] as List),
      'teeHole': (data['teeHole'] as num).toInt(),
      'teeTime': teeTime is Timestamp
          ? teeTime.toDate().toUtc().toIso8601String()
          : null,
      if (matches is List)
        'matches': [
          for (final m in matches)
            {
              'id': (m as Map)['id'],
              'sides': [
                for (final side in m['sides'] as List)
                  {
                    'playerIds': List<String>.from(
                      (side as Map)['playerIds'] as List,
                    ),
                  },
              ],
            },
        ],
    };
  }

  // Who plays whom inside one group (match play only).
  Future<void> _editMatches(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> groups,
    int index,
  ) async {
    final doc = groups[index];
    final playerIds = List<String>.from(doc.data()['playerIds'] as List);
    final names = await Future.wait([for (final id in playerIds) playerNameOf(id)]);
    if (!mounted) return;
    final existing = [
      for (final m in (doc.data()['matches'] as List?) ?? const []) Map<String, dynamic>.from(m as Map),
    ];
    final matches = await showDialog<List<Map<String, Object?>>>(
      context: context,
      builder: (_) => MatchesDialog(playerIds: playerIds, names: names, existing: existing),
    );
    if (matches == null || !mounted) return;
    await _run(() async {
      final payload = [for (final g in groups) _groupPayload(g)];
      payload[index] = {...payload[index], 'matches': matches};
      await _call(context, 'setGroups', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'groups': payload,
      }, done: 'Matches saved.');
    });
  }

  // Who plays together as a side inside one group (best ball).
  Future<void> _editSides(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> groups,
    int index,
  ) async {
    final doc = groups[index];
    final playerIds = List<String>.from(doc.data()['playerIds'] as List);
    final names = await Future.wait([for (final id in playerIds) playerNameOf(id)]);
    if (!mounted) return;
    final existing = [
      for (final s in (doc.data()['teamSides'] as List?) ?? const []) Map<String, dynamic>.from(s as Map),
    ];
    final sides = await showDialog<List<Map<String, Object?>>>(
      context: context,
      builder: (_) => SidesDialog(playerIds: playerIds, names: names, existing: existing),
    );
    if (sides == null || !mounted) return;
    await _run(() async {
      final payload = [for (final g in groups) _groupPayload(g)];
      payload[index] = {...payload[index], 'teamSides': sides};
      await _call(context, 'setGroups', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'groups': payload,
      }, done: 'Sides saved.');
    });
  }

  Future<void> _editGroup(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> groups,
    int index,
  ) async {
    final doc = groups[index];
    final edit = await showDialog<_GroupEdit>(
      context: context,
      builder: (_) => _GroupDialog(
        roundDate: widget.data['date'] as String,
        firstHole: _firstHole,
        lastHole: _firstHole + _holesPlanned - 1,
        skipped: List<int>.from(
          ((widget.data['skippedHoles'] as List?) ?? []).map(
            (h) => (h as num).toInt(),
          ),
        ),
        initialHole: (doc.data()['teeHole'] as num).toInt(),
        initialTeeTime: (doc.data()['teeTime'] as Timestamp?)
            ?.toDate()
            .toLocal(),
      ),
    );
    if (edit == null || !mounted) return;
    await _run(() async {
      final payload = [for (final g in groups) _groupPayload(g)];
      payload[index] = {
        ...payload[index],
        'teeHole': edit.teeHole,
        'teeTime': edit.teeTimeIso,
      };
      await _call(context, 'setGroups', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'groups': payload,
      }, done: 'Group ${index + 1} updated.');
    });
  }

  String _title() {
    final name = widget.data['name'];
    return name is String && name.isNotEmpty
        ? name
        : 'Round ${widget.position}';
  }

  Future<void> _delete() async {
    final ok = await _confirm(
      context,
      'Delete this round?',
      'The round and its groups are removed, and everyone is told. This cannot be undone.',
      'Delete',
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await _call(context, 'deleteRound', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
      }, done: 'Round deleted.');
    });
  }

  // Only the holes this round plays count towards par: the course may list 18 while the round is a front or back nine.
  String _courseText() =>
      courseLine(_course, firstHole: _firstHole, holesPlanned: _holesPlanned);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = (widget.data['status'] as String?) ?? 'scheduled';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_title()} · ${widget.data['date']}',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text(status), visualDensity: VisualDensity.compact),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${HolesChoice.label(_holesPlanned, _firstHole)} · groups of up to $_maxGroupSize\n'
              'Course: ${_courseText()}',
              style: theme.textTheme.bodyMedium,
            ),
            if (recapReady(widget.data))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RoundRecapPage(
                        tournamentId: widget.tournamentId,
                        roundId: widget.roundId,
                        title: _title(),
                        uid: widget.uid,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.insights),
                  label: const Text('Round recap'),
                ),
              ),
            if (widget.canEdit)
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : _editSettings,
                    icon: const Icon(Icons.tune),
                    label: const Text('Round settings'),
                  ),
                  if (status == 'scheduled')
                    TextButton.icon(
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete'),
                    ),
                ],
              ),
            const Divider(height: 24),
            // Players can check in while the round is scheduled or live; an organizer can still fill it in afterwards.
            if (status == 'scheduled' ||
                status == 'live' ||
                (widget.canEdit && status != 'cancelled')) ...[
              CheckInPanel(
                tournamentId: widget.tournamentId,
                roundId: widget.roundId,
                round: widget.data,
                uid: widget.uid,
                canEdit: widget.canEdit,
              ),
              const Divider(height: 24),
            ],
            SkinsPanel(
              tournamentId: widget.tournamentId,
              roundId: widget.roundId,
              round: widget.data,
              uid: widget.uid,
              canEdit: widget.canEdit,
              otherOpenRounds: widget.otherOpenRounds,
            ),
            if ((widget.data['skins'] as Map?)?['enabled'] == true ||
                (widget.canEdit && status == 'scheduled'))
              const Divider(height: 24),
            MatchSettingsPanel(
              tournamentId: widget.tournamentId,
              roundId: widget.roundId,
              round: widget.data,
              canEdit: widget.canEdit,
            ),
            if (matchEnabled(widget.data) ||
                (widget.canEdit && (status == 'scheduled' || status == 'live')))
              const Divider(height: 24),
            if (!sideFormatOn(widget.data)) ...[
            StablefordSettingsPanel(
              tournamentId: widget.tournamentId,
              roundId: widget.roundId,
              round: widget.data,
              canEdit: widget.canEdit,
            ),
            if (stablefordOn(widget.data) || (widget.canEdit && (status == 'scheduled' || status == 'live')))
              const Divider(height: 24),
            BestBallSettingsPanel(
              tournamentId: widget.tournamentId,
              roundId: widget.roundId,
              round: widget.data,
              canEdit: widget.canEdit,
            ),
            if (bestBallOn(widget.data) || (widget.canEdit && (status == 'scheduled' || status == 'live')))
              const Divider(height: 24),
            ],
            ...[
              SideFormatSettingsPanel(
                tournamentId: widget.tournamentId,
                roundId: widget.roundId,
                round: widget.data,
                canEdit: widget.canEdit,
              ),
              if (sideFormatOn(widget.data) || (widget.canEdit && (status == 'scheduled' || status == 'live')))
                const Divider(height: 24),
            ],
            RoundTeamPointsPanel(
              tournamentId: widget.tournamentId,
              roundId: widget.roundId,
              round: widget.data,
              canEdit: widget.canEdit,
            ),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _round.collection('groups').orderBy('order').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    '${snapshot.error}',
                    style: TextStyle(color: theme.colorScheme.error),
                  );
                }
                final groups = snapshot.data?.docs ?? [];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Groups (${groups.length})',
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        if (widget.canEdit)
                          PopupMenuButton<String>(
                            enabled: !_busy,
                            tooltip: 'Fill groups',
                            onSelected: (choice) {
                              if (choice == 'clear') {
                                _clear();
                              } else {
                                _fill(
                                  randomize: choice == 'random',
                                  hasGroups: groups.isNotEmpty,
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'order',
                                child: Text('Fill from the roster, in order'),
                              ),
                              const PopupMenuItem(
                                value: 'random',
                                child: Text('Fill from the roster, shuffled'),
                              ),
                              if (groups.isNotEmpty)
                                const PopupMenuItem(
                                  value: 'clear',
                                  child: Text('Remove all groups'),
                                ),
                            ],
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Set groups'),
                                  Icon(Icons.arrow_drop_down),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (groups.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          widget.canEdit
                              ? 'No groups yet. Use "Set groups" to fill them from the roster.'
                              : 'No groups yet.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    for (var i = 0; i < groups.length; i++)
                      _GroupTile(
                        order: (groups[i].data()['order'] as num).toInt(),
                        data: groups[i].data(),
                        uid: widget.uid,
                        tournamentId: widget.tournamentId,
                        roundId: widget.roundId,
                        groupId: groups[i].id,
                        round: widget.data,
                        canEdit: widget.canEdit,
                        onEdit: widget.canEdit && !_busy
                            ? () => _editGroup(groups, i)
                            : null,
                        onMatches: widget.canEdit &&
                                !_busy &&
                                matchEnabled(widget.data) &&
                                !sideFormatOn(widget.data) &&
                                (status == 'scheduled' || status == 'live')
                            ? () => _editMatches(groups, i)
                            : null,
                        onSides: widget.canEdit &&
                                !_busy &&
                                (bestBallOn(widget.data) || sideFormatOn(widget.data)) &&
                                (status == 'scheduled' || status == 'live')
                            ? () => _editSides(groups, i)
                            : null,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({
    required this.order,
    required this.data,
    required this.uid,
    required this.onEdit,
    required this.onMatches,
    required this.onSides,
    required this.tournamentId,
    required this.roundId,
    required this.groupId,
    required this.round,
    required this.canEdit,
  });

  final int order;
  final Map<String, dynamic> data;
  final String uid;
  final VoidCallback? onEdit;
  final VoidCallback? onMatches;
  final VoidCallback? onSides;
  final String tournamentId;
  final String roundId;
  final String groupId;
  final Map<String, dynamic> round;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final playerIds = List<String>.from(data['playerIds'] as List);
    final mine = playerIds.contains(uid);
    final teeTime = data['teeTime'];
    final tee = teeTime is Timestamp
        ? TimeOfDay.fromDateTime(teeTime.toDate().toLocal()).format(context)
        : null;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: mine
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          ListTile(
            dense: true,
            title: Text(
              'Group $order${mine ? ' (your group)' : ''}',
              style: theme.textTheme.titleSmall,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    tee == null
                        ? 'No tee time'
                        : 'Tee time $tee (this phone\'s time)',
                    'starts on hole ${data['teeHole']}',
                  ].join(' · '),
                ),
                FutureBuilder<List<String>>(
                  future: Future.wait([
                    for (final id in playerIds) playerNameOf(id),
                  ]),
                  builder: (context, snapshot) {
                    final names = snapshot.data;
                    if (names == null) return const Text('...');
                    return Text(
                      [
                        for (var i = 0; i < names.length; i++)
                          playerIds[i] == uid ? '${names[i]} (you)' : names[i],
                      ].join(', '),
                    );
                  },
                ),
              ],
            ),
            isThreeLine: true,
            trailing: onEdit == null
                ? null
                : IconButton(
                    tooltip: 'Edit tee time and start hole',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: onEdit,
                  ),
          ),
          if (matchEnabled(round) && !sideFormatOn(round) && (onMatches != null || (data['matches'] as List?)?.isNotEmpty == true))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: _GroupMatches(playerIds: playerIds, matches: data['matches'], uid: uid, onEdit: onMatches),
            ),
          if ((bestBallOn(round) || sideFormatOn(round)) && (onSides != null || (data['teamSides'] as List?)?.isNotEmpty == true))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: GroupSides(playerIds: playerIds, sides: data['teamSides'], onEdit: onSides),
            ),
          // In a one-ball round the matches are the sides themselves, paired in the order they are listed.
          if (matchEnabled(round) && sideFormatOn(round) && ((data['teamSides'] as List?)?.length ?? 0) >= 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(((data['teamSides'] as List).length >= 4) ? 'Match play: side 1 plays side 2, side 3 plays side 4.' : 'Match play: side 1 plays side 2.', style: Theme.of(context).textTheme.bodySmall),
            ),
          // A group's own skins game: the people in the group, and the organizers, see and answer it.
          if ((mine || canEdit) && round['status'] != 'cancelled' && (!sideFormatOn(round) || round['hasGroupSkins'] == true))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: GroupSkinsPanel(
                tournamentId: tournamentId,
                roundId: roundId,
                groupId: groupId,
                round: round,
                playerIds: playerIds,
                uid: uid,
                canEdit: canEdit,
              ),
            ),
        ],
      ),
    );
  }
}

// The matches set inside one group: "Match 1: Alex v Sam", and a button for the organizer to change them.
class _GroupMatches extends StatelessWidget {
  const _GroupMatches({required this.playerIds, required this.matches, required this.uid, required this.onEdit});

  final List<String> playerIds;
  final Object? matches;
  final String uid;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final list = [for (final m in (matches as List?) ?? const []) Map<String, dynamic>.from(m as Map)];
    return FutureBuilder<List<String>>(
      future: Future.wait([for (final id in playerIds) playerNameOf(id)]),
      builder: (context, snapshot) {
        final names = snapshot.data;
        String name(String id) {
          final i = playerIds.indexOf(id);
          return names == null || i < 0 ? '...' : names[i];
        }

        List<String> side(Map<String, dynamic> m, int i) => [
          for (final id in ((m['sides'] as List)[i] as Map)['playerIds'] as List) name('$id'),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (list.isEmpty)
              Text('No matches set in this group.', style: Theme.of(context).textTheme.bodySmall)
            else
              for (var i = 0; i < list.length; i++)
                Text('Match ${i + 1}: ${matchTitle(side(list[i], 0), side(list[i], 1))}'),
            if (onEdit != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: onEdit, icon: const Icon(Icons.sports_golf), label: Text(list.isEmpty ? 'Set matches' : 'Change matches')),
              ),
          ],
        );
      },
    );
  }
}

// What the add-round and round-settings page hands back.
class _RoundValues {
  const _RoundValues({
    required this.name,
    required this.date,
    required this.holesKey,
    required this.maxGroupSize,
    required this.courseChanged,
    this.course,
    this.courseSourceRef,
  });

  // Empty means no name (the app then shows 'Round N'); sent as null, which also clears an old name.
  final String name;
  final String date;
  final String holesKey;
  final int maxGroupSize;
  // True when the course was entered, edited or cleared here; an untouched course is left alone (it is frozen once a
  // score exists). [course] is then the new course, or null to clear it.
  final bool courseChanged;
  final Map<String, Object?>? course;
  // Where a looked-up course came from (see CoursePage); sent with the course so the round can record it.
  final String? courseSourceRef;

  Map<String, Object?> toPayload() {
    final holes = HolesChoice.fromKey(holesKey);
    return {
      'name': name.trim().isEmpty ? null : name.trim(),
      'date': date,
      'holesPlanned': holes.holesPlanned,
      'firstHole': holes.firstHole,
      'maxGroupSize': maxGroupSize,
      if (courseChanged) 'course': course,
      if (courseChanged && course != null && courseSourceRef != null)
        'courseSourceRef': courseSourceRef,
    };
  }
}

class _RoundDialog extends StatefulWidget {
  const _RoundDialog({this.initial, this.hasScores = false, this.suggestedDate = ''});

  // The date a new round starts with (the first tournament day with no round).
  final String suggestedDate;

  // The round being edited, or null when adding one.
  final Map<String, dynamic>? initial;

  // True once a score has been entered: the course and the holes in play are then fixed.
  final bool hasScores;

  @override
  State<_RoundDialog> createState() => _RoundDialogState();
}

class _RoundDialogState extends State<_RoundDialog> {
  late final _name = TextEditingController(
    text: (widget.initial?['name'] as String?) ?? '',
  );
  late final _date = TextEditingController(
    text: (widget.initial?['date'] as String?) ?? widget.suggestedDate,
  );
  late String _holes = HolesChoice.keyOf(
    (widget.initial?['holesPlanned'] as num?)?.toInt() ?? 18,
    (widget.initial?['firstHole'] as num?)?.toInt() ?? 1,
  );
  late int _size = (widget.initial?['maxGroupSize'] as num?)?.toInt() ?? 4;
  // The course: a new round starts on the made-up sample course (so a round can be tried without typing a course);
  // an existing round keeps its own until it is changed here.
  late Map? _course = widget.initial == null
      ? sampleCourse()
      : widget.initial?['course'] as Map?;
  late bool _courseChanged = widget.initial == null;
  String? _courseSourceRef;
  String? _error;

  @override
  void initState() {
    super.initState();
    // The message about a missing date goes away as soon as a date is picked.
    _date.addListener(() {
      if (_error != null && DateField.parse(_date.text) != null) {
        setState(() => _error = null);
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _editCourse() async {
    final result = await Navigator.of(context).push<Map<String, Object?>>(
      MaterialPageRoute(builder: (_) => CoursePage(initial: _course)),
    );
    if (result == null || !mounted) return;
    final ref = result['courseSourceRef'] as String?;
    setState(() {
      _course = {...result}..remove('courseSourceRef');
      _courseSourceRef = ref;
      _courseChanged = true;
    });
  }

  void _save() {
    if (DateField.parse(_date.text) == null) {
      setState(() => _error = 'Pick the date of the round');
      return;
    }
    popDialog(
      context,
      _RoundValues(
        name: _name.text,
        date: _date.text.trim(),
        holesKey: _holes,
        maxGroupSize: _size,
        courseChanged: _courseChanged,
        course: _course == null ? null : Map<String, Object?>.from(_course!),
        courseSourceRef: _courseSourceRef,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saveLabel = widget.initial == null ? 'Add round' : 'Save';
    final holes = HolesChoice.fromKey(_holes);
    final isSample = _course?['name'] == 'Sample Course';
    // A full page, not a dialog: on a phone the keyboard left a dialog almost no room. The Save action also sits
    // in the app bar so it is always on screen, even with the keyboard open. The course has its own page.
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close),
          onPressed: () => popDialog(context),
        ),
        title: Text(widget.initial == null ? 'Add a round' : 'Round settings'),
        actions: [TextButton(onPressed: _save, child: Text(saveLabel))],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                TextField(
                  controller: _name,
                  maxLength: 40,
                  decoration: const InputDecoration(
                    labelText: 'Name (optional)',
                    hintText: 'Practice, Friday AM...',
                  ),
                ),
                DateField(controller: _date, label: 'Date (required)'),
                const SizedBox(height: 16),
                const Text('Holes'),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: '18', label: Text('18')),
                    ButtonSegment(value: 'front', label: Text('Front 9')),
                    ButtonSegment(value: 'back', label: Text('Back 9')),
                  ],
                  selected: {_holes},
                  onSelectionChanged: widget.hasScores
                      ? null
                      : (s) => setState(() => _holes = s.first),
                ),
                if (widget.hasScores)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'A score has been entered, so the course and the holes in play are fixed.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: _size,
                  decoration: const InputDecoration(labelText: 'Largest group'),
                  items: [
                    for (var n = 1; n <= 8; n++)
                      DropdownMenuItem(
                        value: n,
                        child: Text(n == 1 ? '1 player' : '$n players'),
                      ),
                  ],
                  onChanged: (n) => setState(() => _size = n ?? 4),
                ),
                const SizedBox(height: 24),
                Text('Course', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(
                      courseLine(
                        _course,
                        firstHole: holes.firstHole,
                        holesPlanned: holes.holesPlanned,
                      ),
                    ),
                    subtitle: Text(
                      _course == null
                          ? 'Enter the holes, tees and ratings on the course page.'
                          : isSample
                          ? 'A made-up course for testing. Enter your own to play a real course.'
                          : 'Pars, hole rankings, tees and yardage.',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: widget.hasScores ? null : _editCourse,
                      child: Text(_course == null ? 'Enter' : 'Edit'),
                    ),
                  ),
                ),
                if (_course != null && !widget.hasScores)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() {
                        _course = null;
                        _courseChanged = true;
                      }),
                      child: const Text('Remove the course'),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _save, child: Text(saveLabel)),
                // Room to scroll the last field above the keyboard.
                SizedBox(
                  height: MediaQuery.of(context).viewInsets.bottom > 0 ? 24 : 0,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupEdit {
  const _GroupEdit(this.teeTimeIso, this.teeHole);

  final String? teeTimeIso;
  final int teeHole;
}

// Tee time and starting hole for one group. A different starting hole is a shotgun start.
class _GroupDialog extends StatefulWidget {
  const _GroupDialog({
    required this.roundDate,
    required this.firstHole,
    required this.lastHole,
    required this.skipped,
    required this.initialHole,
    required this.initialTeeTime,
  });

  final String roundDate;
  final int firstHole;
  final int lastHole;
  final List<int> skipped;
  final int initialHole;
  final DateTime? initialTeeTime;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late TimeOfDay? _time = widget.initialTeeTime == null
      ? null
      : TimeOfDay.fromDateTime(widget.initialTeeTime!);
  late int _hole = widget.initialHole;

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 8, minute: 0),
    );
    if (picked != null) setState(() => _time = picked);
  }

  @override
  Widget build(BuildContext context) {
    final holes = [
      for (var h = widget.firstHole; h <= widget.lastHole; h++)
        if (!widget.skipped.contains(h)) h,
    ];
    return AlertDialog(
      title: const Text('Tee time and start hole'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    _time == null ? 'Set a tee time' : _time!.format(context),
                  ),
                ),
                if (_time != null)
                  TextButton(
                    onPressed: () => setState(() => _time = null),
                    child: const Text('No tee time'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'On ${widget.roundDate}, in this phone\'s time zone.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: holes.contains(_hole) ? _hole : holes.first,
              decoration: const InputDecoration(labelText: 'Starts on hole'),
              items: [
                for (final h in holes)
                  DropdownMenuItem(value: h, child: Text('Hole $h')),
              ],
              onChanged: (h) => setState(() => _hole = h ?? widget.firstHole),
            ),
            const SizedBox(height: 4),
            Text(
              'Any hole other than ${widget.firstHole} is a shotgun start: the group plays on from there and wraps around.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => popDialog(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => popDialog(
            context,
            _GroupEdit(
              _time == null
                  ? null
                  : teeTimeToIso(widget.roundDate, _time!.hour, _time!.minute),
              _hole,
            ),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
