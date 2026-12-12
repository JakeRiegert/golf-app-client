// Watching a public tournament (docs/user-and-admin-guide.md, spectators). A tournament is shared as a link
// (an address ending in ?watch= and the tournament id) or just its id; both are accepted wherever a spectator pastes one. Plain Dart,
// no Flutter, so it is unit tested. The app has no page routes yet, so the link works through a query parameter that
// the home screen reads when the site opens.

// A tournament id is the 20-character automatic id Firestore gives a new document. Anything shorter is not one, which
// also keeps an 8-character invite code from being mistaken for an id.
final RegExp _tournamentId = RegExp(r'^[A-Za-z0-9]{20}$');

/// The tournament id in what a person pasted: a watch link, any address with `?watch=ID`, or the bare id. Null if
/// nothing usable is there.
String? parseTournamentRef(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final fromLink = Uri.tryParse(text)?.queryParameters['watch'];
  final candidate = (fromLink ?? text).trim();
  return _tournamentId.hasMatch(candidate) ? candidate : null;
}

/// The link to share for a tournament, built on the address the app is running at ([base], normally Uri.base).
String watchLink(Uri base, String tournamentId) =>
    Uri(scheme: base.scheme, host: base.host, port: base.hasPort ? base.port : null, path: '/', queryParameters: {'watch': tournamentId}).toString();
