import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'dialog_utils.dart';

// Find a course by name (docs/rounds-data-model.md 2.1b). The server asks a free course service, keeps the answer so a
// repeat costs nothing, and returns the course in our shape; picking one returns it to the Course page, which fills the
// table and shows anything the service did not know. Nothing is saved here. Throwaway harness screen.

FirebaseFunctions get _functions => FirebaseFunctions.instanceFor(region: 'us-central1');

/// What the search page hands back: [source] is the reference the round records (sent as courseSourceRef), [course] is
/// the course in our shape with a `gaps` list of plain sentences, [attribution] is the credit to show with the data.
class CourseImport {
  const CourseImport({required this.source, required this.course, required this.attribution});

  final String source;
  final Map<String, dynamic> course;
  final String attribution;

  List<String> get gaps => [for (final g in (course['gaps'] as List?) ?? const []) '$g'];
  bool get importable => course['importable'] == true;
  int get holeCount => ((course['holes'] as List?) ?? const []).length;
}

class CourseSearchPage extends StatefulWidget {
  const CourseSearchPage({super.key});

  @override
  State<CourseSearchPage> createState() => _CourseSearchPageState();
}

class _CourseSearchPageState extends State<CourseSearchPage> {
  final _query = TextEditingController();
  final _state = TextEditingController();
  List<Map<String, dynamic>>? _results;
  String _attribution = '';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _query.dispose();
    _state.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.length < 2) {
      setState(() => _error = 'Type at least two letters of the course name.');
      return;
    }
    final state = _state.text.trim();
    if (state.isNotEmpty && !RegExp(r'^[A-Za-z]{2}$').hasMatch(state)) {
      setState(() => _error = 'State is a two-letter code, like CA, or leave it empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _functions.httpsCallable('searchCourses').call({'query': query, if (state.isNotEmpty) 'state': state});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _results = [for (final c in (data['courses'] as List)) Map<String, dynamic>.from(c as Map)];
        _attribution = '${data['attribution'] ?? ''}';
      });
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick(Map<String, dynamic> candidate) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _functions.httpsCallable('getCourse').call({'courseId': candidate['id']});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      final picked = CourseImport(
        source: '${data['source']}',
        course: Map<String, dynamic>.from(data['course'] as Map),
        attribution: '${data['attribution'] ?? ''}',
      );
      if (!picked.importable) {
        setState(() => _error = picked.gaps.isEmpty ? 'This course cannot be filled in.' : picked.gaps.first);
      } else if (picked.holeCount != 18) {
        setState(() => _error = 'This course has ${picked.holeCount} holes. The test site only fills in 18-hole courses; enter it by hand.');
      } else {
        popDialog(context, picked);
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final results = _results;
    return Scaffold(
      appBar: AppBar(title: const Text('Find a course')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Text(
                'Search by name. Picking a course fills in the scorecard for you to check against the one you pick up at the course; '
                'anything the service does not know is left blank.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _query,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _busy ? null : _search(),
                      decoration: const InputDecoration(labelText: 'Course name', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 88,
                    child: TextField(
                      controller: _state,
                      maxLength: 2,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _busy ? null : _search(),
                      decoration: const InputDecoration(labelText: 'State', counterText: '', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(onPressed: _busy ? null : _search, icon: const Icon(Icons.search), label: const Text('Search')),
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
              if (results != null && results.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 12), child: Text('No courses found. Try a shorter name or leave the state empty.')),
              if (results != null)
                for (final c in results)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${c['name']}'),
                    subtitle: Text([
                      if (c['city'] != null) '${c['city']}${c['state'] != null ? ', ${c['state']}' : ''}' else if (c['state'] != null) '${c['state']}',
                      if (c['holes'] != null) '${c['holes']} holes',
                      if (c['par'] != null) 'par ${c['par']}',
                    ].join(' · ')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : () => _pick(c),
                  ),
              if (_attribution.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_attribution, style: theme.textTheme.bodySmall)),
            ],
          ),
        ),
      ),
    );
  }
}
