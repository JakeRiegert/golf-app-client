// The activity feed as plain data and plain sentences (blueprint requirement 39). Plain Dart, no Flutter, so it is
// unit tested. The server writes one event per meaningful change; this turns an event into a line a player can read.
// Names are never stored in events, only ids, so the caller supplies a name lookup.

import 'match_model.dart' show decisionShort;
import 'side_score_model.dart' show sideTitle, storyLine;
import 'skins_model.dart';
import 'team_model.dart' show cupLine, cupPeople, potPlacesText;

const List<String> feedCategories = ['essentials', 'changes', 'roster', 'scoring', 'moments'];

class FeedEvent {
  FeedEvent({
    required this.id,
    required this.type,
    required this.category,
    required this.actorId,
    required this.targetPlayerId,
    required this.changes,
    required this.data,
    required this.at,
  });

  final String id;
  final String type;
  final String category;
  final String? actorId;
  final String? targetPlayerId;
  final Map<String, dynamic> changes;
  final Map<String, dynamic> data;
  final DateTime? at;

  factory FeedEvent.fromMap(String id, Map<String, dynamic> map) {
    Map<String, dynamic> asMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    final at = map['at'];
    return FeedEvent(
      id: id,
      type: '${map['type'] ?? ''}',
      category: '${map['category'] ?? 'changes'}',
      actorId: map['actorId'] as String?,
      targetPlayerId: map['targetPlayerId'] as String?,
      changes: asMap(map['changes']),
      data: asMap(map['data']),
      // A Firestore Timestamp has toDate(); tests pass a DateTime. A just-written event can briefly have no time yet.
      at: at is DateTime ? at : (at != null ? (at as dynamic).toDate() as DateTime : null),
    );
  }

  /// Every player this event names, so their names can be looked up once.
  Set<String> people() => {
    ?actorId,
    ?targetPlayerId,
    if (type == 'cup_dormant' || type == 'cup_decided') ...cupPeople(data),
    if (type == 'side_hole_story') for (final id in (data['playerIds'] as List?) ?? const []) '$id',
    for (final key in ['marked', 'cleared'])
      for (final id in (data[key] as List?) ?? const []) '$id',
    // The players a correction moved skins money or skins to, and who paid whom: the line names them all.
    for (final key in ['correctedPlayerId', 'fromId', 'toId'])
      if (data[key] is String) data[key] as String,
    for (final key in ['skins', 'groupSkins'])
      if (data[key] is Map) ...[
        for (final id in ((data[key] as Map)['money'] as Map?)?.keys ?? const []) '$id',
        for (final h in ((data[key] as Map)['holes'] as List?) ?? const [])
          if (h is Map && h['to'] != null) '${h['to']}',
      ],
    for (final change in changes.entries)
      if (change.key == 'coAdminId') ...[
        if ((change.value as Map)['from'] is String) (change.value as Map)['from'] as String,
        if ((change.value as Map)['to'] is String) (change.value as Map)['to'] as String,
      ],
  };
}

/// Both lists merged, newest first, one entry per event id.
List<FeedEvent> mergeEvents(Iterable<List<FeedEvent>> lists) {
  final byId = <String, FeedEvent>{};
  for (final list in lists) {
    for (final e in list) {
      byId[e.id] = e;
    }
  }
  final all = byId.values.toList();
  // An event with no time yet is the newest thing there is.
  all.sort((a, b) => (b.at ?? DateTime.fromMillisecondsSinceEpoch(1 << 50)).compareTo(a.at ?? DateTime.fromMillisecondsSinceEpoch(1 << 50)));
  return all;
}

/// Group skins changes write one note for each player they touch, and every note reads the same: a correction that
/// moves a skin, new terms that clear everyone's answer, an organizer putting a player in or out after the group teed
/// off. A reader who can see more than one of them (an organizer, or someone who is both) would read the same line
/// several times, so only one of each is kept: the one addressed to [me] when there is one.
List<FeedEvent> dedupeGroupSkinsNotes(List<FeedEvent> events, {String? me}) {
  String? keyOf(FeedEvent e) {
    final d = e.data;
    final at = e.at?.millisecondsSinceEpoch;
    switch (e.type) {
      case 'group_skins_moved':
        return '${e.type}|${d['roundId']}|${d['hole']}|${d['correctedPlayerId']}|${e.actorId}|$at';
      case 'group_skins_answers_cleared':
        return '${e.type}|${d['roundId']}|${d['groupId']}|${d['off']}|${d['entry']}|${e.actorId}|$at';
      case 'group_skins_lineup_fixed':
        return '${e.type}|${d['roundId']}|${d['groupId']}|${d['playerId']}|${d['in']}|${e.actorId}|$at';
    }
    return null;
  }

  final kept = <String, FeedEvent>{};
  for (final e in events) {
    final key = keyOf(e);
    if (key == null) continue;
    final have = kept[key];
    if (have == null || (e.targetPlayerId == me && have.targetPlayerId != me)) kept[key] = e;
  }
  final keep = kept.values.map((e) => e.id).toSet();
  return [for (final e in events) if (keyOf(e) == null || keep.contains(e.id)) e];
}

String _number(Object? value) {
  if (value is! num) return '$value';
  return value == value.roundToDouble() ? '${value.toInt()}' : '$value';
}

String _list(List<String> items) {
  if (items.length <= 1) return items.join();
  return '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
}

const _fieldWords = {
  'name': 'the name',
  'startDate': 'the start date',
  'endDate': 'the end date',
  'visibility': 'who can watch',
  'wagerPotAmount': 'the team pot',
  'defaultHolesPlanned': 'the default number of holes',
  'defaultMaxGroupSize': 'the default group size',
  'defaultScoring': 'the default scoring',
  'timeZone': 'the time zone',
};

const _roundFieldWords = {
  'name': 'the name',
  'date': 'the date',
  'timeZone': 'the time zone',
  'holesPlanned': 'the holes',
  'firstHole': 'the starting hole',
  'maxGroupSize': 'the group size',
  'skippedHoles': 'the skipped holes',
  'course': 'the course',
  'defaultTeeId': 'the default tee',
  'formats': 'the formats',
  'scoring': 'the scoring rules',
  'skins': 'the skins',
};

/// One event as a sentence. [name] gives a player's display name for an id; [me] is the signed-in player's id, so the
/// feed can say "You" instead of a name.
String describeEvent(FeedEvent e, String Function(String id) name, {String? me}) {
  String who(String? id) => id == null ? 'Someone' : (id == me ? 'You' : name(id));
  String whose(String? id) => id == null ? "someone's" : (id == me ? 'your' : "${name(id)}'s");
  String whom(String? id) => id == null ? 'someone' : (id == me ? 'you' : name(id));
  final actor = who(e.actorId);
  final target = whom(e.targetPlayerId);
  final number = e.data['number'];
  final round = number is num ? 'Round ${number.toInt()}' : 'a round';
  final reason = e.data['reason'];
  final because = reason is String && reason.isNotEmpty && e.type != 'tournament_updated' && e.type != 'groups_changed' ? ' Reason: $reason.' : '';

  switch (e.type) {
    case 'tournament_started':
      return '$actor started the tournament. Teams and handicaps are now locked for players.';
    case 'tournament_reopened':
      return '$actor reopened the tournament. Players can change their team and handicap again.';
    case 'tournament_updated':
      if (e.data['reason'] == 'round_date') return '$actor moved the tournament dates to fit a round.';
      final fields = [for (final key in e.changes.keys) _fieldWords[key] ?? key];
      return fields.isEmpty ? '$actor changed the tournament details.' : '$actor changed ${_list(fields)} of the tournament.';
    case 'teams_created':
      final names = [for (final n in (e.data['names'] as List?) ?? const []) '$n'];
      final count = (e.data['count'] as num?)?.toInt() ?? names.length;
      return '$actor created $count ${count == 1 ? 'team' : 'teams'}${names.isEmpty ? '' : ': ${_list(names)}'}.';
    case 'team_updated':
      return '$actor updated a team.';
    case 'team_deleted':
      final team = e.data['name'];
      return '$actor deleted ${team is String ? 'the team $team' : 'a team'}.';
    case 'team_assigned':
      final to = e.changes['teamId'] is Map ? (e.changes['teamId'] as Map)['to'] : null;
      final teamName = e.data['teamName'];
      return to == null ? '$actor took $target off their team.' : '$actor put $target on ${teamName is String ? teamName : 'a team'}.';
    case 'handicap_changed':
      final change = e.changes['handicap'];
      final from = change is Map ? change['from'] : null;
      final to = change is Map ? change['to'] : null;
      if (to == null) return "$actor cleared ${whose(e.targetPlayerId)} handicap.";
      return "$actor set ${whose(e.targetPlayerId)} handicap to ${_number(to)}${from == null ? '' : ' (was ${_number(from)})'}.";
    case 'co_admin_changed':
      final change = e.changes['coAdminId'];
      final to = change is Map ? change['to'] : null;
      return to == null ? '$actor removed ${whom(e.targetPlayerId)} as co-admin.' : '$actor made ${whom('$to')} the co-admin.';
    case 'player_joined':
      return '${who(e.targetPlayerId)} joined the tournament.';
    case 'player_removed':
      return e.data['withdrawn'] == true
          ? '$actor withdrew $target from the tournament. Their record is kept.'
          : '$actor removed $target from the tournament.';
    case 'round_created':
      final label = e.data['name'] is String && (e.data['name'] as String).isNotEmpty ? '$round (${e.data['name']})' : round;
      final course = e.data['courseName'];
      return '$actor added $label${e.data['date'] != null ? ' on ${e.data['date']}' : ''}${course is String ? ' at $course' : ''}.';
    case 'round_updated':
      final fields = [for (final key in e.changes.keys) _roundFieldWords[key] ?? key];
      return fields.isEmpty ? "$actor changed $round's settings." : "$actor changed ${_list(fields)} for $round.";
    case 'round_deleted':
      return '$actor deleted $round.';
    case 'round_started':
      return e.data['auto'] == true ? '$round started with its first score.' : '$actor started $round.';
    case 'groups_changed':
      return e.data['reason'] == 'player_removed' ? "A removed player was taken out of $round's groups." : "$actor set the groups for $round.";
    case 'tee_time_changed':
      final moved = (e.data['count'] as num?)?.toInt() ?? 0;
      return 'Tee times moved for $round${moved > 0 ? ' ($moved ${moved == 1 ? 'group' : 'groups'})' : ''}. Check your group time.';
    case 'round_players_changed':
      final tees = (e.data['teesChanged'] as num?)?.toInt() ?? 0;
      final checkIns = (e.data['checkInsChanged'] as num?)?.toInt() ?? 0;
      final whoFor = e.targetPlayerId != null ? target : '${e.data['players'] ?? 'some'} players';
      final what = [if (tees > 0) 'tee', if (checkIns > 0) 'check-in'].join(' and ');
      return '$actor changed the ${what.isEmpty ? 'tee or check-in' : what} for $whoFor in $round.';
    case 'round_ended':
      final incomplete = (e.data['incompleteCards'] as num?)?.toInt() ?? 0;
      return '$actor ended $round.${incomplete > 0 ? ' $incomplete ${incomplete == 1 ? 'card is' : 'cards are'} incomplete.' : ''} Only the organizer can change scores now.';
    case 'round_cancelled':
      return '$actor cancelled $round. Its scores are kept but do not count.$because';
    case 'match_settings_changed':
      // The server sends the settings before and after, as from and to.
      final after = e.data['to'];
      if (after is! Map || after['enabled'] != true) return '$actor turned match play off for $round.';
      return '$actor set match play for $round.';
    case 'team_competition_changed':
      return '$actor turned the team competition ${e.data['enabled'] == true ? 'on' : 'off'}.';
    case 'cup_dormant':
      return cupLine('dormant', e.data, name);
    case 'cup_decided':
      return cupLine('decided', e.data, name);
    case 'team_pot_changed':
      final potTo = e.data['to'];
      final places = potTo is Map && potTo['places'] is List ? [for (final p in potTo['places'] as List) p as num] : <num>[100];
      return '$actor set the team pot to ${potPlacesText(places)}, ${potTo is Map && potTo['tie'] == 'tiebreak' ? 'ties for first settled by a tiebreaker' : 'ties split'}.';
    case 'team_pot_tiebreak_set':
      final note = e.data['note'];
      if (e.data['teamId'] == null) return '$actor took back the team pot tiebreaker result.';
      return '$actor named ${e.data['teamName'] ?? 'a team'} the winner of the team pot tiebreaker${note is String && note.isNotEmpty ? ' ($note)' : ''}.';
    case 'round_team_points_changed':
      final to = e.data['to'];
      final source = to is Map ? to['source'] : null;
      final stableford = to is Map && to['aggregate'] is Map && (to['aggregate'] as Map)['format'] == 'stableford';
      final what = source == 'match' ? 'the matches' : (source == 'aggregate' ? (stableford ? "each team's best Stableford totals" : "each team's best scores") : 'nothing');
      return '$actor set the team points for $round to come from $what.';
    case 'hole_conceded':
      // Name the side that gave the hole up: an organizer can record it for them.
      final side = [for (final id in (e.data['playerIds'] as List?) ?? const []) '$id'];
      final conceded = side.isEmpty || side.contains(e.actorId)
          ? '$actor conceded'
          : '$actor recorded that ${side.map(whom).join(' & ')} conceded';
      return '$conceded hole ${e.data['hole']} in $round. The hole goes to the other side.';
    case 'concession_undone':
      return '$actor took back the concession of hole ${e.data['hole']} in $round.';
    case 'match_decision_set':
      return '$actor decided an unfinished match part in $round: ${decisionShort('${e.data['to']}')}.';
    case 'skins_settings_changed':
      if (e.data['enabled'] != true) return '$actor turned skins off for $round.';
      final entry = e.data['entry'];
      final cleared = (e.data['answersCleared'] as num?)?.toInt() ?? 0;
      return '$actor set skins for $round${entry is num ? ': ${money((entry * 100).round())} entry' : ''}.${cleared > 0 ? ' The terms changed, so answer in or out again.' : ''}';
    case 'skins_plan_changed':
      if (e.data['mode'] != 'same') return '$actor set skins for the event: ${e.data['mode'] == 'each' ? 'set up round by round' : 'no skins'}.';
      final planEntry = e.data['entry'];
      final planned = (e.data['rounds'] as num?)?.toInt() ?? 0;
      return '$actor set the same skins for every round${planEntry is num ? ': ${money((planEntry * 100).round())} entry' : ''}. '
          '${planned == 0 ? 'Rounds added later take it.' : '$planned ${planned == 1 ? 'round that has' : 'rounds that have'} not started took it, and so will rounds added later.'}'
          '${((e.data['answersCleared'] as num?)?.toInt() ?? 0) > 0 ? ' The terms changed, so answer in or out again.' : ''}';
    case 'skins_entry_set':
      return '$actor put $target ${e.data['in'] == true ? 'in' : 'out of'} ${e.data['groupId'] == null ? 'skins' : (e.targetPlayerId == me ? "your group's skins" : "their group's skins")} for $round.';
    case 'group_skins_answers_cleared':
      // Addressed to a player. An organizer who reads it without being that player is told it in the third person.
      final mineCleared = e.targetPlayerId == me;
      if (e.data['off'] == true) return mineCleared ? '$actor turned off your group\'s skins for $round, so your answer is gone.' : '$actor turned off a group\'s skins for $round, so its players\' answers are gone.';
      final clearedEntry = e.data['entry'];
      final clearedTerms = clearedEntry is num ? ' to a ${money((clearedEntry * 100).round())} entry' : '';
      return mineCleared ? '$actor changed your group\'s skins for $round$clearedTerms, so answer in or out again.' : '$actor changed a group\'s skins for $round$clearedTerms, so its players answer in or out again.';
    case 'group_skins_lineup_fixed':
      return '$actor put ${whom('${e.data['playerId']}')} ${e.data['in'] == true ? 'in' : 'out of'} ${e.targetPlayerId == me ? 'your group\'s skins' : 'their group\'s skins'} for $round. The game is worked out again from hole 1.';
    case 'group_skins_moved':
      final fixed = e.data['correctedPlayerId'];
      return '$actor corrected ${whose('$fixed')} score on hole ${e.data['hole']} in $round.${_skinsMoved(e.data['groupSkins'], whom, label: 'Group skins')}';
    case 'skins_answer_voided':
      return 'An earlier score arrived late, so ${whose(e.targetPlayerId)} later skins answer for $round no longer counts: ${e.data['in'] == true ? 'in' : 'out'}.';
    case 'skins_payment_received':
      final cents = (e.data['cents'] as num?) ?? 0;
      return '${who('${e.data['fromId']}')} paid ${whom('${e.data['toId']}')} ${money(cents)}, marked received by ${whom(e.actorId)}.';
    case 'skins_payment_undone':
      final cents = (e.data['cents'] as num?) ?? 0;
      return '$actor took back the ${money(cents)} payment from ${whom('${e.data['fromId']}')} to ${whom('${e.data['toId']}')}. It is owed again.';
    case 'skins_money_visibility_changed':
      return '$actor turned the skins money board ${e.data['visible'] == true ? 'on' : 'off'} for spectators.';
    case 'score_corrected':
    case 'own_score_corrected':
      final entry = e.changes.entries.isEmpty ? null : e.changes.entries.first.value;
      final from = entry is Map ? entry['from'] : null;
      final to = entry is Map ? entry['to'] : null;
      final hole = e.data['hole'];
      final pickup = e.data['kind'] == 'pickup' ? ' (pickup)' : '';
      final moved = _skinsMoved(e.data['skins'], whom) + _skinsMoved(e.data['groupSkins'], whom, label: 'Group skins');
      if (e.type == 'own_score_corrected') {
        final side = e.data['sideId'] != null;
        final theirs = e.actorId == me ? (side ? "your OWN side's" : 'YOUR OWN') : (side ? "their OWN side's" : 'their OWN');
        return '$actor changed $theirs score on hole $hole in $round${from == null ? '' : ' from ${_number(from)}'} to ${_number(to)}$pickup.$because$moved';
      }
      return from == null
          ? '$actor entered ${whose(e.targetPlayerId)} score on hole $hole in $round: ${_number(to)}$pickup.$because$moved'
          : "$actor corrected ${whose(e.targetPlayerId)} score on hole $hole in $round from ${_number(from)} to ${_number(to)}$pickup.$because$moved";
    case 'playing_handicap_changed':
      final change = e.changes['handicap'];
      final from = change is Map ? change['from'] : null;
      final to = change is Map ? change['to'] : null;
      if (to == null) return "$actor removed ${whose(e.targetPlayerId)} handicap override for $round.$because";
      return "$actor set ${whose(e.targetPlayerId)} handicap for $round to ${_number(to)}${from == null ? '' : ' (was ${_number(from)})'}.$because";
    case 'card_incomplete':
      return 'A group finished its card with holes missing in $round.';
    case 'card_marked_incomplete':
      final marked = [for (final id in (e.data['marked'] as List?) ?? const []) whom('$id')];
      final cleared = [for (final id in (e.data['cleared'] as List?) ?? const []) whom('$id')];
      final parts = [
        if (marked.isNotEmpty) '$actor marked ${_list(marked)} incomplete in $round.$because',
        if (cleared.isNotEmpty) "$actor cleared the incomplete mark for ${_list(cleared)} in $round.",
      ];
      return parts.isEmpty ? '$actor changed incomplete cards in $round.' : parts.join(' ');
    case 'side_hole_story':
      final side = sideTitle([for (final id in (e.data['playerIds'] as List?) ?? const []) name('$id')]);
      return '$side, $round. ${storyLine(e.data, name)}';
    case 'late_score_added':
      return 'A score typed before the round ended arrived late and was added. The organizer will check it.';
    default:
      return 'Something changed in the tournament.';
  }
}

// What a correction did to skins and money, when it did anything.
String _skinsMoved(Object? skins, String Function(String? id) whom, {String label = 'Skins'}) {
  if (skins is! Map) return '';
  // Always the same order, so everyone reads the same sentence.
  final holes = [...((skins['holes'] as List?) ?? const []).cast<Map>()]..sort((a, b) => (a['hole'] as num).compareTo(b['hole'] as num));
  final money = [...((skins['money'] as Map?) ?? const {}).entries]..sort((a, b) => '${a.key}'.compareTo('${b.key}'));
  final parts = <String>[
    for (final h in holes)
      'hole ${h['hole']} now ${h['to'] == null ? 'has no skin' : 'goes to ${whom('${h['to']}')}'}',
    for (final e in money)
      '${whom('${e.key}')} ${(e.value as num) > 0 ? '+' : '-'}\$${_number((e.value as num).abs() / 100)}',
  ];
  return parts.isEmpty ? '' : ' $label moved: ${parts.join(', ')}.';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today 4:31 pm", "Yesterday 9:05 am" or "Dec 12, 4:31 pm". [at] and [now] are in the same (local) time.
String whenText(DateTime? at, DateTime now) {
  if (at == null) return 'just now';
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final clock = '$hour:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'am' : 'pm'}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today $clock';
  if (diff == 1) return 'Yesterday $clock';
  return '${_months[at.month - 1]} ${at.day}, $clock';
}
