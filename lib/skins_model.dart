// The plain words the skins screens show. No Firebase and no widgets, so they are unit-tested.

/// "$10", "$33.33", "-$10" or "+$50" from whole cents.
String money(num? cents, {bool signed = false}) {
  if (cents == null) return '-';
  final whole = cents.abs().toInt();
  final dollars = whole % 100 == 0 ? '${whole ~/ 100}' : '${whole ~/ 100}.${(whole % 100).toString().padLeft(2, '0')}';
  final sign = cents < 0 ? '-' : (signed && cents > 0 ? '+' : '');
  return '$sign\$$dollars';
}

/// One hole of the field document as a sentence. [name] gives a player's name for an id.
String holeLine(Map<String, dynamic> hole, String Function(String id) name) {
  final number = (hole['hole'] as num).toInt();
  final score = (hole['score'] as num?)?.toInt();
  final leaders = [for (final id in (hole['leaders'] as List?) ?? const []) name('$id')];
  final waiting = (hole['waitingOn'] as num?)?.toInt() ?? 0;
  switch (hole['status']) {
    case 'won':
      final winner = name('${hole['winnerId']}');
      final worth = (hole['skins'] as num?)?.toInt() ?? 1;
      final prize = worth > 1 ? '$worth skins ' : '';
      return 'Hole $number: $winner ${winner == 'You' ? 'win' : 'wins'} $prize' 'with $score${hole['grossBreak'] == true ? ', low gross broke the tie' : ''}';
    case 'tied':
      return 'Hole $number: tied at $score (${leaders.join(', ')}), ${hole['carries'] == true ? 'the skin carries to the next hole' : 'no skin'}';
    case 'none':
      if (hole['carries'] == true) return 'Hole $number: no skin, it carries to the next hole';
      return 'Hole $number: no skin${hole['cutShort'] == true ? ' (not played by everyone, so it does not count)' : ''}';
    default:
      if (hole['waitingForEarlier'] == true) return 'Hole $number: waiting on an earlier hole';
      final lead = leaders.isEmpty ? '' : ', low so far $score (${leaders.join(', ')})';
      return 'Hole $number: waiting on $waiting${lead.isEmpty ? '' : lead}';
  }
}

/// One payment on the settle-up list: "Alex pays Sam $20" (or "You pay Sam $20").
String transferLine(Map<String, dynamic> transfer, String Function(String id) name) {
  final from = name('${transfer['fromId']}');
  final to = name('${transfer['toId']}');
  return '$from ${from == 'You' ? 'pay' : 'pays'} ${to == 'You' ? 'you' : to} ${money(transfer['cents'] as num?)}';
}

/// Where one person stands: "Sam is owed $20", "You owe $10" or "Jo is square".
String balanceLine(String who, num cents) {
  final you = who == 'You';
  if (cents > 0) return '$who ${you ? 'are' : 'is'} owed ${money(cents)}';
  if (cents < 0) return '$who ${you ? 'owe' : 'owes'} ${money(cents.abs())}';
  return '$who ${you ? 'are' : 'is'} square';
}

/// The review sentence shown before the organizer saves, and again on the round.
String termsLine({
  required bool everyone,
  required bool unansweredIn,
  required bool net,
  int? entryCents,
  bool grossBreaksTie = false,
  bool carryOver = false,
}) {
  // Low gross only means something in a net game.
  final lowGross = net && grossBreaksTie;
  return [
    if (entryCents != null) '${money(entryCents)} entry',
    net ? 'net' : 'gross',
    lowGross ? 'low gross breaks net ties, other ties ${carryOver ? 'carry over' : 'wash'}' : (carryOver ? 'ties carry over' : 'ties wash'),
    everyone ? 'everyone is in' : 'players choose, unanswered are ${unansweredIn ? 'IN' : 'OUT'}',
    'locks when play starts',
  ].join(' · ');
}

/// Whether any of a group's cards has a hole on it: from then on the group's skins can no longer be set up.
bool groupHasScores(Iterable<Map<String, dynamic>> cards) {
  for (final card in cards) {
    final holes = card['holes'];
    if (holes is Map && holes.isNotEmpty) return true;
  }
  return false;
}

/// One round on the money board: "Round 2: pot $40 · live", with the pots of the groups' own games when there are any.
String roundMoneyLine(Map<String, dynamic> r) {
  if (r['kind'] == 'matchMoney') return 'Round ${r['number'] ?? ''} matches: ${money(r['entryCents'] as num?)} a point · ${r['status']}';
  if (r['kind'] == 'teamPot') return 'Team pot: pot ${money(r['potCents'] as num?)} · ${r['status'] == 'finalized' ? 'final' : 'still to finish'}';
  final status = '${r['status']}${r['status'] == 'cancelled' ? ', entries returned' : ''}';
  final groups = (r['groupGames'] as num?)?.toInt() ?? 0;
  final field = r['potCents'] as num?;
  if (groups == 0) return 'Round ${r['number'] ?? ''}: pot ${money(field)} · $status';
  final games = 'group ${groups == 1 ? 'game' : 'games'} ${money(r['groupPotCents'] as num?)}';
  final fieldOn = ((r['entryCents'] as num?) ?? 0) > 0 || (field ?? 0) > 0;
  return 'Round ${r['number'] ?? ''}: ${fieldOn ? 'pot ${money(field)}, ' : ''}$games · $status';
}

/// The terms of a playing group's own skins game, in one line. Players always choose and an unanswered player is out.
String groupTermsLine({required bool net, int? entryCents, bool grossBreaksTie = false, bool carryOver = false}) {
  final lowGross = net && grossBreaksTie;
  return [
    if (entryCents != null) '${money(entryCents)} entry',
    net ? 'net' : 'gross',
    lowGross ? 'low gross breaks net ties, other ties ${carryOver ? 'carry over' : 'wash'}' : (carryOver ? 'ties carry over' : 'ties wash'),
    'players choose, unanswered are OUT',
    "locks when your group's first score is entered",
  ].join(' · ');
}

/// Dollars typed by the organizer, or null when it is not an amount the server takes.
double? parseEntry(String text) {
  final clean = text.trim().replaceFirst('\$', '');
  if (!RegExp(r'^\d{1,5}(\.\d{1,2})?$').hasMatch(clean)) return null;
  final value = double.parse(clean);
  return value >= 0.01 && value <= 10000 ? value : null;
}

/// The evening before a round (6pm the day before, on this device) the "in or out?" notice starts to show.
DateTime? skinsNoticeFrom(String? date) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(date ?? '');
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!) - 1, 18);
}

bool skinsNoticeDue(String? date, DateTime now) {
  final from = skinsNoticeFrom(date);
  return from != null && !now.isBefore(from);
}

/// What the organizer chose at setup for the whole event, in one line.
String eventPlanLine(String? mode, {String? terms}) {
  switch (mode) {
    case 'same':
      return 'Same skins setup every round: ${terms ?? ''}'.trim();
    case 'each':
      return 'Skins are set up round by round.';
    case 'none':
      return 'No skins.';
    default:
      return 'Not set up yet.';
  }
}

/// The tick under the in/out buttons: how many other rounds the same answer would also cover.
String sameAnswerLine(int others) =>
    'Same answer for every round (also answers the other $others ${others == 1 ? 'round' : 'rounds'} that ${others == 1 ? 'has' : 'have'} not started). You can still change any round on its own.';

/// How many of these rounds have not started and are skins where players choose (the rounds a shared answer reaches).
int openChooseRounds(Iterable<Map<String, dynamic>> rounds) => rounds.where((r) {
      final skins = r['skins'];
      return r['status'] == 'scheduled' && skins is Map && skins['enabled'] == true && skins['participation'] == 'choose';
    }).length;
