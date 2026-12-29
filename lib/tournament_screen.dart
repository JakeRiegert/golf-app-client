import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'follow_button.dart';
import 'money_board_panel.dart';
import 'players_section.dart';
import 'rounds_section.dart';
import 'score_section.dart';
import 'share_helper.dart';
import 'skins_plan_panel.dart';
import 'slow_load.dart';
import 'spectator_rounds.dart';
import 'teams_section.dart';
import 'tournament_overview.dart';
import 'watch_link.dart';

// One tournament, split into pages (tabs) so a phone shows one thing at a time:
// Overview (state, invite code, Start/Edit), Teams, Players and Rounds.
class TournamentScreen extends StatefulWidget {
  const TournamentScreen({super.key, required this.tournamentId, required this.uid});

  final String tournamentId;
  final String uid;

  @override
  State<TournamentScreen> createState() => _TournamentScreenState();
}

// Holds the two streams the page waits on, so a spinner that has waited too long can start them again.
class _TournamentScreenState extends State<TournamentScreen> {
  DocumentReference<Map<String, dynamic>> get _tournament => FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId);
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _doc = _tournament.snapshots();
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _roster = _tournament.collection('players').doc(widget.uid).snapshots();

  void _reload() => setState(() {
        _doc = _tournament.snapshots();
        _roster = _tournament.collection('players').doc(widget.uid).snapshots();
      });

  @override
  Widget build(BuildContext context) =>
      _TournamentView(tournamentId: widget.tournamentId, uid: widget.uid, tournamentStream: _doc, rosterStream: _roster, onReload: _reload);
}

class _TournamentView extends StatelessWidget {
  const _TournamentView({required this.tournamentId, required this.uid, required this.tournamentStream, required this.rosterStream, required this.onReload});

  final String tournamentId;
  final String uid;
  final Stream<DocumentSnapshot<Map<String, dynamic>>> tournamentStream;
  final Stream<DocumentSnapshot<Map<String, dynamic>>> rosterStream;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: tournamentStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // The rules refuse a private tournament to anyone not on its roster, a suspended one to non-admins, and say
          // the same thing for a tournament that does not exist.
          return Scaffold(
            appBar: AppBar(title: const Text('Tournament unavailable')),
            body: const Padding(
              padding: EdgeInsets.all(24),
              child: Text('This tournament is private, suspended, or does not exist. Ask the organizer for an invite code or a link to a public tournament.'),
            ),
          );
        }
        final data = snapshot.data?.data();
        if (data == null) {
          return Scaffold(
            appBar: AppBar(),
            body: SlowLoad(onRetry: onReload),
          );
        }
        final isAdmin = data['organizerId'] == uid || data['coAdminId'] == uid;
        final started = data['startedAt'] != null;
        // On the roster or not: someone who is not is watching a public tournament and gets the read-only pages.
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: rosterStream,
          builder: (context, roster) {
            if (!isAdmin && !roster.hasData && !roster.hasError) {
              return Scaffold(appBar: AppBar(), body: SlowLoad(onRetry: onReload));
            }
            final member = isAdmin || (roster.data?.exists ?? false);
            if (!member) return _watching(context, data);
            return _member(context, data, isAdmin: isAdmin, started: started);
          },
        );
      },
    );
  }

  // Someone watching a public tournament: the overview, teams, players and each round's leaderboard, read only.
  Widget _watching(BuildContext context, Map<String, dynamic> data) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${data['name']}', overflow: TextOverflow.ellipsis),
          actions: [
            FollowButton(tournamentId: tournamentId, uid: uid),
            IconButton(
              tooltip: 'Share this tournament',
              icon: const Icon(Icons.ios_share),
              onPressed: () => shareLink(
                context,
                message: spectatorMessage('${data['name']}'),
                link: watchLink(Uri.base, tournamentId),
              ),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [Tab(text: 'Overview'), Tab(text: 'Teams'), Tab(text: 'Players'), Tab(text: 'Rounds')],
          ),
        ),
        body: TabBarView(
          children: [
            _Page(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TournamentOverview(tournamentId: tournamentId, uid: uid, data: data, watching: true),
                  if (data['skinsMoneyPublic'] == true)
                    MoneyBoardPanel(tournamentId: tournamentId, uid: uid, isAdmin: false, moneyPublic: true, spectator: true),
                ],
              ),
            ),
            _Page(child: TeamsSection(tournamentId: tournamentId, canEdit: false)),
            _Page(
              child: PlayersSection(
                tournamentId: tournamentId,
                uid: uid,
                canEdit: false,
                started: data['startedAt'] != null,
                organizerId: data['organizerId'] as String?,
                coAdminId: data['coAdminId'] as String?,
              ),
            ),
            _Page(child: SpectatorRounds(tournamentId: tournamentId, uid: uid)),
          ],
        ),
      ),
    );
  }

  Widget _member(BuildContext context, Map<String, dynamic> data, {required bool isAdmin, required bool started}) {
    return DefaultTabController(
          length: 5,
          child: Scaffold(
            appBar: AppBar(
              title: Text('${data['name']}', overflow: TextOverflow.ellipsis),
              bottom: const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Overview'),
                  Tab(text: 'Teams'),
                  Tab(text: 'Players'),
                  Tab(text: 'Rounds'),
                  Tab(text: 'Score'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _Page(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SkinsNotices(tournamentId: tournamentId, uid: uid),
                      TournamentOverview(tournamentId: tournamentId, uid: uid, data: data),
                      if (isAdmin) SkinsPlanCard(tournamentId: tournamentId, data: data),
                      MoneyBoardPanel(tournamentId: tournamentId, uid: uid, isAdmin: isAdmin, moneyPublic: data['skinsMoneyPublic'] == true),
                    ],
                  ),
                ),
                _Page(child: TeamsSection(tournamentId: tournamentId, canEdit: isAdmin)),
                _Page(
                  child: PlayersSection(
                    tournamentId: tournamentId,
                    uid: uid,
                    canEdit: isAdmin,
                    started: started,
                    organizerId: data['organizerId'] as String?,
                    coAdminId: data['coAdminId'] as String?,
                  ),
                ),
                _Page(child: RoundsSection(tournamentId: tournamentId, uid: uid, canEdit: isAdmin)),
                _Page(child: ScoreSection(tournamentId: tournamentId, uid: uid, isAdmin: isAdmin)),
              ],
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
