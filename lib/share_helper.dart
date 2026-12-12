import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

// Shares a link with a short message through the phone's own share sheet (messages, mail, whatever is installed). Where
// there is no share sheet (a desktop browser) the link is copied instead and the person is told, so the button always
// does something useful.
Future<void> shareLink(BuildContext context, {required String message, required String link}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  Future<void> copy() async {
    await Clipboard.setData(ClipboardData(text: link));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Link copied. Paste it into a message.')));
  }

  try {
    final result = await SharePlus.instance.share(ShareParams(text: '$message\n$link'));
    if (result.status == ShareResultStatus.unavailable) await copy();
  } catch (_) {
    await copy();
  }
}

/// The message that goes with a spectator link.
String spectatorMessage(String tournamentName) => 'Follow $tournamentName live. Open the link, sign in, and you will see the leaderboard:';
