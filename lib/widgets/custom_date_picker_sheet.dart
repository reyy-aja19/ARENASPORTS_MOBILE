import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

class CustomDatePickerSheet extends StatefulWidget {
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  const CustomDatePickerSheet({
    super.key,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  static Future<DateTime?> show(
    BuildContext context, {
    required DateTime initialDate,
    required DateTime firstDate,
    required DateTime lastDate,
  }) {
    return showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CustomDatePickerSheet(
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
      ),
    );
  }

  @override
  State<CustomDatePickerSheet> createState() => _CustomDatePickerSheetState();
}

class _CustomDatePickerSheetState extends State<CustomDatePickerSheet> {
  static const _monthNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
  ];
  static const _dayNames = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
  static const _longDayNames = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];

  late DateTime _selected;
  late DateTime _visibleMonth;
  late final DateTime _todayWib;

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _todayWibDate() {
    final nowUtc = DateTime.now().toUtc();
    final wib = nowUtc.add(const Duration(hours: 7));
    return DateTime(wib.year, wib.month, wib.day);
  }

  @override
  void initState() {
    super.initState();
    _todayWib = _todayWibDate();
    final first = _dateOnly(widget.firstDate);
    final last = _dateOnly(widget.lastDate);
    final init = _dateOnly(widget.initialDate);
    _selected = init.isBefore(first) ? first : (init.isAfter(last) ? last : init);
    _visibleMonth = DateTime(_selected.year, _selected.month);
  }

  bool _isBeforeFirst(DateTime d) => _dateOnly(d).isBefore(_dateOnly(widget.firstDate));
  bool _isAfterLast(DateTime d) => _dateOnly(d).isAfter(_dateOnly(widget.lastDate));
  bool _isSelectable(DateTime d) => !_isBeforeFirst(d) && !_isAfterLast(d);
  bool _isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatLong(DateTime d) {
    // DateTime.weekday: Mon=1..Sun=7
    final dayName = _longDayNames[d.weekday % 7];
    return '$dayName, ${d.day} ${_monthNames[d.month - 1]} ${d.year}';
  }

  void _goMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    });
  }

  void _pick(DateTime d) {
    if (!_isSelectable(d)) return;
    setState(() {
      _selected = _dateOnly(d);
      _visibleMonth = DateTime(_selected.year, _selected.month);
    });
  }

  DateTime get _tomorrow => _todayWib.add(const Duration(days: 1));

  DateTime get _nextSaturday {
    // If today is Saturday, use today; otherwise next Saturday.
    final wd = _todayWib.weekday; // Mon=1..Sun=7, Sat=6
    if (wd == DateTime.saturday) return _todayWib;
    final daysAhead = (DateTime.saturday - wd + 7) % 7;
    return _todayWib.add(Duration(days: daysAhead == 0 ? 7 : daysAhead));
  }

  Widget _quickChip({
    required String label,
    required DateTime date,
    required bool isDark,
  }) {
    final d = _dateOnly(date);
    final enabled = _isSelectable(d);
    final selected = _isSameDay(_selected, d);
    final bg = selected
        ? AppColors.primary
        : (isDark ? const Color(0xFF1F2D28) : const Color(0xFFF0FAF5));
    final fg = selected
        ? Colors.white
        : (enabled
            ? (isDark ? const Color(0xFFD7E7DF) : const Color(0xFF166534))
            : (isDark ? Colors.white38 : Colors.black38));
    final border = selected
        ? AppColors.primary
        : (isDark ? const Color(0xFF2E3F39) : const Color(0xFFBFE3CE));

    return InkWell(
      onTap: enabled ? () => _pick(d) : null,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF16211D) : Colors.white;
    final surfaceMuted = isDark ? const Color(0xFF1C2A26) : const Color(0xFFF6FAF8);
    final textPrimary = isDark ? const Color(0xFFEAF4EF) : const Color(0xFF18392B);
    final textSecondary = isDark ? const Color(0xFFA9BBB3) : const Color(0xFF6B7C75);
    final border = isDark ? const Color(0xFF2A3A35) : const Color(0xFFE3EBE7);

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
              blurRadius: 24,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.calendar_month_rounded, color: AppColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pilih Tanggal Bermain',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatLong(_selected),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: textSecondary),
                  tooltip: 'Tutup',
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _quickChip(label: 'Hari Ini', date: _todayWib, isDark: isDark),
                const SizedBox(width: 8),
                _quickChip(label: 'Besok', date: _tomorrow, isDark: isDark),
                const SizedBox(width: 8),
                _quickChip(label: 'Sabtu Ini', date: _nextSaturday, isDark: isDark),
              ],
            ),
            const SizedBox(height: 16),
            _buildMonthHeader(isDark, textPrimary, textSecondary, border, surfaceMuted),
            const SizedBox(height: 10),
            _buildWeekdayHeader(textSecondary),
            const SizedBox(height: 6),
            _buildCalendarGrid(isDark, textPrimary, textSecondary),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textPrimary,
                      side: BorderSide(color: border),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, _selected),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Pilih Tanggal', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthHeader(bool isDark, Color textPrimary, Color textSecondary, Color border, Color surfaceMuted) {
    final monthLabel = '${_monthNames[_visibleMonth.month - 1]} ${_visibleMonth.year}';
    final canPrev = !(_visibleMonth.year == widget.firstDate.year && _visibleMonth.month == widget.firstDate.month);
    final canNext = !(_visibleMonth.year == widget.lastDate.year && _visibleMonth.month == widget.lastDate.month);

    Widget navBtn({required IconData icon, required bool enabled, required VoidCallback onTap}) {
      return InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: surfaceMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Icon(icon, size: 18, color: enabled ? textPrimary : textSecondary.withValues(alpha: 0.35)),
        ),
      );
    }

    return Row(
      children: [
        navBtn(icon: Icons.chevron_left_rounded, enabled: canPrev, onTap: () => _goMonth(-1)),
        Expanded(
          child: Center(
            child: Text(
              monthLabel,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textPrimary),
            ),
          ),
        ),
        navBtn(icon: Icons.chevron_right_rounded, enabled: canNext, onTap: () => _goMonth(1)),
      ],
    );
  }

  Widget _buildWeekdayHeader(Color textSecondary) {
    return Row(
      children: _dayNames.map((d) {
        final isSun = d == 'Min';
        return Expanded(
          child: Center(
            child: Text(
              d,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isSun ? const Color(0xFFE07A7A) : textSecondary,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCalendarGrid(bool isDark, Color textPrimary, Color textSecondary) {
    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    // Dart weekday: Mon=1..Sun=7. We want Sunday-first columns.
    final leading = firstOfMonth.weekday % 7; // Sun(7)->0, Mon(1)->1, ...
    final totalCells = leading + daysInMonth;
    final rows = ((totalCells) / 7).ceil();

    return Column(
      children: List.generate(rows, (row) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: List.generate(7, (col) {
              final cellIndex = row * 7 + col;
              final dayNum = cellIndex - leading + 1;
              if (dayNum < 1 || dayNum > daysInMonth) {
                return const Expanded(child: SizedBox(height: 44));
              }
              final date = DateTime(_visibleMonth.year, _visibleMonth.month, dayNum);
              final selectable = _isSelectable(date);
              final selected = _isSameDay(date, _selected);
              final isToday = _isSameDay(date, _todayWib);

              Color fg = textPrimary;
              if (!selectable) fg = textSecondary.withValues(alpha: 0.35);
              if (selected) fg = Colors.white;

              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: InkWell(
                    onTap: selectable ? () => _pick(date) : null,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        border: isToday && !selected
                            ? Border.all(color: AppColors.primary.withValues(alpha: 0.7), width: 1.2)
                            : null,
                        boxShadow: selected
                            ? [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.28),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$dayNum',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: selected || isToday ? FontWeight.w800 : FontWeight.w500,
                              color: fg,
                            ),
                          ),
                          if (isToday && !selected)
                            Container(
                              margin: const EdgeInsets.only(top: 3),
                              width: 4,
                              height: 4,
                              decoration: const BoxDecoration(
                                color: AppColors.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        );
      }),
    );
  }
}