import 'package:flutter/material.dart';

import '../dialog_utils.dart';
import '../round_mode/blocks.dart';
import '../round_mode/rm_theme.dart';
import '../skins_model.dart';
import 'setup_blocks.dart';

// Skins setup as a short walk-through, full screen: who is in, entry and Net/Gross, ties, Save. Closing it at any point
// throws the draft away (the next open starts again from what is saved). For the whole event a first step asks whether to
// use one setup for every round, set each round yourself, or have no skins. Answers the same map the old dialog did.
class SkinsSetupDialog extends StatefulWidget {
  const SkinsSetupDialog({super.key, required this.current, required this.entryCents, required this.roundNet, this.forEvent = false, this.eventMode = 'same'});

  final Map<String, dynamic> current;
  final int? entryCents;
  final bool roundNet;
  // True when this sets skins for the whole event instead of one round.
  final bool forEvent;
  final String eventMode;

  @override
  State<SkinsSetupDialog> createState() => SkinsSetupDialogState();
}

class SkinsSetupDialogState extends State<SkinsSetupDialog> {
  late final bool _wasOn = widget.current['enabled'] == true;
  late String _mode = widget.eventMode;
  // 0 = scope (event only), then who is in, entry and scoring, ties.
  late int _step = widget.forEvent ? 0 : 1;
  late bool _everyone = _wasOn ? widget.current['participation'] == 'everyone' : true;
  late bool _unansweredIn = _wasOn && widget.current['unanswered'] == 'in';
  late bool _net = _wasOn ? widget.current['scoring'] == 'net' : widget.roundNet;
  late bool _grossBreaks = _wasOn && widget.current['grossBreaksTie'] == true;
  late bool _carry = _wasOn && widget.current['carryOver'] == true;
  late final _entry = TextEditingController(text: widget.entryCents == null ? '' : money(widget.entryCents).substring(1));

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  bool get _scopeOnly => widget.forEvent && _mode != 'same';
  int get _steps => _scopeOnly ? 1 : (widget.forEvent ? 4 : 3);
  int get _position => widget.forEvent ? _step : _step - 1;
  bool get _last => _scopeOnly ? _step == 0 : _step == 3;
  double? get _entryValue => parseEntry(_entry.text);

  bool get _canContinue => _step != 2 || _entryValue != null;

  void _back() {
    final first = widget.forEvent ? 0 : 1;
    if (_step <= first) {
      popDialog(context);
    } else {
      setState(() => _step--);
    }
  }

  void _save() {
    final on = widget.forEvent ? _mode == 'same' : true;
    final entry = _entryValue;
    popDialog(context, <String, Object?>{
      if (widget.forEvent) 'mode': _mode else 'enabled': true,
      if (on) ...{
        'participation': _everyone ? 'everyone' : 'choose',
        'unanswered': _unansweredIn ? 'in' : 'out',
        'scoring': _net ? 'net' : 'gross',
        'grossBreaksTie': _net && _grossBreaks,
        'carryOver': _carry,
        'entry': entry,
        // Picking Players choose is the acknowledgement the server asks for.
        'acknowledged': !_everyone,
      },
    });
  }

  // Turning skins off for one round.
  void _turnOff() => popDialog(context, <String, Object?>{'enabled': false});

  Widget _title(String text) => Padding(padding: const EdgeInsets.only(bottom: 20), child: Text(text, style: TextStyle(color: context.rm.text, fontSize: 26, fontWeight: FontWeight.w800)));

  Widget _scope() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('Skins'),
          ChoiceCard(icon: Icons.repeat, title: 'Same every round', text: 'One setup for all rounds', selected: _mode == 'same', onTap: () => setState(() => _mode = 'same')),
          ChoiceCard(icon: Icons.tune, title: 'Set each round', text: 'You set them round by round', selected: _mode == 'each', onTap: () => setState(() => _mode = 'each')),
          ChoiceCard(icon: Icons.block, title: 'No skins', text: '', selected: _mode == 'none', onTap: () => setState(() => _mode = 'none')),
        ],
      );

  Widget _who() {
    final rm = context.rm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Who plays skins?'),
        ChoiceCard(icon: Icons.groups_2_outlined, title: 'Everyone', text: 'All players are in', selected: _everyone, onTap: () => setState(() => _everyone = true)),
        ChoiceCard(icon: Icons.how_to_reg_outlined, title: 'Players choose', text: 'In or out before tee-off. Locked at the start.', selected: !_everyone, onTap: () => setState(() => _everyone = false)),
        if (!_everyone) ...[
          const SizedBox(height: 6),
          Text('No answer by tee-off', style: TextStyle(color: rm.muted, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          RmSegments(labels: const ['Out', 'In'], selected: _unansweredIn ? 1 : 0, accent: rm.skins, onSelect: (i) => setState(() => _unansweredIn = i == 1)),
        ],
      ],
    );
  }

  Widget _entryStep() {
    final rm = context.rm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Entry'),
        TextField(
          controller: _entry,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(color: rm.text, fontSize: 28, fontWeight: FontWeight.w800),
          decoration: const InputDecoration(labelText: 'Per player', prefixText: '\$'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final v in const [5, 10, 20, 50])
              GestureDetector(
                onTap: () => setState(() => _entry.text = '$v'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(color: rm.surface, borderRadius: BorderRadius.circular(999), border: Border.all(color: rm.line)),
                  child: Text('\$$v', style: TextStyle(color: rm.text, fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),
        RmSegments(labels: const ['Gross', 'Net'], selected: _net ? 1 : 0, accent: rm.skins, onSelect: (i) => setState(() => _net = i == 1)),
      ],
    );
  }

  Widget _toggle(String title, String text, bool value, ValueChanged<bool> onChanged) {
    final rm = context.rm;
    return SetupCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: rm.text, fontSize: 16, fontWeight: FontWeight.w700)),
                Text(text, style: TextStyle(color: rm.muted, fontSize: 13)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _ties() {
    final rm = context.rm;
    final entry = _entryValue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Ties'),
        if (_net) _toggle('Low gross breaks net ties', 'Lowest gross takes the hole', _grossBreaks, (v) => setState(() => _grossBreaks = v)),
        _toggle('Carry over', 'A tied hole\'s skin moves to the next', _carry, (v) => setState(() => _carry = v)),
        const SizedBox(height: 8),
        Text(
          termsLine(everyone: _everyone, unansweredIn: _unansweredIn, net: _net, grossBreaksTie: _grossBreaks, carryOver: _carry, entryCents: entry == null ? null : (entry * 100).round()),
          style: TextStyle(color: rm.muted, fontSize: 13),
        ),
        if (_wasOn) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Changing these clears players\' answers.', style: TextStyle(color: rm.muted, fontSize: 13))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final body = switch (_step) {
      0 => _scope(),
      1 => _who(),
      2 => _entryStep(),
      _ => _ties(),
    };
    return Dialog.fullscreen(
      backgroundColor: rm.bg,
      child: Scaffold(
        backgroundColor: rm.bg,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(_step == (widget.forEvent ? 0 : 1) ? Icons.close : Icons.arrow_back_ios_new, size: _step == (widget.forEvent ? 0 : 1) ? 24 : 20),
            onPressed: _back,
          ),
          title: Text(widget.forEvent ? 'Skins, whole event' : 'Skins'),
          actions: [
            if (!widget.forEvent && _wasOn && _step == 1) TextButton(onPressed: _turnOff, child: Text('Turn off', style: TextStyle(color: rm.bogey))),
            if (_steps > 1) Padding(padding: const EdgeInsets.only(right: 20), child: Center(child: Text('${_position + 1} / $_steps', style: TextStyle(color: rm.muted, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1)))),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_steps > 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: Row(
                        children: [
                          for (var i = 0; i < _steps; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(child: Container(height: 4, decoration: BoxDecoration(color: i <= _position ? rm.skins : rm.line, borderRadius: BorderRadius.circular(2)))),
                          ],
                        ],
                      ),
                    ),
                  Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 28, 20, 16), child: body)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: rm.skins),
                      onPressed: !_canContinue ? null : (_last ? _save : () => setState(() => _step++)),
                      child: Text(_last ? 'Save' : 'Next'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
