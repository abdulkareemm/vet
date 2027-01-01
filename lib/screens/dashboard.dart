import 'package:flutter/material.dart';
import '../db.dart';
import '../rate_dialog.dart';
import '../util.dart';
import 'accountant.dart';
import 'customers.dart';
import 'invoices.dart';
import 'items.dart';
import 'purchases.dart';
import 'reports.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _S();
}

class _S extends State<Dashboard> {
  Map<String, double> st = {};
  double rate = 1;
  String rateDate = '';
  String shop = '';
  List<Row_> low = [];
  int unsent = 0, accHour = 20;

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
    final ui = await DB.unsentInvoices();
    final up = await DB.unsentPayments();
    final upu = await DB.unsentPurchases();
    if (!mounted) return;
    setState(() {
      st = s;
      low = l;
      rate = r;
      rateDate = set['rate_date'] ?? '';
      shop = set['shop_name'] ?? '';
      unsent = ui.length + up.length + upu.length;
      accHour = int.tryParse(set['acc_hour'] ?? '') ?? 20;
    });
  }

  String lines(String prefix) {
    final u = st['${prefix}_USD'] ?? 0, s = st['${prefix}_SYP'] ?? 0;
    final out = <String>[];
    if (u != 0 || s == 0) out.add(moneyC(u, 'USD'));
    if (s != 0) out.add(moneyC(s, 'SYP'));
    return out.join('\n');
  }

  Future<void> go(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    load();
  }

  Widget stat(String t, String v, IconData ic, Color c) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 18, backgroundColor: c.withAlpha(35), child: Icon(ic, color: c, size: 20)),
              const SizedBox(height: 10),
              Text(t, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 2),
              Text(v, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: c)),
            ]),
          ),
        ),
      );

  Widget action(String t, IconData ic, VoidCallback onTap) {
    final c = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(16)),
              child: Icon(ic, color: c.onPrimaryContainer, size: 26),
            ),
            const SizedBox(height: 6),
            Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(shop.isEmpty ? 'مستودع البيطرية' : shop)),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(14), children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [cs.primary, cs.primary.withAlpha(190)], begin: Alignment.topRight, end: Alignment.bottomLeft),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(children: [
              Icon(Icons.currency_exchange, color: cs.onPrimary, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('سعر الصرف', style: TextStyle(color: cs.onPrimary.withAlpha(210), fontSize: 12)),
                  Text(rate <= 1 ? 'لم يُحدَّد بعد' : '1\$ = ${money(rate)} ل.س', style: TextStyle(color: cs.onPrimary, fontSize: 20, fontWeight: FontWeight.bold)),
                  if (rateDate.isNotEmpty) Text('آخر تحديث: ${fmtDate(rateDate)}', style: TextStyle(color: cs.onPrimary.withAlpha(200), fontSize: 11)),
                ]),
              ),
              FilledButton.tonal(
                onPressed: () async {
                  if (await editRateDialog(context)) load();
                },
                child: const Text('تحديث'),
              ),
            ]),
          ),
          if (unsent > 0 && DateTime.now().hour >= accHour)
            Card(
              color: Colors.orange.shade100,
              child: ListTile(
                leading: const Icon(Icons.send_to_mobile, color: Colors.deepOrange),
                title: Text('لديك $unsent حركة لم تُرسل للمحاسب', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)),
                subtitle: const Text('حان وقت التقرير اليومي', style: TextStyle(color: Colors.black54)),
                trailing: FilledButton(onPressed: () => go(const AccountantScreen()), child: const Text('إرسال')),
              ),
            ),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            stat('مبيعات اليوم', lines('today'), Icons.point_of_sale, cs.primary),
            stat('ديون الزبائن', lines('debt'), Icons.account_balance_wallet, Colors.red.shade700),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            action('فاتورة بيع', Icons.receipt_long, () => go(const NewInvoice())),
            action('شراء بضاعة', Icons.local_shipping_outlined, () => go(const PurchasesScreen())),
            action('زبون جديد', Icons.person_add_alt_1, () => go(const CustomerForm())),
          ]),
          Row(children: [
            action('مادة جديدة', Icons.add_box_outlined, () => go(const ProductForm())),
            action('التقارير', Icons.bar_chart_rounded, () => go(const ReportsScreen())),
            action('للمحاسب', Icons.send_to_mobile, () => go(const AccountantScreen())),
          ]),
          const SizedBox(height: 14),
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
}
