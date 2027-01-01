import 'package:flutter/material.dart';
import '../db.dart';
import '../util.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _RS();
}

class _RS extends State<ReportsScreen> {
  int period = 0;
  bool byValue = false;
  ReportData? d;

  static const periods = ['هذا الشهر', 'آخر 30 يوماً', 'هذه السنة', 'الكل'];

  DateTime? get from {
    final n = DateTime.now();
    switch (period) {
      case 0:
        return DateTime(n.year, n.month, 1);
      case 1:
        return n.subtract(const Duration(days: 30));
      case 2:
        return DateTime(n.year, 1, 1);
      default:
        return null;
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await DB.reports(from);
    if (mounted) setState(() => d = r);
  }

  String usd(double v) => moneyC(v, 'USD');

  Widget section(String title, IconData icon, Color color, Widget child, {Widget? trailing}) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 16, backgroundColor: color.withAlpha(40), child: Icon(icon, size: 18, color: color)),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              if (trailing != null) trailing,
            ]),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );

  Widget stat(String t, String v, Color c) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              Text(t, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              FittedBox(child: Text(v, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: c))),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final x = d;
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير والمخططات')),
      body: x == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(padding: const EdgeInsets.all(12), children: [
                SizedBox(
                  height: 44,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (var i = 0; i < periods.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(periods[i]),
                          selected: period == i,
                          onSelected: (_) {
                            period = i;
                            load();
                          },
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 4),
                Row(children: [
                  stat('المبيعات', usd(x.sales), primary),
                  stat('التحصيل', usd(x.payments), Colors.green.shade700),
                  stat('المشتريات', usd(x.purchases), Colors.brown.shade600),
                  stat('الفواتير', '${x.invoices}', Colors.orange.shade800),
                ]),
                section('المبيعات آخر 6 أشهر', Icons.show_chart, primary, VBarChart(data: x.monthly, color: primary, fmt: (v) => money(v))),
                section(
                  'أكثر المنتجات مبيعاً',
                  Icons.inventory_2,
                  Colors.deepPurple,
                  HBarChart(data: byValue ? x.topValue : x.topQty, color: Colors.deepPurple, fmt: (v) => byValue ? usd(v) : '${money(v)} قطعة'),
                  trailing: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [ButtonSegment(value: false, label: Text('كمية')), ButtonSegment(value: true, label: Text('قيمة'))],
                    selected: {byValue},
                    onSelectionChanged: (s) => setState(() => byValue = s.first),
                  ),
                ),
                section('أفضل الزبائن شراءً', Icons.shopping_bag, Colors.blue.shade700, HBarChart(data: x.buyers, color: Colors.blue.shade700, fmt: usd)),
                section('أكثر الزبائن تسديداً', Icons.payments, Colors.green.shade700, HBarChart(data: x.payers, color: Colors.green.shade700, fmt: usd)),
                section('أكثر الزبائن ديناً (حالياً)', Icons.warning_amber_rounded, Colors.red.shade700, HBarChart(data: x.debtors, color: Colors.red.shade700, fmt: usd)),
                Text('كل المبالغ بالدولار. الفواتير والدفعات بالليرة تُحوَّل بسعر صرفها وقت تسجيلها.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              ]),
            ),
    );
  }
}

/// مخطط أعمدة أفقية
class HBarChart extends StatelessWidget {
  final List<(String, double)> data;
  final Color color;
  final String Function(double) fmt;
  const HBarChart({super.key, required this.data, required this.color, required this.fmt});

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const Padding(padding: EdgeInsets.all(8), child: Text('لا توجد بيانات في هذه الفترة'));
    final mx = data.map((e) => e.$2).reduce((a, b) => a > b ? a : b);
    return Column(children: [
      for (var i = 0; i < data.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('${i + 1}. ', style: TextStyle(color: color, fontWeight: FontWeight.bold)),
              Expanded(child: Text(data[i].$1, overflow: TextOverflow.ellipsis)),
              Text(fmt(data[i].$2), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: mx <= 0 ? 0 : data[i].$2 / mx, minHeight: 10, color: color.withAlpha(i == 0 ? 255 : 200), backgroundColor: color.withAlpha(30)),
            ),
          ]),
        ),
    ]);
  }
}

/// مخطط أعمدة عمودية
class VBarChart extends StatelessWidget {
  final List<(String, double)> data;
  final Color color;
  final String Function(double) fmt;
  const VBarChart({super.key, required this.data, required this.color, required this.fmt});

  @override
  Widget build(BuildContext context) {
    final mx = data.isEmpty ? 0.0 : data.map((e) => e.$2).reduce((a, b) => a > b ? a : b);
    if (mx <= 0) return const Padding(padding: EdgeInsets.all(8), child: Text('لا توجد مبيعات في هذه الفترة'));
    return SizedBox(
      height: 190,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final e in data)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                FittedBox(child: Text(e.$2 == 0 ? '' : fmt(e.$2), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                const SizedBox(height: 3),
                Container(
                  height: 8 + 120 * (e.$2 / mx),
                  decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
                ),
                const SizedBox(height: 4),
                FittedBox(child: Text(e.$1, style: const TextStyle(fontSize: 11))),
              ]),
            ),
          ),
      ]),
    );
  }
}
