import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../dialog_utils.dart' show friendlyError;
import '../skins_model.dart' show money;
import '../skins_panel.dart' show sendCall;
import '../skins_tracker_model.dart';
import 'blocks.dart';
import 'group_skins_card.dart';
import 'rm_theme.dart';
import 'skins_card.dart';

// All the skins on the Games tab, in one place. The field's game and your playing group's game each have a full card; when
// both are on they fold into one short card (a line each) that opens a page with the two full cards, and each of those opens
// its detail. With only one game on, that game's full card is on the Games tab itself. Other groups' games sit behind a link
// in your group's detail: winners hole by hole for everyone, the money only for an organizer.

typedef GroupInfo = ({String id, int order, List<String> playerIds});

List<GroupInfo> _groupsOf(QuerySnapshot<Map<String, dynamic>>? snap) => [
      for (final d in snap?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
        (id: d.id, order: (d.data()['order'] as num?)?.toInt() ?? 0, playerIds: [for (final p in (d.data()['playerIds'] as List?) ?? const []) '$p']),
    ]..sort((a, b) => a.order.compareTo(b.order));

bool _playing(Map<String, dynamic> results) => results['status'] == 'live' || results['status'] == 'final';

// What the Other groups list shows: the games being played, and for an organizer the ones called off too (the ones to fix).
bool _listed(Map<String, dynamic> results, bool isAdmin) => _playing(results) || (isAdmin && results['status'] == 'calledOff');

class SkinsHub extends StatelessWidget {
  const SkinsHub({super.key, required this.tournamentId, required this.roundId, required this.round, required this.uid, required this.isAdmin, required this.inRound, required this.before});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String uid;
  final bool isAdmin;
  final bool inRound;
  // What the field card shows until there are results: the existing skins panel.
  final Widget before;

  DocumentReference<Map<String, dynamic>> get _round => FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId);

  Widget _field() => SkinsGame(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid, showMoney: inRound || isAdmin, before: before);

  @override
  Widget build(BuildContext context) {
    final fieldOn = (round['skins'] as Map?)?['enabled'] == true;
    // A spectator sees the field's game and nothing about groups.
    if (!inRound && !isAdmin) return fieldOn ? _field() : const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _round.collection('groups').snapshots(),
      builder: (context, groupSnap) {
        final groups = _groupsOf(groupSnap.data);
        final mine = groups.where((g) => g.playerIds.contains(uid)).firstOrNull;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _round.collection('groupSkinsResults').snapshots(),
          builder: (context, resultSnap) {
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _round.collection('groupSkins').snapshots(),
              builder: (context, gameSnap) {
                final gameIds = {for (final d in gameSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id};
                final playingIds = {for (final d in resultSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) if (_playing(d.data())) d.id};
                final myGame = mine != null && gameIds.contains(mine.id);
                final others = playingIds.where((id) => id != mine?.id).length;
                final groupActive = myGame || others > 0;
                final myCard = mine == null
                    ? null
                    : GroupSkinsCard(
                        key: ValueKey('group-${mine.id}'),
                        tournamentId: tournamentId,
                        roundId: roundId,
                        round: round,
                        groupId: mine.id,
                        playerIds: mine.playerIds,
                        uid: uid,
                        isAdmin: isAdmin,
                        label: 'GROUP SKINS',
                      );
                final browse = (!myGame && others > 0)
                    ? OtherGroupsCard(tournamentId: tournamentId, roundId: roundId, uid: uid, isAdmin: isAdmin, mineGroupId: mine?.id, count: others)
                    : null;
                // Your group's section: its card, and a way into the other groups when you have no game of your own.
                final groupSection = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [?myCard, ?browse]);

                if (fieldOn && groupActive) {
                  return _Folded(
                    tournamentId: tournamentId,
                    roundId: roundId,
                    uid: uid,
                    mine: myGame ? mine : null,
                    othersCount: others,
                    open: _open,
                    pageBuilder: (_) => SkinsPage(children: [_field(), groupSection]),
                  );
                }
                if (fieldOn) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _field(),
                    if (mine != null)
                      GroupSkinsCard(key: ValueKey('slim-${mine.id}'), tournamentId: tournamentId, roundId: roundId, round: round, groupId: mine.id, playerIds: mine.playerIds, uid: uid, isAdmin: isAdmin, label: 'GROUP SKINS', slim: true),
                  ]);
                }
                if (groupActive) return groupSection;
                // Nothing on yet: a player offers it for their group, an organizer for any group.
                return GroupSkinsGame(tournamentId: tournamentId, roundId: roundId, round: round, uid: uid, isAdmin: isAdmin, inRound: inRound);
              },
            );
          },
        );
      },
    );
  }

  bool get _open => round['status'] == 'scheduled' || round['status'] == 'live';
}

/// The page behind the short card: the field's full card, then your group's.
class SkinsPage extends StatelessWidget {
  const SkinsPage({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: const Text('SKINS', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: children),
    );
  }
}

// ---- the short card ---------------------------------------------------------------------------------------------------

class _Folded extends StatelessWidget {
  const _Folded({required this.tournamentId, required this.roundId, required this.uid, required this.mine, required this.othersCount, required this.open, required this.pageBuilder});

  final String tournamentId;
  final String roundId;
  final String uid;
  // Your group when it has a game; null when you only have other groups to look at.
  final GroupInfo? mine;
  final int othersCount;
  final bool open;
  final WidgetBuilder pageBuilder;

  DocumentReference<Map<String, dynamic>> get _round => FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId);

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return SkinsFoldedCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (c) => Theme(data: roundModeTheme(), child: pageBuilder(c)))),
      fieldResult: _FieldResult(tournamentId: tournamentId, roundId: roundId, uid: uid),
      groupLabel: mine == null ? 'Groups' : 'Your group',
      groupResult: mine == null
          ? Text('$othersCount ${othersCount == 1 ? 'game' : 'games'} on', style: TextStyle(color: rm.muted, fontSize: 14))
          : _GroupResult(round: _round, groupId: mine!.id, playerIds: mine!.playerIds, uid: uid, tournamentId: tournamentId, roundId: roundId, open: open),
    );
  }
}

/// The short card: a line for the field and a line for your group. Only layout; the lines come in as widgets, so it can be
/// checked on its own at any phone width.
class SkinsFoldedCard extends StatelessWidget {
  const SkinsFoldedCard({super.key, required this.onTap, required this.fieldResult, required this.groupLabel, required this.groupResult});
  final VoidCallback onTap;
  final Widget fieldResult;
  final String groupLabel;
  final Widget groupResult;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return RmGameCard(
      color: rm.skins,
      title: 'SKINS',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Line(label: 'Field', child: fieldResult),
          Container(height: 1, color: rm.line),
          _Line(label: groupLabel, child: groupResult),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w700))),
          const SizedBox(width: 12),
          // The result shrinks to fit rather than overflowing, whatever the phone width or the system font size.
          Expanded(child: Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: child))),
        ],
      ),
    );
  }
}

/// "+$11 · final", "4 skins · live": the short result for a skins tracker.
String skinsResultText(SkinsTracker t, String uid) {
  final mine = t.series.containsKey(uid);
  final what = t.moneyKnown
      ? (mine ? money(t.net[uid] ?? 0, signed: true) : 'not in')
      : '${t.totalSkins} ${t.totalSkins == 1 ? 'skin' : 'skins'}';
  return '$what \u00B7 ${t.isFinal ? 'final' : 'live'}';
}

Color _resultColor(SkinsTracker t, String uid, RmColors rm) {
  if (!t.moneyKnown || !t.series.containsKey(uid)) return rm.muted;
  final net = t.net[uid] ?? 0;
  return net > 0 ? rm.score : (net < 0 ? rm.bogey : rm.text);
}

class _FieldResult extends StatelessWidget {
  const _FieldResult({required this.tournamentId, required this.roundId, required this.uid});
  final String tournamentId;
  final String roundId;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final skins = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('skins');
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: skins.doc('field').snapshots(),
      builder: (context, fieldSnap) {
        final field = fieldSnap.data?.data();
        if (field == null || ((field['holes'] as List?) ?? const []).isEmpty) return Text('Not started', style: TextStyle(color: rm.muted, fontSize: 14));
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: skins.doc('fieldMoney').snapshots(),
          builder: (context, moneySnap) {
            final t = SkinsTracker.from(field, moneySnap.hasError ? null : moneySnap.data?.data());
            return Text(skinsResultText(t, uid), style: TextStyle(color: _resultColor(t, uid, rm), fontSize: 14, fontWeight: FontWeight.w700));
          },
        );
      },
    );
  }
}

/// Your group's line: in and out buttons until you answer, then where the game stands.
class _GroupResult extends StatefulWidget {
  const _GroupResult({required this.round, required this.groupId, required this.playerIds, required this.uid, required this.tournamentId, required this.roundId, required this.open});
  final DocumentReference<Map<String, dynamic>> round;
  final String groupId;
  final List<String> playerIds;
  final String uid;
  final String tournamentId;
  final String roundId;
  final bool open;

  @override
  State<_GroupResult> createState() => _GroupResultState();
}

class _GroupResultState extends State<_GroupResult> {
  bool _busy = false;

  Future<void> _answer(bool value) async {
    setState(() => _busy = true);
    try {
      await sendCall(context, 'setGroupSkinsEntry', {'tournamentId': widget.tournamentId, 'roundId': widget.roundId, 'groupId': widget.groupId, 'in': value}, done: value ? 'In.' : 'Out.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final game = widget.round.collection('groupSkins').doc(widget.groupId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: game.snapshots(),
      builder: (context, gameSnap) {
        final data = gameSnap.data?.data();
        if (data == null) return const SizedBox.shrink();
        if (data['lockAtMs'] != null) {
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: widget.round.collection('groupSkinsResults').doc(widget.groupId).snapshots(),
            builder: (context, resSnap) {
              final r = resSnap.data?.data();
              if (r == null) return Text('Locked', style: TextStyle(color: rm.muted, fontSize: 14));
              if (r['status'] == 'calledOff') return Text('Called off', style: TextStyle(color: rm.muted, fontSize: 14));
              if (r['status'] == 'cancelled') return Text('Cancelled', style: TextStyle(color: rm.muted, fontSize: 14));
              final t = SkinsTracker.from(r, r);
              return Text(skinsResultText(t, widget.uid), style: TextStyle(color: _resultColor(t, widget.uid, rm), fontSize: 14, fontWeight: FontWeight.w700));
            },
          );
        }
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: game.collection('entries').snapshots(),
          builder: (context, entrySnap) {
            final answers = {for (final d in entrySnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
            final mineAnswer = answers[widget.uid];
            if (mineAnswer == null && widget.playerIds.contains(widget.uid) && widget.open) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SkinsAnswerChip(label: "I'm in", filled: true, onTap: _busy ? null : () => _answer(true)),
                  const SizedBox(width: 6),
                  SkinsAnswerChip(label: 'Out', filled: false, onTap: _busy ? null : () => _answer(false)),
                ],
              );
            }
            final answered = widget.playerIds.where(answers.containsKey).length;
            final label = mineAnswer == null ? 'Set up' : (mineAnswer['in'] == true ? "You're in" : "You're out");
            return Text('$label \u00B7 $answered/${widget.playerIds.length}', style: TextStyle(color: mineAnswer?['in'] == true ? rm.score : rm.muted, fontSize: 14, fontWeight: FontWeight.w700));
          },
        );
      },
    );
  }
}

/// A small answer button for the short card.
class SkinsAnswerChip extends StatelessWidget {
  const SkinsAnswerChip({super.key, required this.label, required this.filled, required this.onTap});
  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: filled ? rm.score : null, border: filled ? null : Border.all(color: rm.line), borderRadius: BorderRadius.circular(9)),
        child: Text(label, style: TextStyle(color: filled ? rm.onAccent : rm.text, fontSize: 13, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

// ---- other groups -----------------------------------------------------------------------------------------------------

/// A card for someone with no game of their own (an organizer, or a player in a group without one): how many games are on.
class OtherGroupsCard extends StatelessWidget {
  const OtherGroupsCard({super.key, required this.tournamentId, required this.roundId, required this.uid, required this.isAdmin, required this.mineGroupId, required this.count});
  final String tournamentId;
  final String roundId;
  final String uid;
  final bool isAdmin;
  final String? mineGroupId;
  final int count;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return RmGameCard(
      color: rm.skins,
      title: 'GROUP SKINS',
      status: '$count ${count == 1 ? 'GAME' : 'GAMES'} ON',
      onTap: () => openOtherGroups(context, tournamentId: tournamentId, roundId: roundId, uid: uid, isAdmin: isAdmin, mineGroupId: mineGroupId),
      child: Text('See how each group is doing', style: TextStyle(color: rm.muted, fontSize: 14)),
    );
  }
}

/// A row at the bottom of your group's detail that opens the other groups' games. Nothing until another group has one.
class OtherGroupsLink extends StatelessWidget {
  const OtherGroupsLink({super.key, required this.tournamentId, required this.roundId, required this.uid, required this.isAdmin, required this.mineGroupId});
  final String tournamentId;
  final String roundId;
  final String uid;
  final bool isAdmin;
  final String mineGroupId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final results = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('groupSkinsResults');
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: results.snapshots(),
      builder: (context, snap) {
        final n = (snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]).where((d) => d.id != mineGroupId && _listed(d.data(), isAdmin)).length;
        if (n == 0) return const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => openOtherGroups(context, tournamentId: tournamentId, roundId: roundId, uid: uid, isAdmin: isAdmin, mineGroupId: mineGroupId),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: rm.line)),
            child: Row(
              children: [
                Expanded(child: Text('Other groups', style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w700))),
                Text('$n', style: TextStyle(color: rm.muted, fontSize: 14)),
                Icon(Icons.chevron_right, color: rm.muted, size: 20),
              ],
            ),
          ),
        );
      },
    );
  }
}

void openOtherGroups(BuildContext context, {required String tournamentId, required String roundId, required String uid, required bool isAdmin, required String? mineGroupId}) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Theme(
      data: roundModeTheme(),
      child: OtherGroupsPage(tournamentId: tournamentId, roundId: roundId, uid: uid, isAdmin: isAdmin, mineGroupId: mineGroupId),
    ),
  ));
}

class OtherGroupsPage extends StatelessWidget {
  const OtherGroupsPage({super.key, required this.tournamentId, required this.roundId, required this.uid, required this.isAdmin, required this.mineGroupId});
  final String tournamentId;
  final String roundId;
  final String uid;
  final bool isAdmin;
  final String? mineGroupId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final round = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId);
    return Scaffold(
      backgroundColor: rm.bg,
      appBar: AppBar(backgroundColor: rm.bg, foregroundColor: rm.text, elevation: 0, title: const Text('GROUP SKINS', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1))),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: round.collection('groups').snapshots(),
        builder: (context, groupSnap) {
          final groups = _groupsOf(groupSnap.data);
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: round.collection('groupSkinsResults').snapshots(),
            builder: (context, resSnap) {
              final results = {for (final d in resSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) if (d.id != mineGroupId && _listed(d.data(), isAdmin)) d.id: d.data()};
              final shown = [for (final g in groups) if (results.containsKey(g.id)) g];
              if (shown.isEmpty) return Padding(padding: const EdgeInsets.all(24), child: Text('No other games yet.', style: TextStyle(color: rm.muted)));
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  for (final g in shown)
                    _GroupRow(group: g, results: results[g.id]!, uid: uid, isAdmin: isAdmin, tournamentId: tournamentId, roundId: roundId),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group, required this.results, required this.uid, required this.isAdmin, required this.tournamentId, required this.roundId});
  final GroupInfo group;
  final Map<String, dynamic> results;
  final String uid;
  final bool isAdmin;
  final String tournamentId;
  final String roundId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final fix = isAdmin ? FixLineupRow(tournamentId: tournamentId, roundId: roundId, groupId: group.id, playerIds: group.playerIds, uid: uid) : null;
    if (results['status'] == 'calledOff') {
      return RmGameCard(
        color: rm.skins,
        title: 'GROUP ${group.order}',
        status: 'CALLED OFF',
        child: WithNames(
          ids: group.playerIds,
          uid: uid,
          builder: (context, name, raw) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text([for (final id in group.playerIds) raw(id)].join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 14)),
              if (fix != null) ...[const SizedBox(height: 10), fix],
            ],
          ),
        ),
      );
    }
    // Winners hole by hole for everyone; the money only for an organizer.
    final tracker = SkinsTracker.from(results, isAdmin ? results : null);
    final title = 'GROUP ${group.order} SKINS';
    return RmGameCard(
      color: rm.skins,
      title: 'GROUP ${group.order}',
      status: tracker.isFinal ? 'FINAL' : 'LIVE',
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Theme(data: roundModeTheme(), child: SkinsDetailPage(tracker: tracker, uid: uid, title: title, showMoney: isAdmin, header: fix)),
      )),
      child: WithNames(
        ids: group.playerIds,
        uid: uid,
        builder: (context, name, raw) => Row(
          children: [
            Expanded(child: Text([for (final id in group.playerIds) raw(id)].join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 14))),
            const SizedBox(width: 10),
            Text('${tracker.totalSkins} ${tracker.totalSkins == 1 ? 'skin' : 'skins'}', style: TextStyle(color: rm.muted, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

// ---- fix who is in (organizer) -----------------------------------------------------------------------------------------

/// The organizer's row on a group's game once it has started: put a player in or out and the game is worked out again from
/// hole 1 (the server's fixGroupSkinsLineup). Nothing shows without a game, for a round that has ended, or for anyone else.
class FixLineupRow extends StatelessWidget {
  const FixLineupRow({super.key, required this.tournamentId, required this.roundId, required this.groupId, required this.playerIds, required this.uid});
  final String tournamentId;
  final String roundId;
  final String groupId;
  final List<String> playerIds;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _resultRef(tournamentId, roundId, groupId).snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data();
        if (data == null || data['ended'] == true || data['status'] == 'cancelled') return const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: context.rm.bg,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
            builder: (_) => FixLineupSheet(tournamentId: tournamentId, roundId: roundId, groupId: groupId, playerIds: playerIds, uid: uid),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: rm.line)),
            child: Row(
              children: [
                Expanded(child: Text("Fix who's in", style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w700))),
                Icon(Icons.chevron_right, color: rm.muted, size: 20),
              ],
            ),
          ),
        );
      },
    );
  }
}

DocumentReference<Map<String, dynamic>> _resultRef(String tournamentId, String roundId, String groupId) =>
    FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).collection('rounds').doc(roundId).collection('groupSkinsResults').doc(groupId);

class FixLineupSheet extends StatefulWidget {
  const FixLineupSheet({super.key, required this.tournamentId, required this.roundId, required this.groupId, required this.playerIds, required this.uid});
  final String tournamentId;
  final String roundId;
  final String groupId;
  final List<String> playerIds;
  final String uid;

  @override
  State<FixLineupSheet> createState() => _FixLineupSheetState();
}

/// The rows of the sheet: a name with In and Out. Pure (no Firebase) so it can be tested; `busy` blocks every tap while a change is on its way.
class FixLineupRows extends StatelessWidget {
  const FixLineupRows({super.key, required this.ids, required this.nameOf, required this.isIn, required this.busy, required this.onSet});
  final List<String> ids;
  final String Function(String id) nameOf;
  final bool Function(String id) isIn;
  final bool busy;
  final void Function(String id, bool value) onSet;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Column(
      children: [
        for (final id in ids)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: rm.line))),
            child: Row(
              children: [
                Expanded(child: Text(nameOf(id), style: TextStyle(color: rm.text, fontSize: 15), overflow: TextOverflow.ellipsis)),
                SkinsAnswerChip(label: 'In', filled: isIn(id), onTap: busy || isIn(id) ? null : () => onSet(id, true)),
                const SizedBox(width: 8),
                SkinsAnswerChip(label: 'Out', filled: !isIn(id), onTap: busy || !isIn(id) ? null : () => onSet(id, false)),
              ],
            ),
          ),
      ],
    );
  }
}

class _FixLineupSheetState extends State<FixLineupSheet> {
  // The player whose change is on its way; the sheet waits for it so two taps cannot cross.
  String? _busy;
  String? _error;

  Future<void> _set(String playerId, bool value) async {
    setState(() {
      _busy = playerId;
      _error = null;
    });
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('fixGroupSkinsLineup')
          .call({'tournamentId': widget.tournamentId, 'roundId': widget.roundId, 'groupId': widget.groupId, 'playerId': playerId, 'in': value});
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return SafeArea(
      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _resultRef(widget.tournamentId, widget.roundId, widget.groupId).snapshots(),
        builder: (context, snap) {
          final data = snap.data?.data() ?? const <String, dynamic>{};
          final entrants = (data['entrants'] as Map?) ?? const {};
          final ids = [...widget.playerIds, for (final m in (data['members'] as List?) ?? const []) if (!widget.playerIds.contains('$m')) '$m'];
          bool isIn(String id) => (entrants[id] as Map?)?['in'] == true;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text("FIX WHO'S IN", style: TextStyle(color: rm.skins, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                const SizedBox(height: 6),
                WithNames(
                  ids: ids,
                  uid: widget.uid,
                  builder: (context, name, raw) => FixLineupRows(ids: ids, nameOf: raw, isIn: isIn, busy: _busy != null, onSet: _set),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: rm.bogey, fontSize: 13))),
              ],
            ),
          );
        },
      ),
    );
  }
}
