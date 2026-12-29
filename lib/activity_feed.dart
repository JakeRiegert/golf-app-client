import 'dart:async';
import 'round_mode/blocks.dart' show ScrollChips;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'activity_model.dart';
import 'rounds_section.dart' show playerNameOf;

// The activity feed on the Overview page (debug harness, throwaway UI). Admins read everything; a member reads the events
// meant for everyone plus those about them; anyone else (a spectator of a public tournament) sees nothing, as the rules
// say. The rules allow or deny a whole query, so a member asks with the same filters the rules check.

class ActivityFeed extends StatefulWidget {
  const ActivityFeed({super.key, required this.tournamentId, required this.uid, required this.isAdmin});

  final String tournamentId;
  final String uid;
  final bool isAdmin;

  @override
  State<ActivityFeed> createState() => _ActivityFeedState();
}

class _ActivityFeedState extends State<ActivityFeed> {
  static const _limit = 50;

  late final CollectionReference<Map<String, dynamic>> _activity =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('activity');
  final List<StreamSubscription<Object?>> _subs = [];
  final Map<int, List<FeedEvent>> _lists = {};
  Object? _error;
  String _filter = 'all';
  bool _member = false;
  // The names for the people in the events on screen, looked up again only when that set of people changes, so a new
  // event does not blank the list while it loads.
  Future<Map<String, String>>? _names;
  String _namesFor = '';

  Future<Map<String, String>> _namesOf(Set<String> people) {
    final key = (people.toList()..sort()).join(',');
    if (_names == null || key != _namesFor) {
      _namesFor = key;
      final ids = people.toList();
      _names = Future.wait([for (final id in ids) playerNameOf(id)]).then((names) => {for (var i = 0; i < ids.length; i++) ids[i]: names[i]});
    }
    return _names!;
  }

  @override
  void initState() {
    super.initState();
    if (widget.isAdmin) {
      _listen(0, _activity.orderBy('at', descending: true).limit(_limit));
    } else {
      // Only roster members may read the feed, so look before asking (a refused query would only show an error).
      _subs.add(FirebaseFirestore.instance
          .collection('tournaments')
          .doc(widget.tournamentId)
          .collection('players')
          .doc(widget.uid)
          .snapshots()
          .listen((roster) {
        final member = roster.exists && roster.data()?['withdrawn'] != true;
        if (member && !_member) {
          _listen(0, _activity.where('level', isEqualTo: 'all').orderBy('at', descending: true).limit(_limit));
          _listen(
            1,
            _activity
                .where('level', isEqualTo: 'affected')
                .where('targetPlayerId', isEqualTo: widget.uid)
                .orderBy('at', descending: true)
                .limit(_limit),
          );
        }
        if (mounted) setState(() => _member = member);
      }, onError: (Object e) {
        if (mounted) setState(() => _error = e);
      }));
    }
  }

  void _listen(int slot, Query<Map<String, dynamic>> query) {
    _subs.add(query.snapshots().listen((snapshot) {
      if (!mounted) return;
      setState(() => _lists[slot] = [for (final d in snapshot.docs) FeedEvent.fromMap(d.id, d.data())]);
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isAdmin && !_member) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final all = dedupeGroupSkinsNotes(mergeEvents(_lists.values), me: widget.uid);
    final shown = [for (final e in all) if (_filter == 'all' || e.category == _filter) e].take(30).toList();
    final people = {for (final e in shown) ...e.people()};
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Activity', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              widget.isAdmin
                  ? 'Everything that changed, newest first. Only organizers see the whole record.'
                  : 'Changes everyone should know about, and changes that affect you, newest first.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            ScrollChips(
              spacing: 8,
              alignStart: true,
              children: [
                for (final c in ['all', 'essentials', 'changes', 'roster', 'scoring'])
                  ChoiceChip(label: Text(c == 'all' ? 'All' : '${c[0].toUpperCase()}${c.substring(1)}'), selected: _filter == c, onSelected: (_) => setState(() => _filter = c)),
              ],
            ),
            const SizedBox(height: 8),
            if (_error != null)
              Text('The activity could not be loaded.', style: TextStyle(color: theme.colorScheme.error))
            else if (shown.isEmpty)
              Text(_lists.isEmpty ? 'Loading...' : 'Nothing here yet.', style: theme.textTheme.bodyMedium)
            else
              FutureBuilder<Map<String, String>>(
                future: _namesOf(people),
                builder: (context, snapshot) {
                  final names = snapshot.data;
                  if (names == null) return const Text('...');
                  final now = DateTime.now();
                  return Column(
                    children: [
                      for (final e in shown)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(describeEvent(e, (id) => names[id] ?? 'Someone', me: widget.uid)),
                          subtitle: Text('${whenText(e.at, now)} · ${e.category}'),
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
