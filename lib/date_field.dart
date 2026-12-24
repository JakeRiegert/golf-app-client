import 'package:flutter/material.dart';

// A date input that opens a calendar instead of asking people to type. The value stays the plain
// text the API already takes ('YYYY-MM-DD', or empty for "no date") and lives in the controller, so
// callers read `controller.text` exactly as they would from a TextField.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.controller,
    required this.label,
    this.notBefore,
    this.border,
  });

  final TextEditingController controller;
  final String label;

  // Another date field whose value, when set, is the earliest date this one can pick (an end date
  // cannot precede the start date). The backend enforces it too.
  final TextEditingController? notBefore;
  final InputBorder? border;

  static String format(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  // Parses 'YYYY-MM-DD'; anything else (including empty) is "no date".
  static DateTime? parse(String text) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
    if (match == null) return null;
    return DateTime(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final floor = notBefore == null ? null : parse(notBefore!.text);
    final first = floor ?? DateTime(2000);
    var initial = parse(controller.text) ?? floor ?? DateTime.now();
    if (initial.isBefore(first)) initial = first;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime(2100),
    );
    if (picked != null) controller.text = format(picked);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        readOnly: true,
        onTap: () => _pick(context),
        decoration: InputDecoration(
          labelText: label,
          border: border,
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  tooltip: 'Clear $label',
                  onPressed: controller.clear,
                ),
              IconButton(
                icon: const Icon(Icons.calendar_today, size: 18),
                tooltip: 'Pick $label',
                onPressed: () => _pick(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// A start and an end date picked together in one calendar (tap the first day, then the last; the same day twice is a
// one-day event). The two values stay in their own controllers as 'YYYY-MM-DD' (empty for none), so callers read them
// exactly as they would from two DateFields.
class DateRangeField extends StatelessWidget {
  const DateRangeField({super.key, required this.start, required this.end, this.label = 'Dates (optional)', this.border});

  final TextEditingController start;
  final TextEditingController end;
  final String label;
  final InputBorder? border;

  /// "2027-01-01 to 2027-01-05", just the one date when only one is set, or '' for none.
  static String text(String start, String end) {
    final s = start.trim();
    final e = end.trim();
    if (s.isEmpty && e.isEmpty) return '';
    if (s.isEmpty) return 'until $e';
    if (e.isEmpty || e == s) return s;
    return '$s to $e';
  }

  Future<void> _pick(BuildContext context) async {
    final s = DateField.parse(start.text);
    final e = DateField.parse(end.text);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: s == null ? null : DateTimeRange(start: s, end: (e != null && !e.isBefore(s)) ? e : s),
    );
    if (picked == null) return;
    start.text = DateField.format(picked.start);
    end.text = DateField.format(picked.end);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([start, end]),
      builder: (context, _) {
        final shown = text(start.text, end.text);
        return InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            border: border,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (shown.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    tooltip: 'Clear $label',
                    onPressed: () {
                      start.clear();
                      end.clear();
                    },
                  ),
                IconButton(icon: const Icon(Icons.date_range, size: 18), tooltip: 'Pick $label', onPressed: () => _pick(context)),
              ],
            ),
          ),
          child: InkWell(
            onTap: () => _pick(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(shown.isEmpty ? ' ' : shown),
            ),
          ),
        );
      },
    );
  }
}
