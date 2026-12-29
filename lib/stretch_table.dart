import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// A DataTable that fills the width it is given. A DataTable is only as wide as its content, so on a phone it can stop at
/// three quarters of the screen. This measures the table once laid out and spreads the leftover width over the gaps between
/// columns (never closer than [minSpacing]); if the table is wider than the screen it scrolls sideways as before.
/// Wrap a DataTable that does not set its own columnSpacing.
class StretchTable extends StatefulWidget {
  const StretchTable({super.key, required this.child, this.minSpacing = 14});
  final DataTable child;
  final double minSpacing;

  @override
  State<StretchTable> createState() => _StretchTableState();
}

class _StretchTableState extends State<StretchTable> {
  final _key = GlobalKey();
  double? _spacing;
  double _avail = 0;

  void _measure() {
    if (!mounted) return;
    final box = _key.currentContext?.findRenderObject();
    final cols = widget.child.columns.length;
    if (box is! RenderBox || !box.hasSize || cols < 2 || _avail <= 0) return;
    final current = _spacing ?? widget.minSpacing;
    final next = (current + (_avail - box.size.width) / (cols - 1)).clamp(widget.minSpacing, 400.0);
    if ((next - current).abs() > 0.5) setState(() => _spacing = next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.hasBoundedWidth) _avail = constraints.maxWidth;
        SchedulerBinding.instance.addPostFrameCallback((_) => _measure());
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTableTheme(
            data: DataTableThemeData(columnSpacing: _spacing ?? widget.minSpacing),
            child: KeyedSubtree(key: _key, child: widget.child),
          ),
        );
      },
    );
  }
}
