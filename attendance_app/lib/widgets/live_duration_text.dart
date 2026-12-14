import 'dart:async';

import 'package:flutter/material.dart';

import '../core/formatters.dart';

/// Ticks every second showing the time elapsed since [since].
class LiveDurationText extends StatefulWidget {
  const LiveDurationText({super.key, required this.since, this.style});
  final DateTime since;
  final TextStyle? style;

  @override
  State<LiveDurationText> createState() => _LiveDurationTextState();
}

class _LiveDurationTextState extends State<LiveDurationText> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var d = DateTime.now().difference(widget.since);
    if (d.isNegative) d = Duration.zero;
    return Text(
      Fmt.duration(d),
      style: widget.style,
      textAlign: TextAlign.center,
    );
  }
}
