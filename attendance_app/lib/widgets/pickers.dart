import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// App-wide custom date / range / time pickers (no system pickers).
/// Use via the [PickerContext] extension: `context.pickDate(...)`,
/// `context.pickDateRange(...)`, `context.pickTime(...)`.
extension PickerContext on BuildContext {
  Future<DateTime?> pickDate({
    required String title,
    DateTime? initial,
    DateTime? first,
    DateTime? last,
    String? subtitle,
    String confirmLabel = 'Select date',
  }) {
    return _sheet<DateTime>(
      this,
      _CalendarSheet(
        title: title,
        subtitle: subtitle,
        range: false,
        initialStart: initial,
        first: first ?? DateTime(2020),
        last: last ?? DateTime(DateTime.now().year + 2, 12, 31),
        confirmLabel: confirmLabel,
      ),
    );
  }

  Future<DateTimeRange?> pickDateRange({
    required String title,
    DateTimeRange? initial,
    DateTime? first,
    DateTime? last,
    String confirmLabel = 'Apply',
  }) {
    return _sheet<DateTimeRange>(
      this,
      _CalendarSheet(
        title: title,
        range: true,
        initialStart: initial?.start,
        initialEnd: initial?.end,
        first: first ?? DateTime(2020),
        last: last ?? DateTime(DateTime.now().year + 2, 12, 31),
        confirmLabel: confirmLabel,
      ),
    );
  }

  /// Returns the chosen time. With [allowNow] the sheet shows a "Use current
  /// time" action that returns `TimeOfDay(hour: -1, minute: -1)`.
  Future<TimeOfDay?> pickTime({
    required String title,
    TimeOfDay? initial,
    String? subtitle,
    bool allowNow = false,
    String confirmLabel = 'Set time',
    List<TimeOfDay> presets = const [
      TimeOfDay(hour: 9, minute: 0),
      TimeOfDay(hour: 9, minute: 15),
      TimeOfDay(hour: 9, minute: 30),
      TimeOfDay(hour: 13, minute: 30),
      TimeOfDay(hour: 18, minute: 0),
      TimeOfDay(hour: 19, minute: 0),
    ],
  }) {
    return _sheet<TimeOfDay>(
      this,
      _TimeSheet(
        title: title,
        subtitle: subtitle,
        initial: initial ?? TimeOfDay.now(),
        allowNow: allowNow,
        confirmLabel: confirmLabel,
        presets: presets,
      ),
    );
  }
}

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  backgroundColor: AppColors.surface,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
  builder: (_) => child,
);

class _Grabber extends StatelessWidget {
  const _Grabber();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 38,
      height: 5,
      decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(3)),
    ),
  );
}

// ═════════════════════════════════════════════════════════════ CALENDAR

class _CalendarSheet extends StatefulWidget {
  const _CalendarSheet({
    required this.title,
    required this.range,
    required this.first,
    required this.last,
    required this.confirmLabel,
    this.subtitle,
    this.initialStart,
    this.initialEnd,
  });

  final String title;
  final String? subtitle;
  final bool range;
  final DateTime first;
  final DateTime last;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final String confirmLabel;

  @override
  State<_CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends State<_CalendarSheet> {
  late DateTime? _start = _clean(widget.initialStart);
  late DateTime? _end = widget.range ? _clean(widget.initialEnd) : null;
  late DateTime _month = DateTime((_start ?? _today).year, (_start ?? _today).month);
  bool _monthGrid = false; // month / year jump view
  int _slide = 0; // -1 back, 1 forward (for the switch animation)

  static DateTime get _today => DateUtils.dateOnly(DateTime.now());
  DateTime get _first => DateUtils.dateOnly(widget.first);
  DateTime get _last => DateUtils.dateOnly(widget.last);

  DateTime? _clean(DateTime? d) => d == null ? null : DateUtils.dateOnly(d);

  bool _enabled(DateTime d) => !d.isBefore(_first) && !d.isAfter(_last);

  bool get _canBack => DateTime(_month.year, _month.month).isAfter(DateTime(_first.year, _first.month));
  bool get _canForward => DateTime(_month.year, _month.month).isBefore(DateTime(_last.year, _last.month));

  void _shift(int months) {
    if ((months < 0 && !_canBack) || (months > 0 && !_canForward)) return;
    AppHaptics.selection();
    setState(() {
      _slide = months;
      _month = DateTime(_month.year, _month.month + months);
    });
  }

  void _tap(DateTime d) {
    if (!_enabled(d)) return;
    AppHaptics.selection();
    setState(() {
      if (!widget.range) {
        _start = d;
        return;
      }
      if (_start == null || _end != null) {
        _start = d;
        _end = null;
      } else if (d.isBefore(_start!)) {
        _start = d;
      } else {
        _end = d;
      }
    });
  }

  void _jumpTo(DateTime d) {
    final day = DateUtils.dateOnly(d);
    if (!_enabled(day)) return;
    AppHaptics.selection();
    setState(() {
      _start = day;
      _month = DateTime(day.year, day.month);
    });
  }

  String get _summary {
    final f = DateFormat('EEE, dd MMM yyyy');
    if (!widget.range) return _start == null ? 'Pick a date' : f.format(_start!);
    if (_start == null) return 'Pick start date';
    if (_end == null) return '${DateFormat('dd MMM').format(_start!)}  ->  pick end date';
    final days = _end!.difference(_start!).inDays + 1;
    return '${DateFormat('dd MMM').format(_start!)} - ${DateFormat('dd MMM yyyy').format(_end!)}  |  $days day${days == 1 ? '' : 's'}';
  }

  bool get _valid => widget.range ? (_start != null && _end != null) : _start != null;

  void _confirm() {
    AppHaptics.success();
    Navigator.pop(context, widget.range ? DateTimeRange(start: _start!, end: _end!) : _start);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Grabber(),
            AppSpacing.md.vGap,
            Text(widget.title, style: AppTextStyles.heading.copyWith(fontSize: 20)),
            if (widget.subtitle != null) Text(widget.subtitle!, style: AppTextStyles.caption),
            12.vGap,
            // selected value
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: Row(
                children: [
                  Icon(widget.range ? Iconsax.calendar_2_copy : Iconsax.calendar_1_copy, size: 18, color: AppColors.inkMuted),
                  10.hGap,
                  Expanded(
                    child: Text(_summary, style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            if (!widget.range) ...[
              10.vGap,
              Row(
                children: [
                  for (final (label, d) in [
                    ('Today', _today),
                    ('Yesterday', _today.subtract(const Duration(days: 1))),
                    ('2 days ago', _today.subtract(const Duration(days: 2))),
                  ])
                    if (_enabled(d))
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _Chip(label: label, selected: _start == d, onTap: () => _jumpTo(d)),
                      ),
                ],
              ),
            ],
            14.vGap,
            // month header
            Row(
              children: [
                GestureDetector(
                  onTap: () => setState(() => _monthGrid = !_monthGrid),
                  child: Row(
                    children: [
                      Text(DateFormat('MMMM yyyy').format(_month), style: AppTextStyles.title),
                      4.hGap,
                      AnimatedRotation(
                        turns: _monthGrid ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(Iconsax.arrow_down_1_copy, size: 16, color: AppColors.primary),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (!_monthGrid) ...[
                  _RoundIcon(icon: Iconsax.arrow_left_2_copy, enabled: _canBack, onTap: () => _shift(-1)),
                  8.hGap,
                  _RoundIcon(icon: Iconsax.arrow_right_3_copy, enabled: _canForward, onTap: () => _shift(1)),
                ],
              ],
            ),
            10.vGap,
            SizedBox(
              height: 6 * 44 + 24,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, anim) {
                  final dx = child.key == ValueKey('$_month$_monthGrid') ? 0.15 * _slide : -0.15 * _slide;
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(anim), child: child),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey('$_month$_monthGrid'),
                  child: _monthGrid ? _monthYearGrid() : _dayGrid(),
                ),
              ),
            ),
            AppSpacing.sm.vGap,
            ElevatedButton(onPressed: _valid ? _confirm : null, child: Text(widget.confirmLabel)),
          ],
        ),
      ),
    );
  }

  Widget _dayGrid() {
    final firstOfMonth = DateTime(_month.year, _month.month);
    final lead = firstOfMonth.weekday - 1;
    final daysIn = DateUtils.getDaysInMonth(_month.year, _month.month);
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -150) _shift(1);
        if (v > 150) _shift(-1);
      },
      child: Column(
        children: [
          Row(
            children: [
              for (final l in labels)
                Expanded(child: Center(child: Text(l, style: AppTextStyles.overline.copyWith(fontSize: 10)))),
            ],
          ),
          8.vGap,
          for (var week = 0; week < 6; week++)
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  for (var dow = 0; dow < 7; dow++) Expanded(child: _cell(week * 7 + dow - lead + 1, daysIn)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(int day, int daysIn) {
    if (day < 1 || day > daysIn) return const SizedBox.shrink();
    final d = DateTime(_month.year, _month.month, day);
    final enabled = _enabled(d);
    final isStart = _start == d;
    final isEnd = _end == d;
    final selected = isStart || isEnd;
    final inRange = widget.range && _start != null && _end != null && d.isAfter(_start!) && d.isBefore(_end!);
    final isToday = d == _today;
    final hasRange = widget.range && _start != null && _end != null && _start != _end;

    return GestureDetector(
      onTap: () => _tap(d),
      behavior: HitTestBehavior.opaque,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // range band
          if (inRange || (hasRange && (isStart || isEnd)))
            Positioned.fill(
              top: 4,
              bottom: 4,
              child: Row(
                children: [
                  Expanded(child: Container(color: (inRange || isEnd) ? AppColors.primarySoft : Colors.transparent)),
                  Expanded(child: Container(color: (inRange || isStart) ? AppColors.primarySoft : Colors.transparent)),
                ],
              ),
            ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.ink : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: isToday && !selected ? Border.all(color: AppColors.primary, width: 1.5) : null,
            ),
            child: Text(
              '$day',
              style: AppTextStyles.body.copyWith(
                fontWeight: selected || isToday ? FontWeight.w800 : FontWeight.w600,
                color: !enabled
                    ? AppColors.border
                    : selected
                    ? Colors.white
                    : isToday
                    ? AppColors.primary
                    : (d.weekday == DateTime.sunday ? AppColors.textSecondary : AppColors.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthYearGrid() {
    final year = _month.year;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RoundIcon(
              icon: Iconsax.arrow_left_2_copy,
              enabled: year > _first.year,
              onTap: () => setState(() => _month = DateTime(year - 1, _month.month)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text('$year', style: AppTextStyles.heading.copyWith(fontSize: 20)),
            ),
            _RoundIcon(
              icon: Iconsax.arrow_right_3_copy,
              enabled: year < _last.year,
              onTap: () => setState(() => _month = DateTime(year + 1, _month.month)),
            ),
          ],
        ),
        16.vGap,
        Expanded(
          child: GridView.count(
            padding: EdgeInsets.zero,
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.3,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var m = 1; m <= 12; m++)
                Builder(
                  builder: (_) {
                    final enabled = !DateTime(year, m + 1, 0).isBefore(_first) && !DateTime(year, m).isAfter(_last);
                    final current = _month.month == m;
                    return GestureDetector(
                      onTap: enabled
                          ? () {
                              AppHaptics.selection();
                              setState(() {
                                _month = DateTime(year, m);
                                _monthGrid = false;
                              });
                            }
                          : null,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: current ? AppColors.ink : AppColors.background,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          DateFormat('MMM').format(DateTime(year, m)),
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w700,
                            color: !enabled ? AppColors.border : (current ? Colors.white : AppColors.textPrimary),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap, this.enabled = true});
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: enabled ? onTap : null,
    child: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(11)),
      child: Icon(icon, size: 16, color: enabled ? AppColors.textPrimary : AppColors.border),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onTap, this.selected = false});
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : AppColors.background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.textPrimary),
      ),
    ),
  );
}

// ═════════════════════════════════════════════════════════════ TIME

class _TimeSheet extends StatefulWidget {
  const _TimeSheet({
    required this.title,
    required this.initial,
    required this.allowNow,
    required this.confirmLabel,
    required this.presets,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final TimeOfDay initial;
  final bool allowNow;
  final String confirmLabel;
  final List<TimeOfDay> presets;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late int _hour12 = widget.initial.hourOfPeriod == 0 ? 12 : widget.initial.hourOfPeriod;
  late int _minute = widget.initial.minute;
  late bool _pm = widget.initial.period == DayPeriod.pm;

  // looping wheels: start in the middle of a big list so it can spin both ways
  static const _loops = 1000;
  late final _hourCtrl = FixedExtentScrollController(initialItem: 12 * (_loops ~/ 2) + (_hour12 - 1));
  late final _minuteCtrl = FixedExtentScrollController(initialItem: 60 * (_loops ~/ 2) + _minute);

  static const double _itemExtent = 56;

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  TimeOfDay get _value => TimeOfDay(hour: (_hour12 % 12) + (_pm ? 12 : 0), minute: _minute);

  void _set(TimeOfDay t) {
    AppHaptics.selection();
    final h12 = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    setState(() {
      _pm = t.period == DayPeriod.pm;
      _hour12 = h12;
      _minute = t.minute;
    });
    // move wheels to the nearest matching item
    final hBase = _hourCtrl.selectedItem - (_hourCtrl.selectedItem % 12);
    final mBase = _minuteCtrl.selectedItem - (_minuteCtrl.selectedItem % 60);
    _hourCtrl.animateToItem(hBase + h12 - 1, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    _minuteCtrl.animateToItem(mBase + t.minute, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
  }

  String _fmt(TimeOfDay t) {
    final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    return '$h:${t.minute.toString().padLeft(2, '0')} ${t.period == DayPeriod.am ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Grabber(),
            AppSpacing.md.vGap,
            Text(widget.title, style: AppTextStyles.heading.copyWith(fontSize: 20)),
            if (widget.subtitle != null) Text(widget.subtitle!, style: AppTextStyles.caption),
            16.vGap,
            // wheels on a dark panel
            Container(
              height: _itemExtent * 3 + 16,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.lg)),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // selection band
                  Container(
                    height: _itemExtent,
                    decoration: BoxDecoration(color: AppColors.inkRaised, borderRadius: BorderRadius.circular(AppRadius.md)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _Wheel(
                          controller: _hourCtrl,
                          count: 12,
                          label: (i) => '${i + 1}',
                          selected: _hour12 - 1,
                          onChanged: (i) => setState(() => _hour12 = i + 1),
                        ),
                      ),
                      Text(':', style: AppTextStyles.largeTitle.copyWith(color: Colors.white, fontSize: 34)),
                      Expanded(
                        child: _Wheel(
                          controller: _minuteCtrl,
                          count: 60,
                          label: (i) => i.toString().padLeft(2, '0'),
                          selected: _minute,
                          onChanged: (i) => setState(() => _minute = i),
                        ),
                      ),
                      8.hGap,
                      // AM / PM
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final (label, pm) in [('AM', false), ('PM', true)])
                            GestureDetector(
                              onTap: () {
                                AppHaptics.selection();
                                setState(() => _pm = pm);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 58,
                                height: 44,
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _pm == pm ? AppColors.primary : AppColors.inkRaised,
                                  borderRadius: BorderRadius.circular(AppRadius.sm),
                                ),
                                child: Text(
                                  label,
                                  style: AppTextStyles.body.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: _pm == pm ? Colors.white : AppColors.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            14.vGap,
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _Chip(label: 'Now', onTap: () => _set(TimeOfDay.now())),
                  ),
                  for (final t in widget.presets)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _Chip(label: _fmt(t), selected: t == _value, onTap: () => _set(t)),
                    ),
                ],
              ),
            ),
            AppSpacing.md.vGap,
            ElevatedButton(
              onPressed: () {
                AppHaptics.success();
                Navigator.pop(context, _value);
              },
              child: Text('${widget.confirmLabel}  |  ${_fmt(_value)}'),
            ),
            if (widget.allowNow)
              TextButton(
                onPressed: () => Navigator.pop(context, const TimeOfDay(hour: -1, minute: -1)),
                child: const Text('Use live current time'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Wheel extends StatelessWidget {
  const _Wheel({
    required this.controller,
    required this.count,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final FixedExtentScrollController controller;
  final int count;
  final String Function(int) label;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: _TimeSheetState._itemExtent,
      physics: const FixedExtentScrollPhysics(),
      diameterRatio: 1.6,
      perspective: 0.004,
      overAndUnderCenterOpacity: 0.35,
      onSelectedItemChanged: (i) {
        HapticFeedback.selectionClick();
        onChanged(i % count);
      },
      childDelegate: ListWheelChildLoopingListDelegate(
        children: [
          for (var i = 0; i < count; i++)
            Center(
              child: Text(
                label(i),
                style: AppTextStyles.number.copyWith(
                  fontSize: i == selected ? 34 : 26,
                  fontWeight: FontWeight.w800,
                  color: i == selected ? Colors.white : AppColors.inkMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
