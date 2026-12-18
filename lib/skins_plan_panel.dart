import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'skins_model.dart';
import 'skins_panel.dart' show SkinsSetupDialog, sendCall;

// Skins for the whole event, and the notice that asks players in or out (debug harness, throwaway UI). The organizer
// answers "Want to set up skins? Same setup every round?" once (functions/src/skinsPlan.ts), and from the evening before a
// round where players choose, anyone who has not answered is asked on the Overview tab. The server decides everything.

class SkinsPlanCard extends StatefulWidget {
  const SkinsPlanCard({super.key, required this.tournamentId, required this.data});

  final String tournamentId;
  final Map<String, dynamic> data;

  @override
  State<SkinsPlanCard> createState() => SkinsPlanCardState();
}

class SkinsPlanCardState extends State<SkinsPlanCard> {
  bool _busy = false;

  late final _money = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('private')
      .doc('skinsPlan')
      .snapshots();

  Map<String, dynamic> get _plan => Map<String, dynamic>.from((widget.data['skinsPlan'] as Map?) ?? const {});
  String? get _mode => _plan['mode'] as String?;
  Map<String, dynamic> get _terms => Map<String, dynamic>.from((_plan['terms'] as Map?) ?? const {});

  Future<void> _setUp(int? entryCents) async {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => SkinsSetupDialog(
        forEvent: true,
        eventMode: _mode ?? 'same',
        current: _mode == 'same' ? _terms : const {},
        entryCents: entryCents,
        roundNet: (widget.data['defaultScoring'] as Map?)?['handicapMode'] != 'gross',
      ),
    );
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await sendCall(context, 'setTournamentSkins', {'tournamentId': widget.tournamentId, ...values}, done: 'Skins saved for the event.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _money,
      builder: (context, money) {
        final cents = (money.data?.data()?['entryCents'] as num?)?.toInt();
        final terms = _terms;
        final line = eventPlanLine(
          _mode,
          terms: _mode == 'same'
              ? termsLine(
                  everyone: terms['participation'] == 'everyone',
                  unansweredIn: terms['unanswered'] == 'in',
                  net: terms['scoring'] != 'gross',
                  entryCents: cents,
                  grossBreaksTie: terms['grossBreaksTie'] == true,
                  carryOver: terms['carryOver'] == true,
                )
              : null,
        );
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Skins for the whole event', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(line),
                if (_mode == null)
                  Text(
                    'Skins are played round by round. Set them up once for every round, or round by round.',
                    style: theme.textTheme.bodySmall,
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _setUp(cents),
                    icon: const Icon(Icons.attach_money),
                    label: Text(_mode == null ? 'Set up skins' : 'Change'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// "Skins: in or out?" for every round where players choose, from the evening before it and until the player answers.
class SkinsNotices extends StatelessWidget {
  const SkinsNotices({super.key, required this.tournamentId, required this.uid});

  final String tournamentId;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final tournament = FirebaseFirestore.instance.collection('tournaments').doc(tournamentId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: tournament.collection('players').doc(uid).snapshots(),
      builder: (context, me) {
        final onRoster = me.data?.exists == true && me.data?.data()?['withdrawn'] != true;
        if (!onRoster) return const SizedBox.shrink();
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: tournament.collection('rounds').snapshots(),
          builder: (context, snapshot) {
            final docs = [...(snapshot.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])]
              ..sort((a, b) {
                final byDate = '${a.data()['date']}'.compareTo('${b.data()['date']}');
                return byDate != 0 ? byDate : ((a.data()['number'] as num?) ?? 0).compareTo((b.data()['number'] as num?) ?? 0);
              });
            final now = DateTime.now();
            final open = openChooseRounds(docs.map((d) => d.data()));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < docs.length; i++)
                  if (_due(docs[i].data(), now))
                    _NoticeTile(
                      key: ValueKey(docs[i].id),
                      tournamentId: tournamentId,
                      roundId: docs[i].id,
                      uid: uid,
                      label: _label(docs[i].data(), i + 1),
                      round: docs[i].data(),
                      otherOpenRounds: open - 1,
                    ),
              ],
            );
          },
        );
      },
    );
  }

  static bool _due(Map<String, dynamic> round, DateTime now) {
    final skins = round['skins'];
    return round['status'] == 'scheduled' &&
        skins is Map &&
        skins['enabled'] == true &&
        skins['participation'] == 'choose' &&
        skinsNoticeDue(round['date'] as String?, now);
  }

  static String _label(Map<String, dynamic> round, int position) {
    final name = '${round['name'] ?? ''}'.trim();
    return name.isEmpty ? 'Round $position' : name;
  }
}

class _NoticeTile extends StatefulWidget {
  const _NoticeTile({
    super.key,
    required this.tournamentId,
    required this.roundId,
    required this.uid,
    required this.label,
    required this.round,
    required this.otherOpenRounds,
  });

  final String tournamentId;
  final String roundId;
  final String uid;
  final String label;
  final Map<String, dynamic> round;
  final int otherOpenRounds;

  @override
  State<_NoticeTile> createState() => _NoticeTileState();
}

class _NoticeTileState extends State<_NoticeTile> {
  bool _busy = false;
  bool _sameForAll = true;

  late final DocumentReference<Map<String, dynamic>> _round =
      FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId).collection('rounds').doc(widget.roundId);
  late final _mine = _round.collection('skinsEntries').doc(widget.uid).snapshots();
  late final _config = _round.collection('private').doc('skins').snapshots();

  Future<void> _answer(bool value) async {
    final all = _sameForAll && widget.otherOpenRounds > 0;
    setState(() => _busy = true);
    try {
      await sendCall(
        context,
        'setSkinsEntry',
        {'tournamentId': widget.tournamentId, 'roundId': widget.roundId, 'in': value, if (all) 'allRounds': true},
        done: all ? (value ? 'In, for every round.' : 'Out, for every round.') : (value ? 'In.' : 'Out.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _mine,
      builder: (context, mine) {
        // Waits for the answer to load, and goes away once there is one (the organizer's answer for you counts too).
        if (!mine.hasData || mine.data!.exists) return const SizedBox.shrink();
        final skins = Map<String, dynamic>.from((widget.round['skins'] as Map?) ?? const {});
        return Card(
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _config,
              builder: (context, config) {
                final cents = (config.data?.data()?['entryCents'] as num?)?.toInt();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Skins: in or out? ${widget.label}, ${widget.round['date']}', style: theme.textTheme.titleMedium),
                    Text(
                      termsLine(
                        grossBreaksTie: skins['grossBreaksTie'] == true,
                        carryOver: skins['carryOver'] == true,
                        everyone: false,
                        unansweredIn: skins['unanswered'] == 'in',
                        net: skins['scoring'] == 'net',
                        entryCents: cents,
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                    const Text('Skins entries lock when the round starts. You cannot opt in or out afterwards.'),
                    if (widget.otherOpenRounds > 0)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(sameAnswerLine(widget.otherOpenRounds), style: theme.textTheme.bodySmall),
                        value: _sameForAll,
                        onChanged: (v) => setState(() => _sameForAll = v == true),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(onPressed: _busy ? null : () => _answer(true), child: const Text("I'm in")),
                        OutlinedButton(onPressed: _busy ? null : () => _answer(false), child: const Text("I'm out")),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
