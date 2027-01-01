import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../db.dart';
import '../pdf_service.dart';
import '../util.dart';

/// رقم واتساب دولي من رقم محلي: 0933... ← 963933...
String waNumber(String s) {
  var d = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('0')) d = '963${d.substring(1)}';
  return d;
}

class AccountantScreen extends StatefulWidget {
  const AccountantScreen({super.key});
  @override
  State<AccountantScreen> createState() => _AS();
}

class _AS extends State<AccountantScreen> {
  List<Row_> invs = [], pays = [], purs = [];
  final Map<int, InvDiff> diffs = {};
  String accName = '', accPhone = '', shop = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final a = await DB.unsentInvoices();
    final b = await DB.unsentPayments();
    final pu = await DB.unsentPurchases();
    final s = await DB.settings();
    final dm = <int, InvDiff>{};
    for (final e in a) {
      final df = await DB.diffFor(toI(e['id']));
      if (df != null && df.changed) dm[toI(e['id'])] = df;
    }
    if (!mounted) return;
    setState(() {
      diffs
        ..clear()
        ..addAll(dm);
      invs = a;
      pays = b;
      purs = pu;
      accName = s['acc_name'] ?? '';
      accPhone = s['acc_phone'] ?? '';
      shop = s['shop_name'] ?? '';
    });
  }

  List<int> get invIds => [for (final e in invs) toI(e['id'])];
  List<int> get payIds => [for (final e in pays) toI(e['id'])];
  List<int> get purIds => [for (final e in purs) toI(e['id'])];

  Map<String, double> totals(List<Row_> rows, String key) {
    final m = <String, double>{};
    for (final e in rows) {
      m[str(e['currency'])] = (m[str(e['currency'])] ?? 0) + dbl(e[key]);
    }
    return m;
  }

  String tot(Map<String, double> m) => m.isEmpty ? '0' : m.entries.map((e) => moneyC(e.value, e.key)).join(' + ');

  String get message {
    final day = DateFormat('yyyy/MM/dd').format(DateTime.now());
    return 'تقرير يوم $day${shop.isEmpty ? '' : ' - $shop'}\n'
        'عدد الفواتير: ${invs.length}${diffs.isEmpty ? '' : ' (منها ${diffs.length} معدّلة ⚠)'}\n'
        'المبيعات: ${tot(totals(invs, 'total'))}\n'
        'الدفعات المستلمة: ${tot(totals(pays, 'amount'))}\n'
        '${purs.isEmpty ? '' : 'فواتير الشراء: ${purs.length} بإجمالي ${tot(totals(purs, 'total'))}\n'}'
        '(التفاصيل في ملف PDF المرفق)';
  }

  Future<void> send() async {
    if (invs.isEmpty && pays.isEmpty && purs.isEmpty) return toast(context, 'لا توجد حركات جديدة لإرسالها');
    setState(() => busy = true);
    try {
      final bytes = await PdfService.daily(invIds, pays, purs);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/تقرير_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf');
      await f.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], text: message);
      if (!mounted) return;
      final ok = await confirm(context, 'هل تم إرسال التقرير للمحاسب؟\n(عند التأكيد تُعلَّم هذه الفواتير والدفعات كمُرسلة ولن تدخل في التقرير القادم)');
      if (ok) {
        await DB.markSent(invIds, payIds, purIds);
        await load();
        if (mounted) toast(context, 'تم تعليمها كمُرسلة');
      }
    } catch (e) {
      if (mounted) toast(context, 'تعذّر إنشاء التقرير: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> openChat({bool withText = false}) async {
    if (accPhone.trim().isEmpty) return toast(context, 'أدخل رقم المحاسب من الإعدادات أولاً');
    final url = 'https://wa.me/${waNumber(accPhone)}${withText ? '?text=${Uri.encodeComponent(message)}' : ''}';
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) toast(context, 'تعذّر فتح واتساب');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('إرسال التقرير للمحاسب')),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(14), children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(backgroundColor: cs.primaryContainer, child: Icon(Icons.support_agent, color: cs.onPrimaryContainer)),
              title: Text(accName.isEmpty ? 'لم يتم تحديد المحاسب' : accName, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(accPhone.isEmpty ? 'أضف اسمه ورقمه من الإعدادات ← المحاسب' : accPhone),
              trailing: IconButton(icon: const Icon(Icons.chat), tooltip: 'فتح محادثة المحاسب', onPressed: () => openChat()),
            ),
          ),
          Row(children: [
            Expanded(child: _stat('فواتير لم تُرسل', '${invs.length}', cs.primary)),
            Expanded(child: _stat('دفعات لم تُرسل', '${pays.length}', Colors.green.shade700)),
            Expanded(child: _stat('مشتريات لم تُرسل', '${purs.length}', Colors.brown.shade600)),
          ]),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('المبيعات: ${tot(totals(invs, 'total'))}', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('الدفعات: ${tot(totals(pays, 'amount'))}', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('المشتريات: ${tot(totals(purs, 'total'))}', style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            icon: const Icon(Icons.send),
            label: Text(busy ? 'جارٍ التجهيز...' : 'إرسال التقرير عبر واتساب'),
            onPressed: busy ? null : send,
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.print),
                label: const Text('معاينة / طباعة'),
                onPressed: () => PdfService.run(context, () => PdfService.daily(invIds, pays, purs), 'تقرير_اليوم', print: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.message), label: const Text('ملخص نصي فقط'), onPressed: () => openChat(withText: true))),
          ]),
          const SizedBox(height: 8),
          Text('الخطوات: اضغط "إرسال" ← اختر واتساب ← اختر المحاسب ← إرسال. ثم ارجع للتطبيق وأكّد أنه أُرسل.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const Divider(height: 28),
          if (invs.isEmpty && pays.isEmpty && purs.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('كل شيء مُرسَل للمحاسب ✔'))),
          if (invs.isNotEmpty) const Text('الفواتير غير المُرسلة', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final e in invs)
            ListTile(
              dense: true,
              leading: const Icon(Icons.receipt_long),
              title: Text('فاتورة ${invNo(e['number'])} - ${str(e['customer_name'])}'),
              subtitle: Text(fmtDate(e['date']) + (diffs.containsKey(toI(e['id'])) ? '\n⚠ معدّلة: ${diffs[toI(e['id'])]!.lines.take(2).join(' | ')}' : '')),
              isThreeLine: diffs.containsKey(toI(e['id'])),
              trailing: Text(moneyC(e['total'], e['currency']), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          if (purs.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('فواتير الشراء غير المُرسلة', style: TextStyle(fontWeight: FontWeight.bold))),
          for (final e in purs)
            ListTile(
              dense: true,
              leading: Icon(Icons.local_shipping_outlined, color: Colors.brown.shade600),
              title: Text('شراء ${invNo(e['number'])} - ${str(e['party_name'])}'),
              subtitle: Text(fmtDate(e['date'])),
              trailing: Text(moneyC(e['total'], 'USD'), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.brown.shade600)),
            ),
          if (pays.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('الدفعات غير المُرسلة', style: TextStyle(fontWeight: FontWeight.bold))),
          for (final e in pays)
            ListTile(
              dense: true,
              leading: Icon(Icons.payments, color: Colors.green.shade700),
              title: Text(str(e['customer_name'])),
              subtitle: Text('${fmtDate(e['date'])}  •  ${str(e['method'])}'),
              trailing: Text(moneyC(e['amount'], e['currency']), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green.shade700)),
            ),
        ]),
      ),
    );
  }

  Widget _stat(String t, String v, Color c) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Text(v, style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: c)),
            Text(t, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      );
}
