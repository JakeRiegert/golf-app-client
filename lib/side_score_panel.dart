import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'best_ball_model.dart';
import 'dialog_utils.dart';
import 'leaderboard_model.dart' show finalLine;
import 'rounds_section.dart' show playerNameOf;
import 'side_score_model.dart';
import 'skins_panel.dart' show sendCall;

// Scramble, alternate shot and double alternate shot (debug harness, throwaway UI). One ball and one score per side.
// The server works out every handicap, place and award (functions/src/sideScores.ts); these widgets read its documents,
// send the setup, and collect a side's score with (for a scramble) whose shots were used.

/// A round's side board: gross or net, and the awards. Shows nothing when the round does not play a one-ball format.
class RoundSidePanel extends StatefulWidget {
  const RoundSidePanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.myId});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final String myId;

  @override
  State<RoundSidePanel> createState() => _RoundSidePanelState();
}

class _RoundSidePanelState extends State<RoundSidePanel> {
  bool _net = true;

  @override
  Widget build(BuildContext context) {
    final setup = sideSetupOf(widget.round);
    if (setup == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('tournaments')
          .doc(widget.tournamentId)
          .collection('rounds')
          .doc(widget.roundId)
          .collection('standings')
          .doc('sideScore')
          .snapshots(),
      builder: (context, snapshot) {
        final standings = snapshot.data?.data();
        final entries = bestBallOrdered(bestBallEntries(standings), net: _net);
        final ids = {for (final e in entries) ...e.playerIds};
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(sideFormatName(setup), style: theme.textTheme.titleLarge),
              Text(sideFormatLine(setup), style: theme.textTheme.bodySmall),
              Text(standings == null ? 'No scores yet.' : (standings['ended'] == true ? finalLine(standings) : 'Provisional, live.'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: false, label: Text('Gross')), ButtonSegment(value: true, label: Text('Net'))],
                selected: {_net},
                onSelectionChanged: (v) => setState(() => _net = v.first),
              ),
              const SizedBox(height: 8),
              if (entries.isEmpty)
                const Text('No sides yet. The organizer sets them on each group (Set sides).')
              else
                FutureBuilder<List<String>>(
                  future: Future.wait([for (final id in ids) playerNameOf(id)]),
                  builder: (context, names) {
                    final list = names.data;
                    if (list == null) return const LinearProgressIndicator();
                    final byId = {for (var i = 0; i < ids.length; i++) ids.elementAt(i): list[i]};
                    String name(String id) => byId[id] ?? '...';
                    String sideName(String sideId) {
                      final e = entries.where((x) => x.sideId == sideId).firstOrNull;
                      return e == null ? '...' : sideTitle([for (final id in e.playerIds) name(id)]);
                    }

                    final scratch = bestBallScratch(standings);
                    final mine = entries.where((e) => e.playerIds.contains(widget.myId)).firstOrNull;
                    final awards = standings?['awards'];
                    final stories = (awards is Map ? awards['stories'] as List? : null) ?? const [];
                    final even = awards is Map ? evenStevenLine(awards, sideName) : null;
                    final myAwards = mine == null ? const <AwardLine>[] : awardLines(awards is Map ? awards : null, name, sideId: mine.sideId);
                    final fieldAwards = awardLines(awards is Map ? awards : null, name);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columnSpacing: 14,
                            horizontalMargin: 8,
                            headingRowHeight: 36,
                            dataRowMinHeight: 34,
                            dataRowMaxHeight: 38,
                            columns: const [
                              DataColumn(label: Text('Pos')),
                              DataColumn(label: Text('Side')),
                              DataColumn(label: Text('Score')),
                              DataColumn(label: Text('Thru')),
                              DataColumn(label: Text('Hcp')),
                            ],
                            rows: [
                              for (final e in entries)
                                DataRow(
                                  color: e.playerIds.contains(widget.myId) ? WidgetStatePropertyAll(theme.colorScheme.primaryContainer.withValues(alpha: 0.4)) : null,
                                  cells: [
                                    DataCell(Text(bestBallPos(e, net: _net))),
                                    DataCell(Text(sideTitle([for (final id in e.playerIds) name(id)]))),
                                    DataCell(Text(bestBallScore(e, net: _net), style: const TextStyle(fontWeight: FontWeight.bold))),
                                    DataCell(Text(e.thru == 0 ? '-' : '${e.thru}')),
                                    DataCell(Text('${sideHandicapOf(standings, e.sideId) ?? '-'}')),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (_net && scratch.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('No handicap, played as scratch: ${scratch.map(name).join(', ')}.', style: theme.textTheme.bodySmall),
                          ),
                        if (myAwards.isNotEmpty) ..._awardsBlock(theme, 'Your side', myAwards, null),
                        if (fieldAwards.isNotEmpty || even != null)
                          ..._awardsBlock(theme, 'Across the field', fieldAwards, even == null ? null : 'Even Steven: $even'),
                        if (stories.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text('Best holes', style: theme.textTheme.titleSmall),
                          for (final s in stories.take(6))
                            if (s is Map) Text('${sideName('${s['sideId']}')} · ${storyLine(s, name)}', style: theme.textTheme.bodySmall),
                        ],
                      ],
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _awardsBlock(ThemeData theme, String title, List<AwardLine> lines, String? extra) => [
    const SizedBox(height: 10),
    Text('Awards · $title', style: theme.textTheme.titleSmall),
    for (final l in lines)
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text.rich(TextSpan(children: [TextSpan(text: '${l.title}: ', style: const TextStyle(fontWeight: FontWeight.bold)), TextSpan(text: l.text)])),
      ),
    if (extra != null) Text(extra),
  ];
}

// ---- The organizer's setup box on a round card ---------------------------------------------------------------------

class SideFormatSettingsPanel extends StatefulWidget {
  const SideFormatSettingsPanel({super.key, required this.tournamentId, required this.roundId, required this.round, required this.canEdit});

  final String tournamentId;
  final String roundId;
  final Map<String, dynamic> round;
  final bool canEdit;

  @override
  State<SideFormatSettingsPanel> createState() => _SideFormatSettingsPanelState();
}

class _SideFormatSettingsPanelState extends State<SideFormatSettingsPanel> {
  bool _busy = false;

  Future<void> _setUp() async {
    final setup = sideSetupOf(widget.round);
    final others = [
      for (final f in (widget.round['formats'] as List?) ?? const [])
        if (f is Map && (f['formatId'] == 'stableford' || f['formatId'] == 'bestBall')) f['formatId'] == 'bestBall' ? 'best ball' : 'Stableford',
    ];
    final choice = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _SideSetupDialog(setup: setup, tiebreak: (widget.round['scoring'] as Map?)?['tiebreak'], replaces: others),
    );
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final off = choice['off'] == true;
      await sendCall(context, 'updateRound', {
        'tournamentId': widget.tournamentId,
        'roundId': widget.roundId,
        'formats': off ? sideFormatsOff() : sideFormatsFor('${choice['kind']}', choice['config'] as Map<String, Object?>),
        if (!off) 'scoring': {'tiebreak': choice['tiebreak'] == 'none' ? null : choice['tiebreak']},
      }, done: off ? 'Back to an ordinary round.' : 'Saved.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setup = sideSetupOf(widget.round);
    final status = (widget.round['status'] as String?) ?? 'scheduled';
    final editable = widget.canEdit && (status == 'scheduled' || status == 'live');
    if (setup == null && !editable) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Scramble / alternate shot', style: theme.textTheme.titleSmall),
        Text(
          setup == null
              ? 'One ball per side, one score per side. Off.'
              : '${sideFormatName(setup)}. ${sideFormatLine(setup)} Sides are set on each group. This round has no individual scores, so stroke play, Stableford, best ball, skins and group skins are not available for it. Match play between the sides, and team points from those matches, do work.',
          style: theme.textTheme.bodySmall,
        ),
        if (editable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _setUp,
              icon: const Icon(Icons.sports_golf),
              label: Text(setup == null ? 'Set up scramble or alternate shot' : 'Change'),
            ),
          ),
      ],
    );
  }
}

class _SideSetupDialog extends StatefulWidget {
  const _SideSetupDialog({required this.setup, required this.tiebreak, required this.replaces});

  final SideSetup? setup;
  final Object? tiebreak;
  final List<String> replaces;

  @override
  State<_SideSetupDialog> createState() => _SideSetupDialogState();
}

class _SideSetupDialogState extends State<_SideSetupDialog> {
  // 'scramble', 'alternate' or 'double'.
  late String _kind = widget.setup == null ? 'scramble' : (widget.setup!.isScramble ? 'scramble' : (widget.setup!.variant == 'double' ? 'double' : 'alternate'));
  late final TextEditingController _minDrives = TextEditingController(text: '${widget.setup?.minDrives ?? 0}');
  late final TextEditingController _allowance = TextEditingController(text: '${widget.setup != null && !widget.setup!.isScramble ? widget.setup!.allowancePercent : 50}');
  late final Map<int, TextEditingController> _shares = {
    for (final size in [2, 3, 4]) size: TextEditingController(text: (widget.setup?.shares[size] ?? defaultScrambleShares[size]!).join(', ')),
  };
  late bool _credits = widget.setup?.credits ?? true;
  late String _tiebreak = widget.tiebreak is String ? widget.tiebreak as String : (widget.setup == null ? 'hardestHoles' : 'none');
  String? _error;

  @override
  void dispose() {
    _minDrives.dispose();
    _allowance.dispose();
    for (final c in _shares.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?>? _build() {
    if (_kind == 'scramble') {
      final minDrives = int.tryParse(_minDrives.text.trim());
      if (minDrives == null || minDrives < 0 || minDrives > 18) {
        setState(() => _error = 'Minimum drives is a whole number from 0 to 18.');
        return null;
      }
      final shares = <String, List<int>>{};
      for (final e in _shares.entries) {
        final parts = e.value.text.split(',').map((s) => int.tryParse(s.trim())).toList();
        if (parts.length != e.key || parts.any((p) => p == null || p < 0 || p > 100)) {
          setState(() => _error = 'Handicap shares for ${e.key} players: ${e.key} whole percentages, lowest handicap first.');
          return null;
        }
        shares['${e.key}'] = [for (final p in parts) p!];
      }
      return {'kind': 'scramble', 'tiebreak': _tiebreak, 'config': <String, Object?>{'shares': shares, 'minDrives': minDrives, 'credits': _credits}};
    }
    final pct = int.tryParse(_allowance.text.trim());
    if (pct == null || pct < 0 || pct > 100) {
      setState(() => _error = 'The allowance is a whole number from 0 to 100.');
      return null;
    }
    return {
      'kind': 'alternateShot',
      'tiebreak': _tiebreak,
      'config': <String, Object?>{'variant': _kind == 'double' ? 'double' : 'standard', 'allowancePercent': pct},
    };
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Scramble / alternate shot'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Each side plays one ball and shares one score. Set the sides on each group.'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Format'),
            items: const [
              DropdownMenuItem(value: 'scramble', child: Text('Scramble (best shot each time)')),
              DropdownMenuItem(value: 'alternate', child: Text('Alternate shot (partners alternate)')),
              DropdownMenuItem(value: 'double', child: Text('Double alternate (both tee off, better ball alternated)')),
            ],
            onChanged: (v) => setState(() => _kind = v ?? 'scramble'),
          ),
          const SizedBox(height: 8),
          if (_kind == 'scramble') ...[
            TextField(controller: _minDrives, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum drives per player (0 = no minimum)')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Track whose shot was used'),
              subtitle: const Text('Powers MVP, Big stick, Seed planter, The Putter, Vibes guy and more.'),
              value: _credits,
              onChanged: (v) => setState(() => _credits = v),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Handicap shares (USGA recommended)'),
              children: [
                for (final size in [2, 3, 4])
                  TextField(controller: _shares[size], decoration: InputDecoration(labelText: '$size players, % of each course handicap, lowest first')),
              ],
            ),
          ] else
            TextField(controller: _allowance, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Handicap, % of the two added together (USGA recommends 50)')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _tiebreak,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tie-break'),
            items: [for (final e in tiebreakChoices.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _tiebreak = v ?? 'none'),
          ),
          const SizedBox(height: 8),
          const Text('A player with no handicap plays as scratch (0).'),
          if (widget.replaces.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('This turns off ${widget.replaces.join(' and ')} for this round: there are no individual scores.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
      if (widget.setup != null) TextButton(onPressed: () => popDialog(context, <String, Object?>{'off': true}), child: const Text('Turn off')),
      FilledButton(
        onPressed: () {
          final built = _build();
          if (built != null) popDialog(context, built);
        },
        child: const Text('Save'),
      ),
    ],
  );
}

// ---- Entering a side's score ---------------------------------------------------------------------------------------

/// One side's card on the Score page: the strokes, and (for a scramble that tracks them) whose shots were used. Saving is
/// one write that carries both. Everything optional below the score is a tap on a name.
class SideEntry extends StatefulWidget {
  const SideEntry({
    super.key,
    required this.title,
    required this.members,
    required this.names,
    required this.par,
    required this.yards,
    required this.max,
    required this.noPickups,
    required this.savedStrokes,
    required this.savedPickup,
    required this.savedCredits,
    required this.lastCredits,
    required this.keepsCredits,
    required this.handicapNote,
    required this.driveNotes,
    required this.stateText,
    required this.stateBad,
    required this.locked,
    required this.onSave,
    required this.onPickup,
  });

  final String title;
  final List<String> members;
  final Map<String, String> names;
  final int par;
  final int? yards;
  final int max;
  final bool noPickups;
  final int? savedStrokes;
  final bool savedPickup;
  final CreditsDraft savedCredits;

  /// The credits picked on the hole before (so the same people are one tap away).
  final CreditsDraft? lastCredits;
  final bool keepsCredits;
  final String? handicapNote;
  final List<DriveLine> driveNotes;
  final String? stateText;
  final bool stateBad;
  final bool locked;
  final void Function(int strokes, Map<String, Object?>? credits) onSave;
  final void Function(Map<String, Object?>? credits) onPickup;

  @override
  State<SideEntry> createState() => _SideEntryState();
}

class _SideEntryState extends State<SideEntry> {
  int? _draft;
  late CreditsDraft _credits = widget.savedCredits.copy();
  bool _creditsTouched = false;
  bool _more = false;

  @override
  void didUpdateWidget(covariant SideEntry old) {
    super.didUpdateWidget(old);
    if (!_creditsTouched && !widget.savedCredits.sameAs(old.savedCredits)) _credits = widget.savedCredits.copy();
  }

  String _name(String id) => widget.names[id] ?? '...';

  void _pick(String slot, String id) => setState(() {
    _creditsTouched = true;
    final current = slot == 'drive' ? _credits.drive : (slot == 'approach' ? _credits.approach : _credits.putt);
    final value = current == id ? null : id;
    switch (slot) {
      case 'drive':
        _credits.drive = value;
        if (_credits.droveGreen) _credits.approach = value;
      case 'approach':
        _credits.approach = value;
      default:
        _credits.putt = value;
    }
  });

  void _toggleGreen(bool on) => setState(() {
    _creditsTouched = true;
    _credits.droveGreen = on;
    // A drive that reached the green is also the approach; turning it off leaves the approach to be picked.
    if (on) {
      _credits.approach = _credits.drive;
    } else {
      _credits.approach = null;
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = _draft ?? widget.savedStrokes ?? widget.par;
    final over = value > widget.max;
    // More shots named than strokes taken cannot be right; the server would drop them all, so stop it here.
    final tooMany = widget.keepsCredits && _credits.shotCount > value;
    final creditsChanged = widget.keepsCredits && !_credits.sameAs(widget.savedCredits);
    final unchanged = widget.savedStrokes != null && !widget.savedPickup && widget.savedStrokes == value && !creditsChanged;
    final slots = creditSlots(widget.par, droveGreen: _credits.droveGreen);
    final short = shortHole(widget.par, widget.yards);
    final canGreen = widget.par != 3;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.title, style: theme.textTheme.titleMedium)),
                Text(
                  widget.savedStrokes == null ? 'No score yet' : (widget.savedPickup ? 'Saved: pickup (${widget.savedStrokes})' : 'Saved: ${widget.savedStrokes}'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            if (widget.handicapNote != null) Text(widget.handicapNote!, style: theme.textTheme.bodySmall),
            for (final line in widget.driveNotes)
              Text(line.text, style: theme.textTheme.bodySmall?.copyWith(color: line.state == 'short' ? theme.colorScheme.error : (line.state == 'tight' ? Colors.orange.shade800 : null))),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(iconSize: 28, onPressed: !widget.locked && value > 1 ? () => setState(() => _draft = value - 1) : null, icon: const Icon(Icons.remove)),
                SizedBox(width: 72, child: Text('$value', textAlign: TextAlign.center, style: theme.textTheme.displaySmall)),
                IconButton.filledTonal(iconSize: 28, onPressed: !widget.locked && value < 30 ? () => setState(() => _draft = value + 1) : null, icon: const Icon(Icons.add)),
              ],
            ),
            if (widget.keepsCredits) ...[
              const SizedBox(height: 8),
              Text('Whose shots were used? (tap a name, tap again to clear, skip any)', style: theme.textTheme.bodySmall),
              if (widget.lastCredits != null && !widget.lastCredits!.isEmpty && _credits.isEmpty && widget.savedCredits.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: widget.locked
                        ? null
                        : () => setState(() {
                            _creditsTouched = true;
                            final last = widget.lastCredits!;
                            _credits = CreditsDraft(
                              drive: widget.par == 3 ? null : last.drive,
                              approach: last.droveGreen && widget.par != 3 ? last.drive : last.approach,
                              putt: last.putt,
                              droveGreen: last.droveGreen && widget.par != 3,
                            );
                          }),
                    child: const Text('Same as the last hole'),
                  ),
                ),
              if (canGreen && short)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    label: Text('Drove the green${widget.yards == null ? '' : ' (${widget.yards} yds)'}'),
                    selected: _credits.droveGreen,
                    onSelected: widget.locked ? null : _toggleGreen,
                  ),
                ),
              for (final slot in slots)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(width: 92, child: Text(creditSlotLabel(slot, droveGreen: _credits.droveGreen), style: theme.textTheme.bodySmall)),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final id in widget.members)
                              ChoiceChip(
                                label: Text(_name(id)),
                                visualDensity: VisualDensity.compact,
                                showCheckmark: false,
                                selected: (slot == 'drive' ? _credits.drive : slot == 'approach' ? _credits.approach : _credits.putt) == id,
                                onSelected: widget.locked ? null : (_) => _pick(slot, id),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (canGreen && !short)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer options' : 'More (drove the green, other shots)')),
                ),
              if (!canGreen || short || _more) ...[
                if (canGreen && !short)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(label: const Text('Drove the green'), selected: _credits.droveGreen, onSelected: widget.locked ? null : _toggleGreen),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      SizedBox(width: 92, child: Text('Other shot', style: theme.textTheme.bodySmall)),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final id in widget.members)
                              ActionChip(
                                label: Text('+ ${_name(id)}${_credits.extras.where((e) => e == id).isEmpty ? '' : ' (${_credits.extras.where((e) => e == id).length})'}'),
                                visualDensity: VisualDensity.compact,
                                onPressed: widget.locked
                                    ? null
                                    : () => setState(() {
                                        _creditsTouched = true;
                                        if (_credits.extras.length < 6) _credits.extras.add(id);
                                      }),
                              ),
                            if (_credits.extras.isNotEmpty)
                              ActionChip(label: const Text('Clear'), visualDensity: VisualDensity.compact, onPressed: () => setState(() => _credits.extras.clear())),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: widget.locked || over || unchanged || tooMany
                        ? null
                        : () {
                            widget.onSave(value, widget.keepsCredits ? _credits.toMap() : null);
                            setState(() {
                              _draft = null;
                              _creditsTouched = false;
                            });
                          },
                    child: Text(widget.savedStrokes == null ? 'Save $value' : (creditsChanged && widget.savedStrokes == value ? 'Save shots' : 'Change to $value')),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: widget.locked || widget.noPickups || widget.savedPickup ? null : () => widget.onPickup(widget.keepsCredits ? _credits.toMap() : null),
                  child: Text(widget.noPickups ? 'No pickups' : (widget.max >= 30 ? 'Pickup' : 'Pickup (${widget.max})')),
                ),
              ],
            ),
            if (tooMany)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('You named ${_credits.shotCount} shots but the score is $value. Clear a shot or raise the score.', style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (over)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Over this round\'s maximum of ${widget.max} on a par ${widget.par}. Use Pickup.', style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (widget.stateText != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(widget.stateText!, style: TextStyle(color: widget.stateBad ? theme.colorScheme.error : Colors.orange.shade800)),
              ),
          ],
        ),
      ),
    );
  }
}
