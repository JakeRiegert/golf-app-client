import 'dart:async';

import 'package:flutter/material.dart';

// A spinner that does not spin forever. If what it waits for has not arrived after [after], it calls [onRetry] on its own
// (the page starts its stream again), up to [autoTries] times, saying so. After that it stops and shows a Try again
// button instead of a spinner that never ends. The state survives the page rebuilding for a retry, because the widget stays
// in the same place in the tree; it is gone as soon as the data arrives.
class SlowLoad extends StatefulWidget {
  const SlowLoad({super.key, required this.onRetry, this.after = const Duration(seconds: 8), this.autoTries = 2});

  final VoidCallback onRetry;
  final Duration after;
  final int autoTries;

  @override
  State<SlowLoad> createState() => _SlowLoadState();
}

class _SlowLoadState extends State<SlowLoad> {
  Timer? _timer;
  int _tries = 0;
  bool _gaveUp = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(widget.after, () {
      if (!mounted) return;
      if (_tries < widget.autoTries) {
        setState(() => _tries++);
        widget.onRetry();
        _arm();
      } else {
        setState(() => _gaveUp = true);
      }
    });
  }

  void _manual() {
    setState(() {
      _tries = 0;
      _gaveUp = false;
    });
    widget.onRetry();
    _arm();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_gaveUp) ...[
              Icon(Icons.cloud_off, size: 32, color: style?.color),
              const SizedBox(height: 12),
              Text("Can't reach the server. Check your connection.", textAlign: TextAlign.center, style: style),
              const SizedBox(height: 12),
              FilledButton(onPressed: _manual, child: const Text('Try again')),
            ] else ...[
              const CircularProgressIndicator(),
              if (_tries > 0) ...[
                const SizedBox(height: 12),
                Text('Still loading, trying again…', textAlign: TextAlign.center, style: style),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
