import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../date_field.dart';
import '../dialog_utils.dart';
import '../follow_button.dart';
import '../round_mode/round_mode_page.dart';
import '../round_mode/rm_theme.dart';
import '../tournament_screen.dart';
import '../watch_link.dart';
import 'create_flow.dart';
import 'invite_sheet.dart';
import 'setup_blocks.dart';
import 'tournament_groups.dart';

// The tournaments home: New tournament and Join at the TOP (a long list must never push them away), then the tournaments
// this person is on the roster of under In play, Setting up and Past, and the public ones they follow under Watching.
// Reads are live Firestore listeners; creating and joining go through the createTournament and joinTournament functions.
class TournamentsHome extends StatefulWidget {
  const TournamentsHome({super.key, required this.uid, required this.displayName, required this.onProfile});

  final String uid;
  final String displayName;
  final VoidCallback onProfile;

  @override
  State<TournamentsHome> createState() => _TournamentsHomeState();
}

class _TournamentsHomeState extends State<TournamentsHome> {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _members;
  final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>> _docSubs = {};
  // null = the rules refused it (a suspended tournament a member cannot read).
  final Map<String, Map<String, dynamic>?> _docs = {};
  Object? _error;
  bool _loaded = false;
  bool _showPast = false;

  // Every roster entry carries its player's uid, so "my tournaments" is one collection-group query (the organizer is on
  // their own roster too). Needs the collection-group index on playerId.
  Query<Map<String, dynamic>> get _memberships => FirebaseFirestore.instance.collectionGroup('players').where('playerId', isEqualTo: widget.uid);

  @override
  void initState() {
    super.initState();
    _members = _memberships.snapshots().listen(_onMembers, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    });
  }

  void _onMembers(QuerySnapshot<Map<String, dynamic>> snap) {
    final ids = {for (final d in snap.docs) d.reference.parent.parent!.id};
    for (final gone in _docSubs.keys.where((id) => !ids.contains(id)).toList()) {
      _docSubs.remove(gone)?.cancel();
      _docs.remove(gone);
    }
    for (final id in ids.where((id) => !_docSubs.containsKey(id))) {
      _docSubs[id] = FirebaseFirestore.instance.collection('tournaments').doc(id).snapshots().listen(
        (d) {
          if (mounted) setState(() => _docs[id] = d.data());
        },
        onError: (Object _) {
          if (mounted) setState(() => _docs[id] = null);
        },
      );
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  void dispose() {
    _members?.cancel();
    for (final s in _docSubs.values) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _create() async {
    final created = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => const CreateFlowPage()));
    if (created == null || !mounted) return;
    final id = created['id'] as String;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TournamentScreen(tournamentId: id, uid: widget.uid)));
    // The invite sheet opens on top of the new tournament, so the next thing to do is sharing it.
    showInviteSheet(context, tournamentId: id);
  }

  Future<void> _join() async {
    final code = await showDialog<String>(context: context, builder: (_) => const _JoinDialog());
    if (code == null || !mounted) return;
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('joinTournament').call({'inviteCode': code});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(data['alreadyMember'] == true ? 'You are already in "${data['name']}".' : 'Joined "${data['name']}".')));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) showErrorMessage(context, friendlyError(e));
    }
  }

  Future<void> _watch() async {
    final id = await showDialog<String>(context: context, builder: (_) => const _WatchDialog());
    if (id == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TournamentScreen(tournamentId: id, uid: widget.uid)));
  }

  void _open(String id) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TournamentScreen(tournamentId: id, uid: widget.uid)));

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final today = DateField.format(DateTime.now());
    final byBucket = {for (final b in TournamentBucket.values) b: <MapEntry<String, Map<String, dynamic>>>[]};
    final unavailable = <String>[];
    for (final e in _docs.entries) {
      final data = e.value;
      if (data == null) {
        unavailable.add(e.key);
        continue;
      }
      byBucket[bucketOf(data, today)]!.add(MapEntry(e.key, data));
    }
    for (final list in byBucket.values) {
      list.sort((a, b) => '${b.value['startDate'] ?? ''}'.compareTo('${a.value['startDate'] ?? ''}'));
    }
    final nothing = _loaded && _docs.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 14),
          child: Row(
            children: [
              Expanded(child: Text('Tournaments', style: TextStyle(color: rm.text, fontSize: 30, fontWeight: FontWeight.w800))),
              Semantics(
                button: true,
                label: 'Profile',
                child: GestureDetector(
                  onTap: widget.onProfile,
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: avatarColorFor(widget.uid, rm),
                    child: Text(widget.displayName.isEmpty ? '?' : widget.displayName.characters.first.toUpperCase(), style: TextStyle(color: rm.onAccent, fontWeight: FontWeight.w800, fontSize: 17)),
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(child: FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add, size: 24), label: const Text('New tournament'))),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: _join, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('Join'))),
          ],
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text('$_error', style: TextStyle(color: rm.bogey))),
        if (nothing)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Text('Nothing here yet. Start a tournament, or join one with an invite code.', textAlign: TextAlign.center, style: TextStyle(color: rm.muted, fontSize: 15)),
          ),
        if (byBucket[TournamentBucket.inPlay]!.isNotEmpty) ...[
          const SectionLabel('IN PLAY', padding: EdgeInsets.fromLTRB(0, 22, 0, 10)),
          for (final e in byBucket[TournamentBucket.inPlay]!) _InPlayCard(key: ValueKey('p${e.key}'), id: e.key, data: e.value, uid: widget.uid, onOpen: () => _open(e.key)),
        ],
        if (byBucket[TournamentBucket.settingUp]!.isNotEmpty) ...[
          const SectionLabel('SETTING UP', padding: EdgeInsets.fromLTRB(0, 22, 0, 10)),
          for (final e in byBucket[TournamentBucket.settingUp]!) _PlainCard(key: ValueKey('s${e.key}'), data: e.value, uid: widget.uid, pill: 'SETTING UP', onTap: () => _open(e.key)),
        ],
        _WatchingList(uid: widget.uid),
        if (byBucket[TournamentBucket.past]!.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showPast = !_showPast),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(child: Text('Past tournaments', style: TextStyle(color: rm.muted, fontSize: 14, fontWeight: FontWeight.w700))),
                    Text('${byBucket[TournamentBucket.past]!.length}', style: TextStyle(color: rm.muted, fontSize: 14, fontWeight: FontWeight.w700)),
                    Icon(_showPast ? Icons.expand_less : Icons.chevron_right, color: rm.muted, size: 22),
                  ],
                ),
              ),
            ),
          ),
          if (_showPast) for (final e in byBucket[TournamentBucket.past]!) _PlainCard(key: ValueKey('o${e.key}'), data: e.value, uid: widget.uid, onTap: () => _open(e.key)),
        ],
        for (final id in unavailable)
          SetupCard(
            key: ValueKey('u$id'),
            child: Text('A tournament is unavailable. It may be suspended.', style: TextStyle(color: rm.muted)),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Center(child: TextButton(onPressed: _watch, child: Text('Watch with a link', style: TextStyle(color: rm.muted)))),
        ),
      ],
    );
  }
}

String _roleOf(Map<String, dynamic> data, String uid) => data['organizerId'] == uid ? 'Organizer' : (data['coAdminId'] == uid ? 'Co-admin' : 'Player');

// A started tournament: its name in the accent colour, a LIVE mark and an Open round mode button when a round is being played.
class _InPlayCard extends StatelessWidget {
  const _InPlayCard({super.key, required this.id, required this.data, required this.uid, required this.onOpen});

  final String id;
  final Map<String, dynamic> data;
  final String uid;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final isAdmin = data['organizerId'] == uid || data['coAdminId'] == uid;
    final sub = [datesLine(data['startDate'], data['endDate']), _roleOf(data, uid)].where((s) => s.isNotEmpty).join(' · ');
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(id).collection('rounds').where('status', isEqualTo: 'live').limit(1).snapshots(),
      builder: (context, snap) {
        final live = snap.data?.docs.isEmpty ?? true ? null : snap.data!.docs.first;
        final liveName = live == null ? null : (((live.data()['name'] as String?) ?? '').isNotEmpty ? live.data()['name'] as String : 'Round ${live.data()['number'] ?? ''}'.trim());
        return SetupCard(
          color: rm.score,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('${data['name']}'.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.score, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
                  if (live != null) Padding(padding: const EdgeInsets.only(right: 6), child: StatusPill('LIVE', dot: rm.live)),
                  Icon(Icons.chevron_right, color: rm.muted, size: 20),
                ],
              ),
              const SizedBox(height: 8),
              if (liveName != null) Text(liveName, style: TextStyle(color: rm.text, fontSize: 15, fontWeight: FontWeight.w700)),
              Text(sub, style: TextStyle(color: rm.muted, fontSize: 13)),
              if (live != null) ...[
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
                  onPressed: () => openRoundMode(context, tournamentId: id, roundId: live.id, uid: uid, isAdmin: isAdmin),
                  child: const Text('Open round mode', style: TextStyle(fontSize: 15)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PlainCard extends StatelessWidget {
  const _PlainCard({super.key, required this.data, required this.uid, required this.onTap, this.pill});

  final Map<String, dynamic> data;
  final String uid;
  final VoidCallback onTap;
  final String? pill;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final sub = [datesLine(data['startDate'], data['endDate']), _roleOf(data, uid), if (data['visibility'] == 'public') 'Public'].where((s) => s.isNotEmpty).join(' · ');
    return SetupCard(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${data['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(color: rm.muted, fontSize: 13)),
              ],
            ),
          ),
          if (pill != null) StatusPill(pill!) else Icon(Icons.chevron_right, color: rm.muted, size: 22),
        ],
      ),
    );
  }
}

// The public tournaments this person follows as a spectator (Follow on a tournament they were sent a link to). Shown only
// when there is at least one.
class _WatchingList extends StatelessWidget {
  const _WatchingList({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('players').doc(uid).collection('following').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionLabel('WATCHING', padding: EdgeInsets.fromLTRB(0, 22, 0, 10)),
            for (final d in docs) _WatchedTile(key: ValueKey(d.id), uid: uid, tournamentId: d.id),
          ],
        );
      },
    );
  }
}

class _WatchedTile extends StatelessWidget {
  const _WatchedTile({super.key, required this.uid, required this.tournamentId});

  final String uid;
  final String tournamentId;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('tournaments').doc(tournamentId).snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        // A tournament that went private, was suspended or no longer exists cannot be read: offer to drop it.
        if (snapshot.hasError || (snapshot.connectionState != ConnectionState.waiting && data == null)) {
          return SetupCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('No longer available', style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w700)),
                      Text('It may have gone private or been removed.', style: TextStyle(color: rm.muted, fontSize: 13)),
                    ],
                  ),
                ),
                TextButton(onPressed: () => setFollowing(context, tournamentId, false), child: const Text('Remove')),
              ],
            ),
          );
        }
        if (data == null) return const SizedBox.shrink();
        final dates = datesLine(data['startDate'], data['endDate']);
        return SetupCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TournamentScreen(tournamentId: tournamentId, uid: uid))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${data['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w700)),
                    Text(['Watching', if (dates.isNotEmpty) dates].join(' · '), style: TextStyle(color: rm.muted, fontSize: 13)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: rm.muted, size: 22),
            ],
          ),
        );
      },
    );
  }
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog();

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Join a tournament'),
      content: TextField(
        controller: _code,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(labelText: 'Invite code'),
        onSubmitted: (_) => popDialog(context, _code.text),
      ),
      actions: [
        TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: () => popDialog(context, _code.text), child: const Text('Join')),
      ],
    );
  }
}

// Paste a spectator link (or a tournament id) to watch a public tournament without joining it.
class _WatchDialog extends StatefulWidget {
  const _WatchDialog();

  @override
  State<_WatchDialog> createState() => _WatchDialogState();
}

class _WatchDialogState extends State<_WatchDialog> {
  final _link = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _go() {
    final id = parseTournamentRef(_link.text);
    if (id == null) {
      setState(() => _error = 'That is not a tournament link. To join with an invite code, use Join.');
      return;
    }
    popDialog(context, id);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Watch a tournament'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Paste the spectator link the organizer shared. It works for public tournaments, and you only watch: you do not join.'),
          const SizedBox(height: 12),
          TextField(controller: _link, autofocus: true, decoration: InputDecoration(labelText: 'Spectator link', errorText: _error), onSubmitted: (_) => _go()),
        ],
      ),
      actions: [
        TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: _go, child: const Text('Watch')),
      ],
    );
  }
}
