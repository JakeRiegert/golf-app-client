// The skins money tracker's numbers: what each player's money would be after every hole. No Firebase and no widgets, so
// it is unit-tested. It reads the two documents the server already writes (skins/field and skins/fieldMoney) and decides
// nothing about who won: it only lays the server's answer out hole by hole.

class SkinHole {
  const SkinHole({required this.hole, required this.status, required this.winnerId, required this.skins, required this.carries, required this.grossBreak, required this.score, required this.leaders, this.waitingOn = 0, this.waitingForEarlier = false, this.cutShort = false});

  final int hole;
  // 'won', 'tied', 'none' or 'waiting', as the server writes it.
  final String status;
  final String? winnerId;
  // How many skins the hole was worth to its winner (more than 1 after a carry).
  final int skins;
  final bool carries;
  final bool grossBreak;
  final int? score;
  final List<String> leaders;
  // On an open hole: how many players still have to score it, and whether it waits on an earlier hole's carry.
  final int waitingOn;
  final bool waitingForEarlier;
  final bool cutShort;

  bool get won => status == 'won' && winnerId != null;
  bool get waiting => status != 'won' && status != 'tied' && status != 'none';

  factory SkinHole.fromMap(Map<String, dynamic> m) => SkinHole(
        hole: (m['hole'] as num).toInt(),
        status: '${m['status']}',
        winnerId: m['winnerId'] as String?,
        skins: ((m['skins'] as num?) ?? 1).toInt(),
        carries: m['carries'] == true,
        grossBreak: m['grossBreak'] == true,
        score: (m['score'] as num?)?.toInt(),
        leaders: [for (final id in (m['leaders'] as List?) ?? const []) '$id'],
        waitingOn: ((m['waitingOn'] as num?) ?? 0).toInt(),
        waitingForEarlier: m['waitingForEarlier'] == true,
        cutShort: m['cutShort'] == true,
      );
}

class SkinsTracker {
  const SkinsTracker({
    required this.holes,
    required this.series,
    required this.skinsBy,
    required this.moneyKnown,
    required this.perSkinCents,
    required this.potCents,
    required this.totalSkins,
    required this.isFinal,
    required this.net,
    this.scoring = 'net',
  });

  final List<SkinHole> holes;
  // For each player, a value before hole 1 and one after each hole (so holes.length + 1 of them): cents when
  // [moneyKnown], skins won otherwise.
  final Map<String, List<double>> series;
  final Map<String, int> skinsBy;
  // False for a spectator, who is never shown money.
  final bool moneyKnown;
  final int perSkinCents;
  final int potCents;
  final int totalSkins;
  final bool isFinal;
  // The server's own net per player in cents (empty when money is not known).
  final Map<String, int> net;
  // 'net' or 'gross', as the round plays skins.
  final String scoring;
  bool get isNet => scoring != 'gross';
  // True while any hole is still waiting on scores, so the amounts can still move.
  bool get hasOpenHoles => holes.any((h) => h.waiting);

  /// The last hole up to which every hole is settled (won, tied or no skin), in the order the holes are played, or null when
  /// the first one is still waiting on scores. Money only counts settled holes, so this is how far the number can be trusted.
  int? get settledThru {
    int? last;
    for (final h in holes) {
      if (h.waiting) break;
      last = h.hole;
    }
    return last;
  }

  // Players with the best result first: money when known, skins otherwise, then by id so the order is stable.
  List<String> get order {
    final ids = series.keys.toList();
    ids.sort((a, b) {
      final byValue = series[b]!.last.compareTo(series[a]!.last);
      return byValue != 0 ? byValue : a.compareTo(b);
    });
    return ids;
  }

  double finalOf(String id) => series[id]?.last ?? 0;

  /// The tallest stack of skins any single hole was worth, for scaling the bars (at least 1).
  int get mostAtStake {
    var most = 1;
    for (final h in holes) {
      if (h.won && h.skins > most) most = h.skins;
    }
    return most;
  }

  factory SkinsTracker.from(Map<String, dynamic> field, Map<String, dynamic>? money) {
    final holes = [for (final h in (field['holes'] as List?) ?? const []) SkinHole.fromMap(Map<String, dynamic>.from(h as Map))];
    final balances = money == null ? const <String, dynamic>{} : Map<String, dynamic>.from((money['balances'] as Map?) ?? const {});
    final moneyKnown = money != null && balances.isNotEmpty;
    final perSkin = ((money?['perSkinCents'] as num?) ?? 0).toInt();
    final pot = ((money?['potCents'] as num?) ?? 0).toInt();
    final total = ((field['totalSkins'] as num?) ?? holes.where((h) => h.won).fold<int>(0, (a, h) => a + h.skins)).toInt();
    final skinsBy = <String, int>{};
    for (final h in holes) {
      if (h.won) skinsBy[h.winnerId!] = (skinsBy[h.winnerId!] ?? 0) + h.skins;
    }
    final ids = moneyKnown ? balances.keys.toSet() : skinsBy.keys.toSet();
    final series = <String, List<double>>{};
    final net = <String, int>{};
    for (final id in ids) {
      final paidIn = moneyKnown ? ((balances[id] as Map)['paidIn'] as num? ?? 0).toDouble() : 0.0;
      final points = <double>[moneyKnown ? -paidIn : 0];
      var count = 0;
      for (final h in holes) {
        if (h.won && h.winnerId == id) count += h.skins;
        points.add(moneyKnown ? (total == 0 ? 0 : count * perSkin - paidIn) : count.toDouble());
      }
      if (moneyKnown) {
        net[id] = ((balances[id] as Map)['net'] as num? ?? 0).toInt();
        // The server's own number is the last word (it also settles spare cents), so the line always ends on it.
        if (points.length > 1) points[points.length - 1] = net[id]!.toDouble();
        if (total == 0) points[0] = 0;
      }
      series[id] = points;
    }
    return SkinsTracker(
      holes: holes,
      series: series,
      skinsBy: skinsBy,
      moneyKnown: moneyKnown,
      perSkinCents: perSkin,
      potCents: pot,
      totalSkins: total,
      isFinal: field['status'] == 'final',
      net: net,
      scoring: '${field['scoring'] ?? 'net'}',
    );
  }
}
