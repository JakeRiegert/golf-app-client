import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../date_field.dart';
import '../dialog_utils.dart';
import '../round_mode/rm_theme.dart';
import 'setup_blocks.dart';
import 'tournament_groups.dart';

// Making a tournament, in two short steps: Name it (name and dates), then Who can watch. When it succeeds the page closes
// and hands back the new tournament's details (id, name, inviteCode) so the caller can open it and show the invite sheet.
// Private is the default; making it public is one tap here and one switch later on the invite sheet.
class CreateFlowPage extends StatefulWidget {
  const CreateFlowPage({super.key});

  @override
  State<CreateFlowPage> createState() => _CreateFlowPageState();
}

class _CreateFlowPageState extends State<CreateFlowPage> {
  final _name = TextEditingController();
  String? _start;
  String? _end;
  bool _public = false;
  bool _creating = false;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDates() async {
    final s = DateField.parse(_start ?? '');
    final e = DateField.parse(_end ?? '');
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: s == null ? null : DateTimeRange(start: s, end: (e != null && !e.isBefore(s)) ? e : s),
    );
    if (picked == null) return;
    setState(() {
      _start = DateField.format(picked.start);
      _end = DateField.format(picked.end);
    });
  }

  Future<void> _create() async {
    setState(() => _creating = true);
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('createTournament').call({
        'name': _name.text,
        if (_start != null) 'startDate': _start,
        if (_end != null) 'endDate': _end,
        'visibility': _public ? 'public' : 'private',
      });
      if (mounted) Navigator.of(context).pop(Map<String, dynamic>.from(result.data as Map));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) showErrorMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rm = context.rm;
    final canNext = _name.text.trim().isNotEmpty;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step = 0);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: _step == 0 ? 'Close' : 'Back',
            icon: Icon(_step == 0 ? Icons.close : Icons.arrow_back_ios_new, size: _step == 0 ? 24 : 20),
            onPressed: () => _step == 0 ? Navigator.of(context).pop() : setState(() => _step = 0),
          ),
          title: const Text('New tournament'),
          actions: [Padding(padding: const EdgeInsets.only(right: 20), child: Center(child: Text('${_step + 1} / 2', style: TextStyle(color: rm.muted, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1))))],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    child: Row(
                      children: [
                        for (var i = 0; i < 2; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(child: Container(height: 4, decoration: BoxDecoration(color: i <= _step ? rm.score : rm.line, borderRadius: BorderRadius.circular(2)))),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 28, 20, 16),
                      child: _step == 0 ? _basics(rm) : _privacy(rm),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: FilledButton(
                      onPressed: _step == 0 ? (canNext ? () => setState(() => _step = 1) : null) : (_creating ? null : _create),
                      child: Text(_step == 0 ? 'Next' : (_creating ? 'Creating...' : 'Create')),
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

  Widget _basics(RmColors rm) {
    final days = daysLine(_start, _end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Name it', style: TextStyle(color: rm.text, fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 22),
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Tournament name'),
          onSubmitted: (_) {
            if (_name.text.trim().isNotEmpty) setState(() => _step = 1);
          },
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: PickBox(label: 'Starts', value: _start == null ? null : pickedDay(_start), onTap: _pickDates)),
            const SizedBox(width: 10),
            Expanded(child: PickBox(label: 'Ends', value: _end == null ? null : pickedDay(_end), onTap: _pickDates)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Row(
            children: [
              Expanded(child: Text(days ?? 'Dates are optional', style: TextStyle(color: rm.muted, fontSize: 13))),
              if (_start != null) TextButton(onPressed: () => setState(() => _start = _end = null), child: const Text('Clear')),
            ],
          ),
        ),
      ],
    );
  }

  Widget _privacy(RmColors rm) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Who can watch?', style: TextStyle(color: rm.text, fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 22),
        ChoiceCard(icon: Icons.lock_outline, title: 'Private', text: 'Only people you invite', selected: !_public, onTap: () => setState(() => _public = false)),
        ChoiceCard(icon: Icons.public, title: 'Public', text: 'Anyone with the link can follow along. No money shown.', selected: _public, onTap: () => setState(() => _public = true)),
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 0), child: Text('You can change this any time.', style: TextStyle(color: rm.muted, fontSize: 13))),
      ],
    );
  }
}
