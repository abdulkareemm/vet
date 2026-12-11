import 'package:flutter/material.dart';
import '../db.dart';
import '../rate_dialog.dart';
import '../util.dart';
import 'invoices.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _S();
}

class _S extends State<Dashboard> {
  Map<String, double> st = {};
  double rate = 1;
  String rateDate = '';
  List<Row_> low = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final s = await DB.stats();
    final l = await DB.lowStock();
    final r = await DB.rate();
    final set = await DB.settings();
    if (!mounted) return;
    setState(() {
      st = s;
      low = l;
      rate = r;
      rateDate = set['rate_date'] ?? '';
    });
  }

  String lines(String prefix) {
    final u = st['${prefix}_USD'] ?? 0, s = st['${prefix}_SYP'] ?? 0;
    final out = <String>[];
    if (u != 0 || s == 0) out.add(moneyC(u, 'USD'));
    if (s != 0) out.add(moneyC(s, 'SYP'));
    return out.join('\n');
  }

  Widget card(String t, String v, IconData ic, Color c) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ic, color: c),
            const SizedBox(height: 8),
            Text(t),
            Text(v, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: c)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('مستودع البيطرية')),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.currency_exchange),
                title: Text(rate <= 1 ? 'لم يتم تحديد سعر الصرف' : 'سعر الصرف: 1\$ = ${money(rate)} ل.س', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: rateDate.isEmpty ? null : Text('آخر تحديث: ${fmtDate(rateDate)}'),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    if (await editRateDialog(context)) load();
                  },
                  child: const Text('تحديث'),
                ),
              ),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: card('مبيعات اليوم', lines('today'), Icons.point_of_sale, Theme.of(context).colorScheme.primary)),
              const SizedBox(width: 8),
              Expanded(child: card('ديون الزبائن', lines('debt'), Icons.account_balance_wallet, Colors.red.shade700)),
            ]),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              icon: const Icon(Icons.add),
              label: const Text('فاتورة جديدة'),
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const NewInvoice()));
                load();
              },
            ),
            const SizedBox(height: 20),
            const Text('تنبيهات انخفاض المخزون', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (low.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('لا توجد مواد منخفضة المخزون ✔')),
            for (final p in low)
              Card(
                color: Colors.orange.shade50,
                child: ListTile(
                  leading: const Icon(Icons.warning_amber, color: Colors.orange),
                  title: Text(str(p['name']), style: const TextStyle(color: Colors.black87)),
                  subtitle: Text('المتبقي: ${stockLabel(toI(p['stock_pieces']), toI(p['items_per_carton']), p['pack_unit'])}', style: const TextStyle(color: Colors.black54)),
                ),
              ),
          ]),
        ),
      );
}
