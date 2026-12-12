import 'package:flutter_test/flutter_test.dart';
import 'package:golf_app_client/watch_link.dart';

void main() {
  const id = 'I7TILIgL3yoCo43zzz6U';

  test('reads a tournament id from a link, an address with ?watch=, or the bare id', () {
    expect(parseTournamentRef('https://golf-live-scoring-app-510200.web.app/?watch=$id'), id);
    expect(parseTournamentRef('  https://example.test/?watch=$id#/  '), id);
    expect(parseTournamentRef('http://localhost:5000/?x=1&watch=$id'), id);
    expect(parseTournamentRef(id), id);
    expect(parseTournamentRef('  $id  '), id);
  });

  test('does not mistake an invite code, a plain address or nonsense for a tournament', () {
    expect(parseTournamentRef('E57CW73C'), isNull);
    expect(parseTournamentRef('https://golf-live-scoring-app-510200.web.app/'), isNull);
    expect(parseTournamentRef('https://example.test/?watch=short'), isNull);
    expect(parseTournamentRef('https://example.test/?watch=$id/../x'), isNull);
    expect(parseTournamentRef(''), isNull);
    expect(parseTournamentRef('not a link at all'), isNull);
  });

  test('builds a link that parses back to the same id', () {
    final link = watchLink(Uri.parse('https://golf-live-scoring-app-510200.web.app/some/page#/x'), id);
    expect(link, 'https://golf-live-scoring-app-510200.web.app/?watch=$id');
    expect(parseTournamentRef(link), id);
    expect(watchLink(Uri.parse('http://localhost:5000/'), id), 'http://localhost:5000/?watch=$id');
  });
}
