import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dialog_utils.dart';
import '../round_mode/rm_theme.dart';
import '../share_helper.dart';
import '../watch_link.dart';

// The one place to invite people: the invite code (for players) and, when the tournament is public, the spectator link.
// Opens as a bottom sheet from the tournament's Invite button and right after a tournament is created.
Future<void> showInviteSheet(BuildContext context, {required String tournamentId}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => InviteSheet(tournamentId: tournamentId),
    );

/// The app's address without a path, for telling people where to go.
String appAddress(Uri base) => Uri(scheme: base.scheme, host: base.host, port: base.hasPort ? base.port : null).toString();

/// The text that goes with an invite code.
String inviteMessage(String name, String code) => 'Join $name. Open the link, sign in, tap Join and enter the code $code:';

class InviteSheet extends StatefulWidget {
  const InviteSheet({super.key, required this.tournamentId});

  final String tournamentId;

  @override
  State<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<InviteSheet> {
  bool _busy = false;

  DocumentReference<Map<String, dynamic>> get _tournament => FirebaseFirestore.instance.collection('tournaments').doc(widget.tournamentId);

  Future<void> _setPublic(bool value) async {
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('updateTournament').call({
        'tournamentId': widget.tournamentId,
        'visibility': value ? 'public' : 'private',
      });
    } on FirebaseFunctionsException catch (e) {
      if (mounted) showErrorMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _tournament.snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data();
        final name = '${data?['name'] ?? 'this tournament'}';
        final isPublic = data?['visibility'] == 'public';
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _tournament.collection('private').doc('settings').snapshots(),
          builder: (context, settings) {
            final code = settings.data?.data()?['inviteCode'] as String?;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Invite people', style: TextStyle(color: rm.text, fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                    decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(18), border: Border.all(color: rm.line)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('INVITE CODE', style: TextStyle(color: rm.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                              const SizedBox(height: 4),
                              SelectableText(code ?? '...', style: TextStyle(color: rm.text, fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 4)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy the invite code',
                          icon: Icon(Icons.copy, color: rm.muted),
                          onPressed: code == null
                              ? null
                              : () async {
                                  await Clipboard.setData(ClipboardData(text: code));
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(const SnackBar(content: Text('Invite code copied')));
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: code == null ? null : () => shareLink(context, message: inviteMessage(name, code), link: appAddress(Uri.base)),
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Share invite'),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: rm.line)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Let anyone watch', style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w700)),
                              Text(isPublic ? 'Anyone with the link can follow along. No money shown.' : 'Only people you invite can see it.', style: TextStyle(color: rm.muted, fontSize: 13)),
                            ],
                          ),
                        ),
                        Switch(value: isPublic, onChanged: _busy || data == null ? null : _setPublic),
                      ],
                    ),
                  ),
                  if (isPublic) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => shareLink(context, message: spectatorMessage(name), link: watchLink(Uri.base, widget.tournamentId)),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Share watch link'),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Done')),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
