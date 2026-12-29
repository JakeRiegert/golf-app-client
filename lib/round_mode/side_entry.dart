import 'package:flutter/material.dart';

import '../side_score_model.dart' show CreditsDraft, DriveLine, creditSlotLabel, creditSlots, shortHole;
import 'rm_theme.dart';
import 'scorecard_tab.dart' show RoundButton, ScoreMark;

// One side's card on the Scorecard tab of a scramble or alternate shot round: the strokes with the big minus and plus, and
// (for a scramble that tracks them) whose shots were used. Save is one write that carries both. The server checks the
// score and works out every handicap and place; nothing here decides a score.

class SideEntryCard extends StatefulWidget {
  const SideEntryCard({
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

  /// The credits picked on the hole before, so the same people are one tap away.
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
  State<SideEntryCard> createState() => _SideEntryCardState();
}

class _SideEntryCardState extends State<SideEntryCard> {
  int? _draft;
  late CreditsDraft _credits = widget.savedCredits.copy();
  bool _creditsTouched = false;
  bool _more = false;

  @override
  void didUpdateWidget(covariant SideEntryCard old) {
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

  // A drive that reached the green is also the approach; turning it off leaves the approach to be picked.
  void _toggleGreen() => setState(() {
    _creditsTouched = true;
    _credits.droveGreen = !_credits.droveGreen;
    _credits.approach = _credits.droveGreen ? _credits.drive : null;
  });

  void _sameAsLast() => setState(() {
    _creditsTouched = true;
    final last = widget.lastCredits!;
    final green = last.droveGreen && widget.par != 3;
    _credits = CreditsDraft(drive: widget.par == 3 ? null : last.drive, approach: green ? last.drive : last.approach, putt: last.putt, droveGreen: green);
  });

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final value = _draft ?? widget.savedStrokes ?? widget.par;
    final over = value > widget.max;
    // More shots named than strokes taken cannot be right; the server would drop them all, so stop it here.
    final tooMany = widget.keepsCredits && _credits.shotCount > value;
    final creditsChanged = widget.keepsCredits && !_credits.sameAs(widget.savedCredits);
    final unchanged = widget.savedStrokes != null && !widget.savedPickup && widget.savedStrokes == value && !creditsChanged;
    final saved = widget.savedStrokes != null && _draft == null && !creditsChanged;
    final locked = widget.locked;
    final slots = creditSlots(widget.par, droveGreen: _credits.droveGreen);
    final canGreen = widget.par != 3;
    final short = shortHole(widget.par, widget.yards);
    final last = widget.lastCredits;

    Widget slotRow(String slot) {
      final picked = slot == 'drive' ? _credits.drive : (slot == 'approach' ? _credits.approach : _credits.putt);
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: 92, child: Text(creditSlotLabel(slot, droveGreen: _credits.droveGreen), style: TextStyle(color: rm.muted, fontSize: 12, fontWeight: FontWeight.w700))),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final id in widget.members) _Pick(label: _name(id), selected: picked == id, onTap: locked ? null : () => _pick(slot, id))],
              ),
            ),
          ],
        ),
      );
    }

    final greenChip = _Pick(label: widget.yards == null ? 'Drove the green' : 'Drove the green (${widget.yards} yds)', selected: _credits.droveGreen, onTap: locked ? null : _toggleGreen);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: rm.text, fontSize: 18, fontWeight: FontWeight.w800)),
                    if (widget.handicapNote != null) Text(widget.handicapNote!, style: TextStyle(color: rm.muted, fontSize: 12)),
                  ],
                ),
              ),
              if (widget.savedPickup && _draft == null)
                Container(
                  key: const ValueKey('pickup-tag'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: rm.raised, borderRadius: BorderRadius.circular(20)),
                  child: Text('Picked up', style: TextStyle(color: rm.muted, fontSize: 12, fontWeight: FontWeight.w700)),
                )
              else if (saved)
                Icon(Icons.check_circle, key: const ValueKey('confirmed'), color: rm.score, size: 22),
            ],
          ),
          for (final line in widget.driveNotes)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(line.text, style: TextStyle(color: line.state == 'short' ? rm.bogey : (line.state == 'tight' ? rm.skins : rm.muted), fontSize: 12)),
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!locked) RoundButton(key: const ValueKey('minus'), icon: Icons.remove, fill: rm.raised, color: rm.text, size: 48, onTap: value > 1 ? () => setState(() => _draft = value - 1) : null),
              SizedBox(
                width: 84,
                child: Center(child: ScoreMark(strokes: value, par: widget.par, size: 52, color: _draft == null && widget.savedStrokes == null ? rm.muted : rm.text)),
              ),
              if (!locked) RoundButton(key: const ValueKey('plus'), icon: Icons.add, fill: rm.sides, color: rm.onAccent, size: 48, onTap: value < widget.max ? () => setState(() => _draft = value + 1) : null),
            ],
          ),
          if (widget.keepsCredits) ...[
            const SizedBox(height: 6),
            if (last != null && !last.isEmpty && _credits.isEmpty && widget.savedCredits.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(alignment: Alignment.centerLeft, child: _Pick(label: 'Same as last hole', selected: false, onTap: locked ? null : _sameAsLast)),
              ),
            if (canGreen && short) Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: greenChip)),
            for (final slot in slots) slotRow(slot),
            if (canGreen && !short)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer options' : 'More', style: TextStyle(color: rm.muted, fontWeight: FontWeight.w700))),
              ),
            if (!canGreen || short || _more) ...[
              if (canGreen && !short) Padding(padding: const EdgeInsets.only(top: 4), child: Align(alignment: Alignment.centerLeft, child: greenChip)),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    SizedBox(width: 92, child: Text('Other shot', style: TextStyle(color: rm.muted, fontSize: 12, fontWeight: FontWeight.w700))),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final id in widget.members)
                            _Pick(
                              label: '+ ${_name(id)}${_credits.extras.where((e) => e == id).isEmpty ? '' : ' (${_credits.extras.where((e) => e == id).length})'}',
                              selected: false,
                              onTap: locked
                                  ? null
                                  : () => setState(() {
                                      _creditsTouched = true;
                                      if (_credits.extras.length < 6) _credits.extras.add(id);
                                    }),
                            ),
                          if (_credits.extras.isNotEmpty) _Pick(label: 'Clear', selected: false, onTap: () => setState(() => _credits.extras.clear())),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
          if (!locked) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: const ValueKey('save-side'),
                      onPressed: over || unchanged || tooMany
                          ? null
                          : () {
                              widget.onSave(value, widget.keepsCredits ? _credits.toMap() : null);
                              setState(() {
                                _draft = null;
                                _creditsTouched = false;
                              });
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: rm.score,
                        foregroundColor: rm.onAccent,
                        disabledBackgroundColor: rm.raised,
                        disabledForegroundColor: rm.muted,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(
                        unchanged ? 'Saved' : (widget.savedStrokes == null ? 'Save $value' : (creditsChanged && widget.savedStrokes == value ? 'Save shots' : 'Change to $value')),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                if (!widget.noPickups && !widget.savedPickup) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      key: const ValueKey('pickup'),
                      onPressed: () => widget.onPickup(widget.keepsCredits ? _credits.toMap() : null),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: rm.text,
                        side: BorderSide(color: rm.muted.withValues(alpha: 0.7), width: 1.2),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text('Pickup', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (tooMany)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('${_credits.shotCount} shots named, score is $value.', style: TextStyle(color: rm.bogey, fontSize: 12))),
          if (over) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Over the maximum of ${widget.max}. Use Pickup.', style: TextStyle(color: rm.bogey, fontSize: 12))),
          if (widget.stateText != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(widget.stateText!, style: TextStyle(color: widget.stateBad ? rm.bogey : rm.skins, fontSize: 12))),
        ],
      ),
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: selected ? rm.sides : rm.raised,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(label, style: TextStyle(color: selected ? rm.onAccent : rm.text, fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}
