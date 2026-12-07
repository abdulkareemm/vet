import 'package:flutter/material.dart';
import '../db.dart';
import '../util.dart';
import 'invoices.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _S();
}

class _S extends State<Dashboard> {
  double today = 0, debts = 0;
  List<Row_> low = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final s = await DB.stats();
    final l = await DB.lowStock();
    if (!mounted) return;
    setState(() {
      today = s['today']!;
      debts = s['debts']!;
      low = l;
    });
  }

  Widget card(String t, String v, IconData ic, Color c) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ic, color: c),
            const SizedBox(height: 8),
            Text(t),
            Text(v, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: c)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('مستودع البيطرية')),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: card('مبيعات اليوم', money(today), Icons.point_of_sale, Colors.teal)),
              const SizedBox(width: 8),
              Expanded(child: card('ديون الزبائن', money(debts), Icons.account_balance_wallet, Colors.red.shade700)),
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
                  title: Text(str(p['name'])),
                  subtitle: Text('المتبقي: ${stockLabel(toI(p['stock_pieces']), toI(p['items_per_carton']))}'),
                ),
              ),
          ]),
        ),
      );
}
