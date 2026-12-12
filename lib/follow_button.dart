import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';

FirebaseFunctions get _functions => FirebaseFunctions.instanceFor(region: 'us-central1');

/// Follow or unfollow a tournament (the followTournament function). Returns false, after showing why, when it failed.
Future<bool> setFollowing(BuildContext context, String tournamentId, bool follow) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final errorColor = Theme.of(context).colorScheme.error;
  try {
    await _functions.httpsCallable('followTournament').call({'tournamentId': tournamentId, 'follow': follow});
    return true;
  } on FirebaseFunctionsException catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(friendlyError(e)), backgroundColor: errorColor, duration: const Duration(seconds: 6)));
    return false;
  }
}

// The Follow / Following toggle in a spectator's top bar. Following saves the tournament to the "Watching" list on the
// Tournaments tab, so it is one tap away next time.
class FollowButton extends StatefulWidget {
  const FollowButton({super.key, required this.tournamentId, required this.uid});

  final String tournamentId;
  final String uid;

  @override
  State<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<FollowButton> {
  bool _busy = false;

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _following =
      FirebaseFirestore.instance.collection('players').doc(widget.uid).collection('following').doc(widget.tournamentId).snapshots();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _following,
      builder: (context, snapshot) {
        final following = snapshot.data?.exists ?? false;
        return TextButton.icon(
          onPressed: _busy || !snapshot.hasData
              ? null
              : () async {
                  setState(() => _busy = true);
                  await setFollowing(context, widget.tournamentId, !following);
                  if (mounted) setState(() => _busy = false);
                },
          icon: Icon(following ? Icons.check : Icons.add),
          label: Text(following ? 'Following' : 'Follow'),
        );
      },
    );
  }
}
