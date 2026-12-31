import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../group_skins_panel.dart' show GroupSkinsDialog;
import '../skins_model.dart' show groupHasScores, money;
import '../skins_panel.dart' show sendCall;
import '../skins_tracker_model.dart';
import 'blocks.dart';
import 'rm_theme.dart';
import 'skins_card.dart' show SkinsFolded;
import 'skins_hub.dart' show FixLineupRow, OtherGroupsLink;

// A playing group's own skins game on the Games tab. Five stages, one card each: no game yet (Set up), answering (in or
// out, who has answered, the terms), locked (entries are in, waiting for scores), live and final (the same money tracker
// as the field's skins), and called off. The server decides everything (functions/src/groupSkins.ts); this reads its
// documents and calls it. A member sees their own group; an organizer sees every group. Never for a spectator.

class GroupSkinsGame extends StatelessWidget {
  const GroupSkinsGame({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.isAdmin, required this.inRound});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;
  final bool inRound;

  @override
  Widget build(BuildContext context) {
    if (!inRound && !isAdmin) return const SizedBox.shrink();
    final ref = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: ref.collection('groups').snapshots(),
      builder: (context, snap) {
        final groups = [
          for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            (id: d.id, order: (d.data()['order'] as num?)?.toInt() ?? 0, playerIds: [for (final p in (d.data()['playerIds'] as List?) ?? const []) '$p']),
        ]..sort((a, b) => a.order.compareTo(b.order));
        final mine = groups.where((g) => g.playerIds.contains(uid)).firstOrNull;
        final shown = isAdmin ? groups : [?mine];
        if (shown.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final g in shown)
              GroupSkinsCard(
                key: ValueKey(g.id),
                tournamentId: tournamentId,
                roundId: roundId,
                round: round,
                groupId: g.id,
                playerIds: g.playerIds,
                uid: uid,
                isAdmin: isAdmin,
                label: shown.length > 1 ? 'GROUP ${g.order} SKINS' : 'GROUP SKINS',
              ),
          ],
        );
      },
    );
  }
}

class GroupSkinsCard extends StatefulWidget {
  const GroupSkinsCard({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.round,
    required this.groupId,
    required this.playerIds,
    required this.uid,
    required this.isAdmin,
    required this.label,
    this.slim = false,
  });

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String groupId;
  final List<String> playerIds;
  final String uid;
  final bool isAdmin;
  final String label;
  // Only the Set up link, not a card (the field skins card is on screen and this is a side offer).
  final bool slim;

  @override
  State<GroupSkinsCard> createState() => _GroupSkinsCardState();
}

class _GroupSkinsCardState extends State<GroupSkinsCard> {
  late final DocumentReference<Map<String, dynamic>> _round = FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId);
  late final _game = _round.collection('groupSkins').doc(widget.groupId).snapshots();
  late final _entries = _round.collection('groupSkins').doc(widget.groupId).collection('entries').snapshots();
  late final _results = _round.collection('groupSkinsResults').doc(widget.groupId).snapshots();
  // Read only while there is no game: once the group has a score its skins can no longer be set up (the server refuses).
  late final _cards = widget.playerIds.isEmpty ? null : _round.collection('cards').where(FieldPath.documentId, whereIn: widget.playerIds).snapshots();

  bool _busy = false;

  bool get _member => widget.playerIds.contains(widget.uid);
  bool get _open {
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    return status == 'scheduled' || status == 'live';
  }

  Map<String, Object?> get _ids => {'tournamentId': widget.tournamentId, 'roundId': widget.roundId, 'groupId': widget.groupId};

  Future<void> _do(Future<bool> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(bool value, {String? playerId}) => _do(() => sendCall(context, 'setGroupSkinsEntry', {..._ids, 'in': value, 'playerId': ?playerId}, done: value ? 'In.' : 'Out.'));

  Future<void> _setUp(Map<String, dynamic>? game) async {
    final field = Map<String, dynamic>.from((widget.round['skins'] as Map?) ?? const {});
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => GroupSkinsDialog(
        current: game,
        // A new game starts from the field's terms when there are any, so the group sees the usual ones first.
        start: field['enabled'] == true ? field : {'scoring': (widget.round['scoring'] as Map?)?['handicapMode'] == 'gross' ? 'gross' : 'net'},
      ),
    );
    if (values == null || !mounted) return;
    await _do(() => sendCall(context, 'setGroupSkins', {..._ids, ...values}, done: values['enabled'] == false ? 'Group skins turned off.' : 'Group skins saved.'));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _game,
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final game = snap.data!.data();
        if (game == null) return _noGame(context);
        if (game['lockAtMs'] != null) return _locked(context, game);
        if (!_open) return const SizedBox.shrink();
        return _answering(context, game);
      },
    );
  }

  // Stage 1: nothing set up yet. Offered only before the group's first score.
  Widget _noGame(BuildContext context) {
    final rm = context.rm;
    final cards = _cards;
    if (!_open || cards == null) return const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: cards,
      builder: (context, snap) {
        if (!snap.hasData || groupHasScores(snap.data!.docs.map((d) => d.data()))) return const SizedBox.shrink();
        if (widget.slim) {
          return Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _busy ? null : () => _setUp(null), child: const Text('Set up group skins')));
        }
        return RmGameCard(
          color: rm.skins,
          title: widget.label,
          child: Row(
            children: [
              Expanded(child: Text('No game yet', style: TextStyle(color: rm.muted, fontSize: 14))),
              OutlinedButton(onPressed: _busy ? null : () => _setUp(null), child: const Text('Set up')),
            ],
          ),
        );
      },
    );
  }

  // Stage 2: before the group tees off. Answering, who has answered, the terms.
  Widget _answering(BuildContext context, Map<String, dynamic> game) {
    final rm = context.rm;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _entries,
      builder: (context, snap) {
        final answers = {for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
        final mineAnswer = answers[widget.uid];
        final answered = widget.playerIds.where(answers.containsKey).length;
        final inCount = widget.playerIds.where((id) => answers[id]?['in'] == true).length;
        final canEdit = _member || widget.isAdmin;
        return RmGameCard(
          color: rm.skins,
          title: widget.label,
          status: '$answered/${widget.playerIds.length} ANSWERED',
          child: WithNames(
            ids: widget.playerIds,
            uid: widget.uid,
            builder: (context, name, raw) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_terms(game), style: TextStyle(color: rm.muted, fontSize: 13)),
                if (_member) ...[
                  const SizedBox(height: 12),
                  if (mineAnswer == null)
                    Row(
                      children: [
                        Expanded(child: FilledButton(onPressed: _busy ? null : () => _answer(true), child: const Text("I'm in"))),
                        const SizedBox(width: 10),
                        Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _answer(false), child: const Text("I'm out"))),
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            mineAnswer['byAdmin'] == true ? "The organizer has you ${mineAnswer['in'] == true ? 'IN' : 'OUT'}" : "You're ${mineAnswer['in'] == true ? 'IN' : 'OUT'}",
                            style: TextStyle(color: mineAnswer['in'] == true ? rm.score : rm.text, fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (mineAnswer['byAdmin'] != true) TextButton(onPressed: _busy ? null : () => _answer(mineAnswer['in'] != true), child: Text(mineAnswer['in'] == true ? 'Switch to out' : 'Switch to in')),
                      ],
                    ),
                  const SizedBox(height: 2),
                  Text("Locks at your group's first score.", style: TextStyle(color: rm.muted, fontSize: 11)),
                ],
                const SizedBox(height: 12),
                ScrollChips(
                  alignStart: true,
                  children: [for (final id in widget.playerIds) _AnswerChip(label: name(id), answer: answers[id], onPick: widget.isAdmin && id != widget.uid && !_busy ? (v) => _answer(v, playerId: id) : null)],
                ),
                if (inCount < 2) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Needs two players in.', style: TextStyle(color: rm.muted, fontSize: 12))),
                if (canEdit) Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _busy ? null : () => _setUp(game), child: const Text('Change terms'))),
              ],
            ),
          ),
        );
      },
    );
  }

  // Stages 3 to 5: locked, live, final, or called off.
  Widget _locked(BuildContext context, Map<String, dynamic> game) {
    final rm = context.rm;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _results,
      builder: (context, snap) {
        final data = snap.data?.data();
        Widget note(String status, String text) => RmGameCard(color: rm.skins, title: widget.label, status: status, child: Text(text, style: TextStyle(color: rm.muted, fontSize: 14)));
        if (data == null) return note('LOCKED', 'Entries are in. Results come with the next scores.');
        if (data['status'] == 'calledOff') {
          return RmGameCard(
            color: rm.skins,
            title: widget.label,
            status: 'CALLED OFF',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Fewer than two players were in. Nobody owes anything.', style: TextStyle(color: rm.muted, fontSize: 14)),
                if (widget.isAdmin) ...[const SizedBox(height: 10), FixLineupRow(tournamentId: widget.tournamentId, roundId: widget.roundId, groupId: widget.groupId, playerIds: widget.playerIds, uid: widget.uid)],
              ],
            ),
          );
        }
        if (data['status'] == 'cancelled') return note('CANCELLED', 'Entries returned.');
        return SkinsFolded(
          tracker: SkinsTracker.from(data, data),
          uid: widget.uid,
          showMoney: true,
          label: widget.label,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isAdmin) ...[
                FixLineupRow(tournamentId: widget.tournamentId, roundId: widget.roundId, groupId: widget.groupId, playerIds: widget.playerIds, uid: widget.uid),
                const SizedBox(height: 10),
              ],
              OtherGroupsLink(tournamentId: widget.tournamentId, roundId: widget.roundId, uid: widget.uid, isAdmin: widget.isAdmin, mineGroupId: widget.groupId),
            ],
          ),
        );
      },
    );
  }

  // "$5 · net · ties wash": just the terms.
  String _terms(Map<String, dynamic> game) {
    final cents = (game['entryCents'] as num?)?.toInt();
    final net = game['scoring'] == 'net';
    final lowGross = net && game['grossBreaksTie'] == true;
    final carry = game['carryOver'] == true;
    return [
      if (cents != null) money(cents),
      net ? 'Net' : 'Gross',
      lowGross ? 'low gross breaks ties' : (carry ? 'ties carry over' : 'ties wash'),
    ].join(' \u00B7 ');
  }
}

// One player's answer: in (green), out (grey) or none yet (outline). An organizer taps it to answer for them.
class _AnswerChip extends StatelessWidget {
  const _AnswerChip({required this.label, required this.answer, required this.onPick});
  final String label;
  final Map<String, dynamic>? answer;
  final void Function(bool value)? onPick;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final isIn = answer?['in'] == true;
    final none = answer == null;
    final color = none ? rm.muted : (isIn ? rm.score : rm.muted);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: none ? null : color.withValues(alpha: isIn ? 0.2 : 0.12),
        border: none ? Border.all(color: rm.line) : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: '  ${none ? '?' : (isIn ? 'IN' : 'OUT')}'),
        ]),
        style: TextStyle(color: isIn ? Color.lerp(color, Colors.white, 0.4) : rm.muted, fontSize: 13),
      ),
    );
    if (onPick == null) return chip;
    return PopupMenuButton<bool>(
      tooltip: 'Answer for $label',
      onSelected: onPick,
      itemBuilder: (_) => const [PopupMenuItem(value: true, child: Text('In')), PopupMenuItem(value: false, child: Text('Out'))],
      child: chip,
    );
  }
}

/// A nudge at the top of the Hole tab until you have answered your group's skins: "Group skins: in or out?" with the two
/// answers. It goes away once you answer, once the group has a score (the game locks) or when there is no game.
class GroupSkinsBanner extends StatelessWidget {
  const GroupSkinsBanner({super.key, required this.tournamentId, required this.roundId, required this.round, required this.groupId, required this.uid});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String groupId;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final status = (round['status'] as String?) ?? 'scheduled';
    if (status != 'scheduled' && status != 'live') return const SizedBox.shrink();
    final ref = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('groupSkins').doc(groupId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, gameSnap) {
        final game = gameSnap.data?.data();
        if (game == null || game['lockAtMs'] != null) return const SizedBox.shrink();
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: ref.collection('entries').doc(uid).snapshots(),
          builder: (context, entrySnap) {
            if (!entrySnap.hasData || entrySnap.data!.exists) return const SizedBox.shrink();
            Future<void> answer(bool value) => sendCall(context, 'setGroupSkinsEntry', {'tournamentId': tournamentId, 'roundId': roundId, 'groupId': groupId, 'in': value}, done: value ? 'In.' : 'Out.');
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: rm.skins)),
              child: Row(
                children: [
                  Expanded(child: Text('Group skins: in or out?', style: TextStyle(color: rm.text, fontSize: 14, fontWeight: FontWeight.w700))),
                  TextButton(onPressed: () => answer(true), child: const Text('In')),
                  TextButton(onPressed: () => answer(false), child: const Text('Out')),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

