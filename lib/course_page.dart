import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'course_model.dart';
import 'course_search_page.dart';
import 'dialog_utils.dart';

// The Course page: a full screen (not a dialog) for entering everything about a course once, at round setup, as ONE
// table like a printed scorecard:
//   Hole | Par | (Par W) | HCP | HCP W | one yardage column per tee (tips to forward, in the order added)
// with Out / In / Total rows, and each tee's men's and women's rating and slope in rows under the table.
// Hole and Par stay put; the rest scrolls sideways when there are many tees.
// Returns the course in the shape createRound / updateRound take (see course_model.dart), or nothing if cancelled.
// Tap a column heading to paste a whole column from a scorecard (18 numbers separated by spaces or commas).

class CoursePage extends StatefulWidget {
  const CoursePage({super.key, this.initial});

  // The round's current course as stored, or null to start empty.
  final Map? initial;

  @override
  State<CoursePage> createState() => _CoursePageState();
}

enum _RowType { hole, subtotal, total, rating }

class _TableRow {
  _TableRow.hole(int number) : type = _RowType.hole, hole = number, label = '', from = 0, to = 0, field = '';
  _TableRow.sum(this.type, this.label, this.from, this.to) : hole = null, field = '';
  _TableRow.rating(this.label, this.field) : type = _RowType.rating, hole = null, from = 0, to = 0;

  final _RowType type;
  final int? hole; // 1-based, for a hole row
  final String label;
  final int from; // 0-based, for Out / In / Total
  final int to;
  final String field; // 'mr', 'ms', 'wr', 'ws' for a rating row
}

class _CoursePageState extends State<CoursePage> {
  late final CourseDraft _draft = CourseDraft.fromStored(widget.initial);
  late final _name = TextEditingController(text: _draft.name);
  // Bumped when a whole column is pasted, so the cells rebuild with the new numbers.
  int _generation = 0;
  List<String> _problems = const [];
  bool _showWomenPar = false;
  // Set when a course was filled in from a lookup: what to tell the server (courseSourceRef), the credit to show, and
  // what the service did not know.
  String? _sourceRef;
  String _attribution = '';
  List<String> _gaps = const [];

  static const double _rowH = 44;
  static const double _holeW = 28;
  static const double _parW = 56;
  static const double _hcpW = 56;
  static const double _teeW = 68;

  static final List<_TableRow> _rows = [
    for (var h = 1; h <= 9; h++) _TableRow.hole(h),
    _TableRow.sum(_RowType.subtotal, 'Out', 0, 9),
    for (var h = 10; h <= 18; h++) _TableRow.hole(h),
    _TableRow.sum(_RowType.subtotal, 'In', 9, 18),
    _TableRow.sum(_RowType.total, 'Total', 0, 18),
    _TableRow.rating('Men rating', 'mr'),
    _TableRow.rating('Men slope', 'ms'),
    _TableRow.rating('Women rating', 'wr'),
    _TableRow.rating('Women slope', 'ws'),
  ];

  @override
  void initState() {
    super.initState();
    _showWomenPar = _draft.womenParDiffers;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    _draft.name = _name.text;
    final problems = _draft.problems();
    if (problems.isNotEmpty) {
      setState(() => _problems = problems);
      return;
    }
    popDialog(context, {
      ..._draft.toPayload(),
      // Not part of the course: the round page sends it next to the course so the server can record where it came from.
      if (_sourceRef != null) 'courseSourceRef': _sourceRef,
    });
  }

  Future<void> _findCourse() async {
    final picked = await Navigator.of(context).push<CourseImport>(MaterialPageRoute(builder: (_) => const CourseSearchPage()));
    if (picked == null || !mounted) return;
    setState(() {
      if (!_draft.applyImported(picked.course)) return;
      _name.text = _draft.name;
      _sourceRef = picked.source;
      _attribution = picked.attribution;
      _gaps = picked.gaps;
      _showWomenPar = false;
      _problems = const [];
      _generation++;
    });
  }

  Future<void> _addTee() async {
    final name = await _askText('Add a tee', 'Tee name', 'Blue, Tips, White, Red...', '', 'Add');
    if (name == null || name.trim().isEmpty) return;
    setState(() => _draft.tees.add(TeeDraft(id: _draft.nextTeeId(), name: name.trim())));
  }

  Future<void> _renameTee(TeeDraft tee) async {
    final name = await _askText('Rename tee', 'Tee name', 'Blue, Tips, White, Red...', tee.name, 'Rename');
    if (name == null || name.trim().isEmpty) return;
    setState(() => tee.name = name.trim());
  }

  void _moveTee(TeeDraft tee, int delta) {
    final i = _draft.tees.indexOf(tee);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= _draft.tees.length) return;
    setState(() {
      _draft.tees.removeAt(i);
      _draft.tees.insert(j, tee);
    });
  }

  Future<void> _removeTee(TeeDraft tee) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${tee.name}?'),
        content: const Text('Its yardage and ratings are removed. Players who picked it will pick again.'),
        actions: [
          TextButton(onPressed: () => popDialog(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => popDialog(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _draft.tees.remove(tee));
  }

  Future<String?> _askText(String title, String label, String hint, String initial, String action) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 50,
          decoration: InputDecoration(labelText: label, hintText: hint),
          onSubmitted: (v) => popDialog(context, v),
        ),
        actions: [
          TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => popDialog(context, controller.text), child: Text(action)),
        ],
      ),
    );
  }

  // Paste a whole column ("4 5 3 4 ...") from a scorecard into [target].
  Future<void> _pasteColumn(String title, List<int?> target, {bool allowEmpty = false}) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Paste $title'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            hintText: '18 numbers, hole 1 first, separated by spaces',
            helperText: 'Copy a row from the scorecard and paste it here.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => popDialog(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => popDialog(context, controller.text), child: const Text('Fill column')),
        ],
      ),
    );
    if (text == null || !mounted) return;
    final parts = text.split(RegExp(r'[\s,]+')).where((p) => p.isNotEmpty).toList();
    final values = [for (final p in parts) int.tryParse(p)];
    if (parts.isEmpty && allowEmpty) return;
    if (parts.length != holeCount || values.any((v) => v == null)) {
      showErrorMessage(context, 'Paste exactly 18 whole numbers (you pasted ${parts.length}).');
      return;
    }
    setState(() {
      for (var i = 0; i < holeCount; i++) {
        target[i] = values[i];
      }
      _generation++;
    });
  }

  // ---- table pieces ----

  InputDecoration _cell() => const InputDecoration(
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
    border: OutlineInputBorder(),
    counterText: '',
  );

  Widget _numberCell(List<int?> column, int hole, String key, {int maxLength = 3, bool marked = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: TextFormField(
        key: ValueKey('$key-$hole-$_generation'),
        initialValue: column[hole - 1]?.toString() ?? '',
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        textAlign: TextAlign.center,
        maxLength: maxLength,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: _cell().copyWith(
          enabledBorder: marked
              ? OutlineInputBorder(borderSide: BorderSide(color: Theme.of(context).colorScheme.error, width: 2))
              : null,
        ),
        onChanged: (v) {
          column[hole - 1] = int.tryParse(v);
          // Marking duplicates and the totals need a redraw, but not a full rebuild of the cell being typed in.
          setState(() {});
        },
      ),
    );
  }

  Widget _ratingCell(TeeDraft tee, String field) {
    final decimal = field == 'mr' || field == 'wr';
    final initial = switch (field) {
      'mr' => tee.menRating?.toString(),
      'ms' => tee.menSlope?.toString(),
      'wr' => tee.womenRating?.toString(),
      _ => tee.womenSlope?.toString(),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: TextFormField(
        key: ValueKey('tee-${tee.id}-$field-$_generation'),
        initialValue: initial ?? '',
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        textInputAction: TextInputAction.next,
        textAlign: TextAlign.center,
        decoration: _cell(),
        onChanged: (v) {
          switch (field) {
            case 'mr':
              tee.menRating = double.tryParse(v);
            case 'ms':
              tee.menSlope = int.tryParse(v);
            case 'wr':
              tee.womenRating = double.tryParse(v);
            default:
              tee.womenSlope = int.tryParse(v);
          }
          setState(() {});
        },
      ),
    );
  }

  Widget _box(double width, Widget child) => SizedBox(width: width, height: _rowH, child: child);

  Widget _label(String text, {bool bold = false, double size = 13}) => Center(
    child: Text(text, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.bold : null)),
  );

  // A tappable column heading that pastes a whole column.
  Widget _heading(String text, double width, VoidCallback onTap) => _box(
    width,
    InkWell(
      onTap: onTap,
      child: Center(
        child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(decoration: TextDecoration.underline)),
      ),
    ),
  );

  Widget _teeHeading(TeeDraft tee) {
    final first = _draft.tees.first == tee;
    final last = _draft.tees.last == tee;
    return _box(
      _teeW,
      PopupMenuButton<String>(
        tooltip: '${tee.name}: paste yards, rename, move or remove',
        padding: EdgeInsets.zero,
        onSelected: (choice) {
          switch (choice) {
            case 'paste':
              _pasteColumn('${tee.name} yards', tee.yards);
            case 'rename':
              _renameTee(tee);
            case 'left':
              _moveTee(tee, -1);
            case 'right':
              _moveTee(tee, 1);
            case 'remove':
              _removeTee(tee);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(value: 'paste', child: Text('Paste yardages')),
          const PopupMenuItem(value: 'rename', child: Text('Rename')),
          if (!first) const PopupMenuItem(value: 'left', child: Text('Move left')),
          if (!last) const PopupMenuItem(value: 'right', child: Text('Move right')),
          const PopupMenuItem(value: 'remove', child: Text('Remove this tee')),
        ],
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                tee.name.isEmpty ? 'Tee' : tee.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  Color? _band(_RowType type) {
    final scheme = Theme.of(context).colorScheme;
    return switch (type) {
      _RowType.subtotal => scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      _RowType.total => scheme.surfaceContainerHighest,
      _ => null,
    };
  }

  // The left, fixed part of a row: hole number and par.
  Widget _leftCell(_TableRow row) {
    final Widget content;
    switch (row.type) {
      case _RowType.hole:
        content = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _box(_holeW, _label('${row.hole}')),
            _box(_parW, _numberCell(_draft.par, row.hole!, 'par', maxLength: 1)),
          ],
        );
      case _RowType.subtotal:
      case _RowType.total:
        content = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _box(_holeW, _label(row.label, bold: true, size: 11)),
            _box(_parW, _label('${_draft.parSum(row.from, row.to)}', bold: true)),
          ],
        );
      case _RowType.rating:
        content = _box(_holeW + _parW, Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 4), child: Text(row.label, style: const TextStyle(fontSize: 11)))));
    }
    return Container(color: _band(row.type), child: content);
  }

  // The scrolling part of a row: women's par (if shown), the two HCP rows, then one cell per tee.
  Widget _rightRow(_TableRow row) {
    final cells = <Widget>[];
    switch (row.type) {
      case _RowType.hole:
        final dupMen = CourseDraft.duplicateRankingHoles(_draft.strokeIndex);
        final dupWomen = CourseDraft.duplicateRankingHoles(_draft.strokeIndexWomen);
        final h = row.hole!;
        if (_showWomenPar) cells.add(_box(_parW, _numberCell(_draft.parWomen, h, 'parw', maxLength: 1)));
        cells.add(_box(_hcpW, _numberCell(_draft.strokeIndex, h, 'si', maxLength: 2, marked: dupMen.contains(h))));
        cells.add(_box(_hcpW, _numberCell(_draft.strokeIndexWomen, h, 'siw', maxLength: 2, marked: dupWomen.contains(h))));
        for (final tee in _draft.tees) {
          cells.add(_box(_teeW, _numberCell(tee.yards, h, 'yd-${tee.id}', maxLength: 3)));
        }
      case _RowType.subtotal:
      case _RowType.total:
        if (_showWomenPar) cells.add(_box(_parW, _label('${_draft.parWomenSum(row.from, row.to)}', bold: true)));
        cells.add(_box(_hcpW, const SizedBox()));
        cells.add(_box(_hcpW, const SizedBox()));
        for (final tee in _draft.tees) {
          final sum = tee.yardsSum(row.from, row.to);
          cells.add(_box(_teeW, _label(sum == 0 ? '' : '$sum', bold: true)));
        }
      case _RowType.rating:
        if (_showWomenPar) cells.add(_box(_parW, const SizedBox()));
        cells.add(_box(_hcpW, const SizedBox()));
        cells.add(_box(_hcpW, const SizedBox()));
        for (final tee in _draft.tees) {
          cells.add(_box(_teeW, _ratingCell(tee, row.field)));
        }
    }
    return Container(color: _band(row.type), child: Row(mainAxisSize: MainAxisSize.min, children: cells));
  }

  Widget _table() {
    // The fixed left part is the Hole and Par columns; everything else scrolls. Both are built from the same row list
    // and every row is _rowH high, so the two halves line up.
    final fixedHead = Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _box(_holeW, _label('Hole', size: 10)),
          _heading('Par', _parW, () => _pasteColumn('pars', _draft.par)),
        ],
      ),
    );
    final scrollHead = Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_showWomenPar) _heading('Par W', _parW, () => _pasteColumn("women's pars", _draft.parWomen)),
          _heading('HCP', _hcpW, () => _pasteColumn("men's HCP", _draft.strokeIndex)),
          _heading('HCP W', _hcpW, () => _pasteColumn("women's HCP", _draft.strokeIndexWomen, allowEmpty: true)),
          for (final tee in _draft.tees) _teeHeading(tee),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(children: [fixedHead, for (final r in _rows) _leftCell(r)]),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [scrollHead, for (final r in _rows) _rightRow(r)]),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dupMen = CourseDraft.duplicateRankingHoles(_draft.strokeIndex);
    final dupWomen = CourseDraft.duplicateRankingHoles(_draft.strokeIndexWomen);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: 'Cancel', icon: const Icon(Icons.close), onPressed: () => popDialog(context)),
        title: const Text('Course'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              if (_problems.isNotEmpty)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final p in _problems) Text(p, style: TextStyle(color: theme.colorScheme.onErrorContainer))],
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(onPressed: _findCourse, icon: const Icon(Icons.search), label: const Text('Find a course')),
              ),
              if (_gaps.isNotEmpty)
                Card(
                  color: theme.colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Check this against the scorecard', style: theme.textTheme.titleSmall),
                        for (final g in _gaps) Text('• $g'),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                maxLength: 100,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Course name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              Text(
                "One scorecard. Par and HCP (the hole's difficulty rank, 1 to 18) are the same for every tee; add a column for each set of "
                'markers players might use, with its yardage and ratings. Players pick theirs when they check in. '
                'Leave the women\'s HCP empty if it is the same as the men\'s. Tap a heading to paste a whole column from the scorecard.',
                style: theme.textTheme.bodySmall,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text("Women's par differs on some holes"),
                value: _showWomenPar,
                onChanged: (v) => setState(() {
                  _showWomenPar = v;
                  if (!v) {
                    for (var i = 0; i < holeCount; i++) {
                      _draft.parWomen[i] = null;
                    }
                    _generation++;
                  }
                }),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(onPressed: _addTee, icon: const Icon(Icons.add), label: const Text('Add a tee')),
              ),
              const SizedBox(height: 8),
              if (_draft.tees.isEmpty)
                Text('No tees yet. Add one to enter yardage and ratings.', style: theme.textTheme.bodySmall),
              _table(),
              const SizedBox(height: 8),
              Text(
                'Ratings and slope are optional. Give both the rating and the slope for a table, or neither.',
                style: theme.textTheme.bodySmall,
              ),
              if (dupMen.isNotEmpty || dupWomen.isNotEmpty)
                Text('Highlighted HCP numbers are used more than once.', style: TextStyle(color: theme.colorScheme.error)),
              const SizedBox(height: 16),
              if (_attribution.isNotEmpty) Text('Course data: $_attribution', style: theme.textTheme.bodySmall),
              FilledButton(onPressed: _save, child: const Text('Save course')),
              SizedBox(height: MediaQuery.of(context).viewInsets.bottom > 0 ? 24 : 0),
            ],
          ),
        ),
      ),
    );
  }
}
