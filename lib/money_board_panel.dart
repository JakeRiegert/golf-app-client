import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'rounds_section.dart' show playerNameOf;
import 'skins_model.dart';
import 'skins_panel.dart' show sendCall;

// The skins money board and settling up (debug harness, throwaway UI). The server adds up every round, takes off the
// payments already marked received, and lists who pays whom in the fewest payments (functions/src/skinsBoard.ts). This
// only reads that one document and calls the server. Nothing here moves money: "received" is a note that two people
// have squared up. It shows itself only when there is something to show and the rules let this person read it.
class MoneyBoardPanel extends StatefulWidget {
  const MoneyBoardPanel({
    super.key,
    required this.tournamentId,
    required this.uid,
    required this.isAdmin,
    required this.moneyPublic,
    this.spectator = false,
  });

  final String tournamentId;
  final String uid;
  final bool isAdmin;
  // Whether the organizer has switched the board on for spectators of a public tournament.
  final bool moneyPublic;
  final bool spectator;

  @override
  State<MoneyBoardPanel> createState() => _MoneyBoardPanelState();
}

class _MoneyBoardPanelState extends State<MoneyBoardPanel> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _board = FirebaseFirestore.instance
      .collection('tournaments')
      .doc(widget.tournamentId)
      .collection('skinsBoard')
      .doc('current')
      .snapshots();

  final Map<String, String> _names = {};
  bool _busy = false;

  String _name(String id) => id == widget.uid ? 'You' : (_names[id] ?? '...');

  void _loadNames(Iterable<String> ids) {
    for (final id in ids.where((id) => !_names.containsKey(id)).toList()) {
      _names[id] = '...';
      playerNameOf(id).then((name) {
        if (mounted) setState(() => _names[id] = name);
      });
    }
  }

  Future<void> _call(String name, Map<String, Object?> data, String done) async {
    setState(() => _busy = true);
    try {
      await sendCall(context, name, {'tournamentId': widget.tournamentId, ...data}, done: done);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _board,
      builder: (context, snapshot) {
        final board = snapshot.data?.data();
        // No board yet, or not allowed to see it (a spectator while the organizer has it off): show nothing.
        if (snapshot.hasError || board == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final isFinal = board['final'] == true;
        final open = (board['openRounds'] as num?)?.toInt() ?? 0;
        final players = Map<String, dynamic>.from((board['players'] as Map?) ?? const {});
        final transfers = [for (final t in (board['transfers'] as List?) ?? const []) Map<String, dynamic>.from(t as Map)];
        final payments = [for (final p in (board['payments'] as List?) ?? const []) Map<String, dynamic>.from(p as Map)];
        final rounds = [for (final r in (board['rounds'] as List?) ?? const []) Map<String, dynamic>.from(r as Map)];
        final ids = players.keys.toList()
          ..sort((a, b) => ((players[b] as Map)['balance'] as num).compareTo((players[a] as Map)['balance'] as num));
        _loadNames({
          ...ids,
          for (final t in transfers) ...['${t['fromId']}', '${t['toId']}'],
          for (final p in payments) ...['${p['fromId']}', '${p['toId']}'],
        });
        return Card(
          margin: const EdgeInsets.only(top: 16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Skins money', style: theme.textTheme.titleMedium),
                Text(
                  isFinal
                      ? 'Final: every skins round has ended. Everything is settled once, here.'
                      : 'Running totals. $open skins ${open == 1 ? 'round is' : 'rounds are'} still to finish, so these can change.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final r in rounds)
                  Text(
                    'Round ${r['number'] ?? ''}: pot ${money(r['potCents'] as num?)} · ${r['status']}${r['status'] == 'cancelled' ? ', entries returned' : ''}',
                    style: theme.textTheme.bodySmall,
                  ),
                const SizedBox(height: 8),
                Text('Where everyone stands', style: theme.textTheme.labelLarge),
                for (final id in ids) Text(balanceLine(_name(id), (players[id] as Map)['balance'] as num)),
                const SizedBox(height: 8),
                Text(isFinal ? 'Who pays whom' : 'If settled now', style: theme.textTheme.labelLarge),
                if (transfers.isEmpty) Text(isFinal ? 'Nobody owes anything.' : 'Nobody owes anything yet.'),
                for (final t in transfers)
                  Row(
                    children: [
                      Expanded(child: Text(transferLine(t, _name))),
                      if (isFinal && !widget.spectator && (widget.isAdmin || t['toId'] == widget.uid))
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _call('markSkinsPayment', {'fromId': t['fromId'], 'toId': t['toId'], 'cents': t['cents']}, 'Marked received.'),
                          child: const Text('Mark received'),
                        ),
                    ],
                  ),
                if (isFinal && !widget.spectator) const Text('No money moves in this app. Pay each other yourselves, then the person paid marks it received.'),
                if (payments.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Marked received', style: theme.textTheme.labelLarge),
                  for (final p in payments)
                    Row(
                      children: [
                        Expanded(child: Text('${transferLine(p, _name)}${p['byAdmin'] == true ? ' (marked by the organizer)' : ''}')),
                        if (!widget.spectator && (widget.isAdmin || p['toId'] == widget.uid))
                          TextButton(
                            onPressed: _busy ? null : () => _call('undoSkinsPayment', {'paymentId': p['id']}, 'Payment is owed again.'),
                            child: const Text('Undo'),
                          ),
                      ],
                    ),
                ],
                if (widget.isAdmin && !widget.spectator) _adminSwitch(context),
              ],
            ),
          ),
        );
      },
    );
  }

  // Organizer only: whether spectators of a public tournament may see this board.
  Widget _adminSwitch(BuildContext context) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Show the money board to spectators'),
        subtitle: const Text('Off by default. Only matters for a public tournament. Players on the roster always see it.'),
        value: widget.moneyPublic,
        onChanged: _busy ? null : (v) => _call('setSkinsMoneyVisibility', {'visible': v}, v ? 'Spectators can see the money board.' : 'Spectators cannot see the money board.'),
      );
}
