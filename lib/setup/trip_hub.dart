import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../dialog_utils.dart';
import '../money_board_panel.dart';
import '../players_section.dart';
import '../rounds_section.dart';
import '../round_mode/blocks.dart';
import '../round_mode/rm_theme.dart';
import '../score_section.dart';
import '../skins_plan_panel.dart';
import '../teams_section.dart';
import '../tournament_overview.dart';
import 'invite_sheet.dart';
import 'setup_blocks.dart';
import 'setup_checklist.dart';
import 'tournament_groups.dart';

// One tournament you are on the roster of, as a hub with swipe tabs like round mode: TRIP (what is left to set up, then
// what is happening), ROUNDS, PEOPLE, MONEY and SCORE. SCORE is the old scoring page, kept until End round and
// Correct a score have moved into round mode.
class TripHub extends StatelessWidget {
  const TripHub({super.key, required this.tournamentId, required this.uid, required this.data, required this.isAdmin, required this.started});

  final String tournamentId;
  final String uid;
  final Map<String, dynamic> data;
  final bool isAdmin;
  final bool started;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final sub = [datesLine(data['startDate'], data['endDate']), data['visibility'] == 'public' ? 'Public' : 'Private'].where((s) => s.isNotEmpty).join(' · ');
    const labels = ['TRIP', 'ROUNDS', 'PEOPLE', 'MONEY', 'SCORE'];
    return DefaultTabController(
      length: labels.length,
      child: Scaffold(
        backgroundColor: rm.bg,
        body: SafeArea(
          child: Builder(
            builder: (tabContext) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                  child: Row(
                    children: [
                      IconButton(tooltip: 'Back', onPressed: () {
                          // Leaving a box drops its focus, which saves what was typed in it.
                          FocusManager.instance.primaryFocus?.unfocus();
                          Navigator.of(context).maybePop();
                        }, icon: Icon(Icons.arrow_back_ios_new, color: rm.text, size: 20)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${data['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 17, fontWeight: FontWeight.w800)),
                            if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.muted, fontSize: 12)),
                          ],
                        ),
                      ),
                      if (isAdmin) IconButton(tooltip: 'Invite people', onPressed: () => showInviteSheet(context, tournamentId: tournamentId), icon: Icon(Icons.person_add_alt_1_outlined, color: rm.text, size: 22)),
                      const SizedBox(width: 2),
                      StatusPill(started ? 'IN PLAY' : 'SETTING UP'),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: rm.line))),
                  child: TabBar(
                    onTap: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                    dividerColor: Colors.transparent,
                    indicatorColor: rm.score,
                    indicatorWeight: 3,
                    labelColor: rm.score,
                    unselectedLabelColor: rm.muted,
                    labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                    unselectedLabelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    tabs: [for (final l in labels) Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(l, maxLines: 1, softWrap: false)))],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _Page(
                        child: started
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SkinsNotices(tournamentId: tournamentId, uid: uid),
                                  TournamentOverview(tournamentId: tournamentId, uid: uid, data: data),
                                ],
                              )
                            : SetupChecklistView(
                                tournamentId: tournamentId,
                                data: data,
                                isAdmin: isAdmin,
                                onTab: (i) => DefaultTabController.of(tabContext).animateTo(i),
                              ),
                      ),
                      _Page(child: RoundsSection(tournamentId: tournamentId, uid: uid, canEdit: isAdmin)),
                      _Page(child: _PeopleTab(tournamentId: tournamentId, uid: uid, data: data, isAdmin: isAdmin, started: started)),
                      _Page(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (isAdmin) SkinsPlanCard(tournamentId: tournamentId, data: data),
                            MoneyBoardPanel(tournamentId: tournamentId, uid: uid, isAdmin: isAdmin, moneyPublic: data['skinsMoneyPublic'] == true),
                          ],
                        ),
                      ),
                      _Page(child: ScoreSection(tournamentId: tournamentId, uid: uid, isAdmin: isAdmin)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// A scrolling page with a readable width, so a tablet or a laptop is not one very wide column.
class _Page extends StatelessWidget {
  const _Page({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }
}

// PEOPLE: Invite more on top, then Players | Teams.
class _PeopleTab extends StatefulWidget {
  const _PeopleTab({required this.tournamentId, required this.uid, required this.data, required this.isAdmin, required this.started});

  final String tournamentId;
  final String uid;
  final Map<String, dynamic> data;
  final bool isAdmin;
  final bool started;

  @override
  State<_PeopleTab> createState() => _PeopleTabState();
}

class _PeopleTabState extends State<_PeopleTab> {
  int _seg = 0;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.isAdmin) ...[
          OutlinedButton.icon(onPressed: () => showInviteSheet(context, tournamentId: widget.tournamentId), icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Invite more')),
          const SizedBox(height: 14),
        ],
        RmSegments(labels: const ['Players', 'Teams'], selected: _seg, accent: rm.score, onSelect: (i) => setState(() => _seg = i)),
        const SizedBox(height: 14),
        if (_seg == 0)
          PlayersSection(
            tournamentId: widget.tournamentId,
            uid: widget.uid,
            canEdit: widget.isAdmin,
            started: widget.started,
            organizerId: widget.data['organizerId'] as String?,
            coAdminId: widget.data['coAdminId'] as String?,
          )
        else
          TeamsSection(tournamentId: widget.tournamentId, canEdit: widget.isAdmin),
      ],
    );
  }
}

// The TRIP tab before the tournament starts: each thing left to set up, what state it is in, and Start tournament.
class SetupChecklistView extends StatefulWidget {
  const SetupChecklistView({super.key, required this.tournamentId, required this.data, required this.isAdmin, required this.onTab});

  final String tournamentId;
  final Map<String, dynamic> data;
  final bool isAdmin;
  final ValueChanged<int> onTab;

  @override
  State<SetupChecklistView> createState() => _SetupChecklistViewState();
}

class _SetupChecklistViewState extends State<SetupChecklistView> {
  final List<StreamSubscription<dynamic>> _subs = [];
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _groupSubs = {};
  final Map<String, int> _groupCounts = {};
  List<QueryDocumentSnapshot<Map<String, dynamic>>>? _players;
  List<QueryDocumentSnapshot<Map<String, dynamic>>>? _rounds;
  bool _busy = false;

  DocumentReference<Map<String, dynamic>> get _tournament => FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId);

  @override
  void initState() {
    super.initState();
    _subs.add(_tournament.collection('players').snapshots().listen((s) {
      if (mounted) setState(() => _players = s.docs);
    }));
    _subs.add(_tournament.collection('rounds').snapshots().listen((s) {
      final ids = {for (final d in s.docs) d.id};
      for (final gone in _groupSubs.keys.where((id) => !ids.contains(id)).toList()) {
        _groupSubs.remove(gone)?.cancel();
        _groupCounts.remove(gone);
      }
      for (final id in ids.where((id) => !_groupSubs.containsKey(id))) {
        _groupSubs[id] = _tournament.collection('rounds').doc(id).collection('groups').snapshots().listen((g) {
          if (mounted) setState(() => _groupCounts[id] = g.docs.length);
        });
      }
      if (mounted) setState(() => _rounds = s.docs);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    for (final s in _groupSubs.values) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _start() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start the tournament?'),
        content: const Text('Players will no longer be able to change their own handicap. You and any co-admin still can.'),
        actions: [
          TextButton(onPressed: () => popDialog(context, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: () => popDialog(context, true), child: const Text('Start')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('startTournament').call({'tournamentId': widget.tournamentId});
    } on FirebaseFunctionsException catch (e) {
      if (mounted) showErrorMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _go(CheckTarget t) {
    switch (t) {
      case CheckTarget.invite:
        showInviteSheet(context, tournamentId: widget.tournamentId);
      case CheckTarget.people:
        widget.onTab(2);
      case CheckTarget.rounds:
        widget.onTab(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final players = _players;
    final rounds = _rounds;
    if (players == null || rounds == null) return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    final playing = [for (final d in players) if (d.data()['withdrawn'] != true) d.data()];
    final facts = [for (final p in playing) PlayerFacts(hasHandicap: p['handicap'] is num, hasTeam: p['teamId'] is String && (p['teamId'] as String).isNotEmpty)];
    final roundFacts = [
      for (final r in rounds) RoundFacts(hasCourse: r.data()['course'] is Map && '${(r.data()['course'] as Map)['name'] ?? ''}'.isNotEmpty, groupCount: _groupCounts[r.id] ?? 0),
    ];
    final items = checklistItems(teamsOn: (widget.data['teamCompetition'] as Map?)?['enabled'] == true, players: facts, rounds: roundFacts)
        .where((i) => widget.isAdmin || i.id != 'invite')
        .toList();
    final canStart = canStartTournament(roundFacts);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.isAdmin)
          Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('The organizer is setting this up.', style: TextStyle(color: rm.muted, fontSize: 14))),
        for (final item in items) _CheckRow(item: item, onTap: () => _go(item.target)),
        if (widget.isAdmin) ...[
          const SizedBox(height: 12),
          FilledButton(onPressed: canStart && !_busy ? _start : null, child: Text(_busy ? 'Starting...' : 'Start tournament')),
          if (!canStart) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Needs a round', textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 13))),
        ],
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.item, required this.onTap});

  final CheckItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final (Color color, IconData icon) = switch (item.state) {
      CheckState.done => (rm.score, Icons.check_circle),
      CheckState.warn => (rm.bogey, Icons.error_outline),
      CheckState.todo => (rm.muted, Icons.radio_button_unchecked),
      CheckState.off => (rm.line, Icons.remove_circle_outline),
    };
    return SetupCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(item.detail, style: TextStyle(color: item.state == CheckState.warn ? rm.bogey : rm.muted, fontSize: 13)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: rm.muted, size: 22),
        ],
      ),
    );
  }
}
