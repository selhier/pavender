import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/shared_widgets.dart';

enum _SalesPreset {
  currentMonth,
  previousMonth,
  last3Months,
  currentYear,
  custom,
}

class SalesAnalyticsScreen extends ConsumerStatefulWidget {
  const SalesAnalyticsScreen({super.key});

  @override
  ConsumerState<SalesAnalyticsScreen> createState() =>
      _SalesAnalyticsScreenState();
}

class _SalesAnalyticsScreenState extends ConsumerState<SalesAnalyticsScreen> {
  _SalesPreset _preset = _SalesPreset.currentMonth;
  late DateTimeRange _range;

  @override
  void initState() {
    super.initState();
    _range = _monthRange(DateTime.now());
  }

  DateTimeRange _monthRange(DateTime monthRef) {
    final start = DateTime(monthRef.year, monthRef.month, 1);
    final end = DateTime(monthRef.year, monthRef.month + 1, 0, 23, 59, 59);
    return DateTimeRange(start: start, end: end);
  }

  void _selectPreset(_SalesPreset preset) {
    final now = DateTime.now();
    late DateTimeRange next;
    switch (preset) {
      case _SalesPreset.currentMonth:
        next = _monthRange(now);
        break;
      case _SalesPreset.previousMonth:
        next = _monthRange(DateTime(now.year, now.month - 1, 1));
        break;
      case _SalesPreset.last3Months:
        next = DateTimeRange(
          start: DateTime(now.year, now.month - 2, 1),
          end: DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
        break;
      case _SalesPreset.currentYear:
        next = DateTimeRange(
          start: DateTime(now.year, 1, 1),
          end: DateTime(now.year, 12, 31, 23, 59, 59),
        );
        break;
      case _SalesPreset.custom:
        return;
    }
    setState(() {
      _preset = preset;
      _range = next;
    });
  }

  void _shiftMonth(int delta) {
    final target = DateTime(_range.start.year, _range.start.month + delta, 1);
    final now = DateTime.now();
    final isCurrent = target.year == now.year && target.month == now.month;
    final prev = DateTime(now.year, now.month - 1, 1);
    final isPrev = target.year == prev.year && target.month == prev.month;

    setState(() {
      _range = _monthRange(target);
      _preset = isCurrent
          ? _SalesPreset.currentMonth
          : (isPrev ? _SalesPreset.previousMonth : _SalesPreset.custom);
    });
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final initialStart =
        _range.start.isAfter(now) ? DateTime(now.year, now.month, 1) : _range.start;
    final initialEnd = _range.end.isAfter(now) ? now : _range.end;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(
        start: initialStart,
        end: initialEnd.isBefore(initialStart) ? initialStart : initialEnd,
      ),
      helpText: 'Seleccionar rango de fechas',
      confirmText: 'Aplicar',
      cancelText: 'Cancelar',
    );

    if (picked != null) {
      setState(() {
        _preset = _SalesPreset.custom;
        _range = DateTimeRange(
          start: DateTime(picked.start.year, picked.start.month, picked.start.day),
          end: DateTime(
              picked.end.year, picked.end.month, picked.end.day, 23, 59, 59),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoicesAsync = ref.watch(invoicesStreamProvider);
    final currencyFmt = ref.watch(currencyFormatterProvider);
    final dateFmt = DateFormat('dd/MM/yyyy');
    final monthFmt = DateFormat('MMMM yyyy', 'es');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gráficos de Ventas'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        actions: [
          IconButton(
            tooltip: 'Elegir rango de fechas',
            icon: const Icon(Icons.date_range_rounded),
            onPressed: _pickDateRange,
          ),
        ],
      ),
      body: invoicesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (allInvoices) {
          final inRange = allInvoices.where((inv) {
            return !inv.createdAt.isBefore(_range.start) &&
                !inv.createdAt.isAfter(_range.end);
          }).toList();

          final paidInvoices =
              inRange.where((inv) => inv.status == 'paid').toList();
          final pendingInvoices =
              inRange.where((inv) => inv.status == 'issued').toList();

          final totalPaid =
              paidInvoices.fold<double>(0.0, (s, i) => s + i.total);
          final totalPending =
              pendingInvoices.fold<double>(0.0, (s, i) => s + i.total);
          final avgTicket =
              paidInvoices.isEmpty ? 0.0 : totalPaid / paidInvoices.length;

          final totalDays =
              _range.end.difference(_range.start).inDays.abs() + 1;
          final groupByMonth = totalDays > 45;

          final buckets = _buildBuckets(paidInvoices, groupByMonth);

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Filter bar & month stepper
                  _FilterHeader(
                    preset: _preset,
                    range: _range,
                    monthLabel: monthFmt.format(_range.start),
                    rangeLabel:
                        '${dateFmt.format(_range.start)} - ${dateFmt.format(_range.end)}',
                    onSelectPreset: _selectPreset,
                    onPrevMonth: () => _shiftMonth(-1),
                    onNextMonth: () => _shiftMonth(1),
                    onPickCustomRange: _pickDateRange,
                  ),
                  const SizedBox(height: 16),

                  // KPI Summary Row
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 680;
                      final summaryCards = [
                        _MiniMetricCard(
                          label: 'Ventas Pagadas',
                          value: currencyFmt.format(totalPaid),
                          sub: '${paidInvoices.length} factura(s)',
                          icon: Icons.payments_rounded,
                          color: AppColors.primary,
                        ),
                        _MiniMetricCard(
                          label: 'Ticket Promedio',
                          value: currencyFmt.format(avgTicket),
                          sub: 'Por factura pagada',
                          icon: Icons.analytics_rounded,
                          color: AppColors.accent,
                        ),
                        _MiniMetricCard(
                          label: 'Por Cobrar (Crédito)',
                          value: currencyFmt.format(totalPending),
                          sub: '${pendingInvoices.length} pendiente(s)',
                          icon: Icons.schedule_rounded,
                          color: AppColors.warning,
                        ),
                      ];

                      if (isWide) {
                        return Row(
                          children: summaryCards
                              .asMap()
                              .entries
                              .map((e) => Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                          right: e.key < summaryCards.length - 1
                                              ? 12
                                              : 0),
                                      child: e.value,
                                    ),
                                  ))
                              .toList(),
                        );
                      }
                      return Column(
                        children: summaryCards
                            .map((c) => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: c,
                                ))
                            .toList(),
                      );
                    },
                  ),
                  const SizedBox(height: 20),

                  // Primary Sales Trend Chart
                  _SalesPeriodChart(
                    buckets: buckets,
                    groupByMonth: groupByMonth,
                    currencyFmt: currencyFmt,
                  ),
                  const SizedBox(height: 20),

                  // Payment Methods Breakdown
                  _PaymentBreakdownCard(
                    invoices: paidInvoices,
                    currencyFmt: currencyFmt,
                  ),
                  const SizedBox(height: 20),

                  // Invoices list in period
                  Text(
                    'Facturas del Período (${inRange.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  if (inRange.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardTheme.color,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Theme.of(context).dividerColor),
                      ),
                      child: const Center(
                        child: Text(
                          'No hay ventas registradas en el rango seleccionado',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                    )
                  else
                    ...inRange.take(30).map((inv) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.receipt_long_rounded,
                                  color: AppColors.primary, size: 20),
                            ),
                            title: Text(inv.invoiceNumber,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              '${inv.customerName ?? 'Cliente general'} • ${dateFmt.format(inv.createdAt)}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                            trailing: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  currencyFmt.format(inv.total),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 2),
                                StatusBadge(status: inv.status),
                              ],
                            ),
                            onTap: () => context.push('/invoices/${inv.id}'),
                          ),
                        )),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<_SalesBucket> _buildBuckets(List<Invoice> paidInvoices, bool byMonth) {
    final buckets = <_SalesBucket>[];
    if (byMonth) {
      var cursor = DateTime(_range.start.year, _range.start.month, 1);
      final endMonth = DateTime(_range.end.year, _range.end.month, 1);
      while (!cursor.isAfter(endMonth)) {
        final total = paidInvoices
            .where((i) =>
                i.createdAt.year == cursor.year &&
                i.createdAt.month == cursor.month)
            .fold<double>(0.0, (s, i) => s + i.total);
        buckets.add(_SalesBucket(
          label: DateFormat('MMM yy', 'es').format(cursor),
          fullLabel: DateFormat('MMMM yyyy', 'es').format(cursor),
          total: total,
        ));
        cursor = DateTime(cursor.year, cursor.month + 1, 1);
      }
      return buckets;
    }

    var cursor =
        DateTime(_range.start.year, _range.start.month, _range.start.day);
    final endDay = DateTime(_range.end.year, _range.end.month, _range.end.day);
    while (!cursor.isAfter(endDay)) {
      final total = paidInvoices
          .where((i) =>
              i.createdAt.year == cursor.year &&
              i.createdAt.month == cursor.month &&
              i.createdAt.day == cursor.day)
          .fold<double>(0.0, (s, i) => s + i.total);
      buckets.add(_SalesBucket(
        label: DateFormat('dd/MM').format(cursor),
        fullLabel: DateFormat('dd MMM yyyy', 'es').format(cursor),
        total: total,
      ));
      cursor = cursor.add(const Duration(days: 1));
    }
    return buckets;
  }
}

class _SalesBucket {
  final String label;
  final String fullLabel;
  final double total;
  const _SalesBucket({
    required this.label,
    required this.fullLabel,
    required this.total,
  });
}

class _FilterHeader extends StatelessWidget {
  final _SalesPreset preset;
  final DateTimeRange range;
  final String monthLabel;
  final String rangeLabel;
  final ValueChanged<_SalesPreset> onSelectPreset;
  final VoidCallback onPrevMonth;
  final VoidCallback onNextMonth;
  final VoidCallback onPickCustomRange;

  const _FilterHeader({
    required this.preset,
    required this.range,
    required this.monthLabel,
    required this.rangeLabel,
    required this.onSelectPreset,
    required this.onPrevMonth,
    required this.onNextMonth,
    required this.onPickCustomRange,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Mes anterior',
                onPressed: onPrevMonth,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      preset == _SalesPreset.custom ||
                              preset == _SalesPreset.last3Months ||
                              preset == _SalesPreset.currentYear
                          ? rangeLabel
                          : monthLabel[0].toUpperCase() + monthLabel.substring(1),
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      rangeLabel,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Mes siguiente',
                onPressed: onNextMonth,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Mes Actual'),
                selected: preset == _SalesPreset.currentMonth,
                onSelected: (_) => onSelectPreset(_SalesPreset.currentMonth),
              ),
              ChoiceChip(
                label: const Text('Mes Anterior'),
                selected: preset == _SalesPreset.previousMonth,
                onSelected: (_) => onSelectPreset(_SalesPreset.previousMonth),
              ),
              ChoiceChip(
                label: const Text('Últimos 3 Meses'),
                selected: preset == _SalesPreset.last3Months,
                onSelected: (_) => onSelectPreset(_SalesPreset.last3Months),
              ),
              ChoiceChip(
                label: const Text('Año Actual'),
                selected: preset == _SalesPreset.currentYear,
                onSelected: (_) => onSelectPreset(_SalesPreset.currentYear),
              ),
              ActionChip(
                avatar: const Icon(Icons.calendar_today_rounded, size: 16),
                label: Text(
                  preset == _SalesPreset.custom
                      ? 'Rango: $rangeLabel'
                      : 'Elegir Rango',
                ),
                onPressed: onPickCustomRange,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final IconData icon;
  final Color color;

  const _MiniMetricCard({
    required this.label,
    required this.value,
    required this.sub,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(sub, style: TextStyle(fontSize: 11, color: color)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesPeriodChart extends StatelessWidget {
  final List<_SalesBucket> buckets;
  final bool groupByMonth;
  final NumberFormat currencyFmt;

  const _SalesPeriodChart({
    required this.buckets,
    required this.groupByMonth,
    required this.currencyFmt,
  });

  @override
  Widget build(BuildContext context) {
    final maxVal = buckets.fold<double>(
      0.0,
      (max, b) => b.total > max ? b.total : max,
    );
    final topY = maxVal <= 0 ? 100.0 : (maxVal * 1.2);
    final labelStep = buckets.length <= 8
        ? 1
        : (buckets.length / 6).ceil().clamp(1, buckets.length);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            groupByMonth ? 'Ventas por Mes' : 'Ventas por Día',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 240,
            child: buckets.isEmpty
                ? const Center(
                    child: Text('Sin datos en este rango',
                        style: TextStyle(color: Colors.grey)))
                : BarChart(
                    BarChartData(
                      maxY: topY,
                      minY: 0,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: Theme.of(context).dividerColor,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            final b = buckets[group.x.toInt()];
                            return BarTooltipItem(
                              '${b.fullLabel}\n${currencyFmt.format(b.total)}',
                              const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 56,
                            getTitlesWidget: (val, meta) {
                              if (val == meta.max) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                NumberFormat.compactCurrency(
                                  symbol: currencyFmt.currencySymbol,
                                  decimalDigits: 0,
                                ).format(val),
                                style: const TextStyle(
                                    fontSize: 10, color: Colors.grey),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            getTitlesWidget: (val, meta) {
                              final idx = val.toInt();
                              if (idx < 0 ||
                                  idx >= buckets.length ||
                                  idx % labelStep != 0) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  buckets[idx].label,
                                  style: const TextStyle(
                                      fontSize: 10, color: Colors.grey),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: buckets.asMap().entries.map((entry) {
                        return BarChartGroupData(
                          x: entry.key,
                          barRods: [
                            BarChartRodData(
                              toY: entry.value.total,
                              width: buckets.length > 20 ? 7 : 14,
                              gradient: AppColors.gradient,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PaymentBreakdownCard extends StatelessWidget {
  final List<Invoice> invoices;
  final NumberFormat currencyFmt;

  const _PaymentBreakdownCard({
    required this.invoices,
    required this.currencyFmt,
  });

  @override
  Widget build(BuildContext context) {
    final totals = <String, double>{
      'Efectivo': 0.0,
      'Tarjeta': 0.0,
      'Transferencia': 0.0,
      'Otro': 0.0,
    };

    for (final inv in invoices) {
      switch (inv.paymentMethod) {
        case 'cash':
          totals['Efectivo'] = totals['Efectivo']! + inv.total;
          break;
        case 'card':
          totals['Tarjeta'] = totals['Tarjeta']! + inv.total;
          break;
        case 'transfer':
          totals['Transferencia'] = totals['Transferencia']! + inv.total;
          break;
        default:
          totals['Otro'] = totals['Otro']! + inv.total;
      }
    }

    final grand = totals.values.fold<double>(0.0, (s, v) => s + v);
    final entries =
        totals.entries.where((e) => e.value > 0).toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Desglose por Método de Pago',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          if (entries.isEmpty)
            const Text('Sin pagos registrados en este período',
                style: TextStyle(color: Colors.grey))
          else
            ...entries.map((e) {
              final pct = grand > 0 ? (e.value / grand) : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(e.key,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${currencyFmt.format(e.value)} (${(pct * 100).toStringAsFixed(0)}%)',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: pct,
                        minHeight: 8,
                        backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
