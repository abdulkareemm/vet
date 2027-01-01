import 'package:flutter/material.dart';
import '../db.dart';
import '../export_syp.dart';
import '../pdf_service.dart';
import '../util.dart';
import 'invoices.dart';
import 'purchases.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _S();
}

class _S extends State<CustomersScreen> {
  String q = '';
  List<Row_> list = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await DB.customers(q: q);
    if (mounted) setState(() => list = r);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الزبائن')),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.person_add),
          label: const Text('زبون جديد'),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomerForm()));
            load();
          },
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث بالاسم أو الهاتف...', border: OutlineInputBorder()),
              onChanged: (v) {
                q = v;
                load();
              },
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('لا يوجد زبائن'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final c = list[i];
                      final b = dbl(c['balance']);
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: ListTile(
                          leading: CircleAvatar(backgroundColor: balColor(b).withAlpha(40), child: Text(str(c['name']).isEmpty ? '?' : str(c['name']).substring(0, 1), style: TextStyle(color: balColor(b), fontWeight: FontWeight.bold))),
                          title: Text(str(c['name']), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(str(c['phone'])),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(moneyS(b, c['currency']), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: balColor(b))),
                            Text(b < 0 ? 'عليه' : (b > 0 ? 'له' : ''), style: const TextStyle(fontSize: 11)),
                          ]),
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerDetail(id: toI(c['id']))));
                            load();
                          },
                        ),
                      );
                    },
                  ),
          ),
        ]),
      );
}

class CustomerForm extends StatefulWidget {
  final Row_? customer;
  const CustomerForm({super.key, this.customer});
  @override
  State<CustomerForm> createState() => _CF();
}

class _CF extends State<CustomerForm> {
  final key = GlobalKey<FormState>();
  late final name = TextEditingController(text: str(widget.customer?['name']));
  late final phone = TextEditingController(text: str(widget.customer?['phone']));
  late final addr = TextEditingController(text: str(widget.customer?['address']));
  late final open = TextEditingController(text: widget.customer == null ? '' : numStr0(dbl(widget.customer!['opening_balance'])));
  late String cur = (widget.customer == null || str(widget.customer!['currency']).isEmpty) ? 'USD' : str(widget.customer!['currency']);

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    return Scaffold(
      appBar: AppBar(title: Text(c == null ? 'زبون جديد' : 'تعديل زبون'), actions: [
        if (c != null)
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await confirm(context, 'حذف هذا الزبون؟')) return;
                final ok = await DB.deleteCustomer(toI(c['id']));
                if (!context.mounted) return;
                if (ok) {
                  Navigator.pop(context, 'deleted');
                } else {
                  toast(context, 'لا يمكن حذف زبون لديه فواتير أو دفعات');
                }
              }),
      ]),
      body: Form(
        key: key,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: name, decoration: const InputDecoration(labelText: 'الاسم', border: OutlineInputBorder()), validator: (v) => (v ?? '').trim().isEmpty ? 'مطلوب' : null),
          const SizedBox(height: 12),
          TextFormField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الهاتف', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextFormField(controller: addr, decoration: const InputDecoration(labelText: 'العنوان', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          const Text('عملة حساب الزبون'),
          SegmentedButton<String>(
            segments: [for (final k in kCurs) ButtonSegment(value: k, label: Text(curName(k)))],
            selected: {cur},
            onSelectionChanged: c == null ? (v) => setState(() => cur = v.first) : null,
          ),
          Text(c != null ? 'لا يمكن تغيير عملة الحساب بعد إنشائه.' : 'يُنصح بالدولار: تبقى الديون ثابتة مهما تغيّر سعر الصرف، وتُخرَج الفواتير بالليرة عند الحاجة.', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
          TextFormField(
            controller: open,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: const InputDecoration(labelText: 'الرصيد الافتتاحي (مثال: -3000 = عليه دين، 3000 = له)', border: OutlineInputBorder()),
            validator: (v) => (v == null || v.trim().isEmpty || pnum(v) != null) ? null : 'أدخل رقماً',
          ),
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () async {
              if (!key.currentState!.validate()) return;
              await DB.save('customers', {
                'id': c?['id'],
                'name': name.text.trim(),
                'phone': phone.text.trim(),
                'address': addr.text.trim(),
                'opening_balance': pnum(open.text) ?? 0,
                'currency': cur,
              });
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('حفظ'),
          ),
        ]),
      ),
    );
  }
}

class CustomerDetail extends StatefulWidget {
  final int id;
  const CustomerDetail({super.key, required this.id});
  @override
  State<CustomerDetail> createState() => _CD();
}

class _CD extends State<CustomerDetail> {
  Row_? c;
  List<Row_> st = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final a = await DB.customer(widget.id);
    final b = await DB.statement(widget.id);
    if (mounted) setState(() {
      c = a;
      st = b;
    });
  }

  Future<void> addPayment() async {
    final amount = TextEditingController();
    final note = TextEditingController();
    final acct = str(c!['currency']);
    var method = kMethods.first;
    var pcur = acct;
    var date = DateTime.now();
    final rateCtl = TextEditingController(text: numStr(await DB.rate()));
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final a = pnum(amount.text) ?? 0;
          final r = pnum(rateCtl.text) ?? 1;
          return AlertDialog(
            title: const Text('تسجيل دفعة'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SegmentedButton<String>(
                  segments: [for (final k in kCurs) ButtonSegment(value: k, label: Text('دفع بال${curName(k)}'))],
                  selected: {pcur},
                  onSelectionChanged: (v) => set(() => pcur = v.first),
                ),
                TextField(controller: amount, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'المبلغ (${curSym(pcur)})'), onChanged: (_) => set(() {})),
                if (pcur != acct) ...[
                  TextField(controller: rateCtl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر الصرف: 1 دولار = ؟ ليرة'), onChanged: (_) => set(() {})),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('يُضاف لحساب الزبون: ${moneyC(rnd(conv(a, pcur, acct, r), acct), acct)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
                DropdownButtonFormField<String>(
                  value: method,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: [for (final m in kMethods) DropdownMenuItem(value: m, child: Text(m))],
                  onChanged: (v) => set(() => method = v!),
                ),
                TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظات')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today),
                  label: Text('${date.year}/${date.month}/${date.day}'),
                  onPressed: () async {
                    final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime(2100));
                    if (d != null) {
                      final n = DateTime.now();
                      set(() => date = DateTime(d.year, d.month, d.day, n.hour, n.minute));
                    }
                  },
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
            ],
          );
        },
      ),
    );
    final a = pnum(amount.text);
    final r = pnum(rateCtl.text) ?? 1;
    if (ok == true && a != null && a > 0) {
      if (pcur != acct && r <= 1) {
        if (mounted) toast(context, 'حدّد سعر الصرف أولاً');
        return;
      }
      await DB.addPayment(widget.id, a, pcur, r, method, note.text.trim(), date);
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (c == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final b = dbl(c!['balance']);
    return Scaffold(
      appBar: AppBar(title: Text(str(c!['name'])), actions: [
        IconButton(icon: const Icon(Icons.print), tooltip: 'طباعة كشف الحساب', onPressed: () => PdfService.run(context, () => PdfService.statement(widget.id), 'كشف_حساب_${safeName(str(c!['name']))}', print: true)),
        IconButton(icon: const Icon(Icons.currency_exchange), tooltip: 'كشف الحساب بالليرة', onPressed: () => exportSyp(context, (r) => PdfService.statement(widget.id, sypRate: r), 'كشف_حساب_${safeName(str(c!['name']))}_بالليرة')),
        IconButton(icon: const Icon(Icons.share), tooltip: 'مشاركة كشف الحساب', onPressed: () => PdfService.run(context, () => PdfService.statement(widget.id), 'كشف_حساب_${safeName(str(c!['name']))}', print: false)),
        IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () async {
              final r = await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerForm(customer: c)));
              if (r == 'deleted' && context.mounted) {
                Navigator.pop(context);
              } else {
                load();
              }
            }),
      ]),
      body: Column(children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              const Text('الرصيد الحالي'),
              Text(moneyS(b, c!['currency']), style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: balColor(b))),
              Text(b < 0 ? 'عليه دين (مطلوب منه)' : (b > 0 ? 'له رصيد عندنا' : 'الحساب مسدّد')),
              if (str(c!['phone']).isNotEmpty) Text('📞 ${c!['phone']}'),
              if (str(c!['address']).isNotEmpty) Text(str(c!['address'])),
            ]),
          ),
        ),
        Row(children: [
          const SizedBox(width: 12),
          Expanded(child: FilledButton.icon(icon: const Icon(Icons.payments), label: const Text('تسجيل دفعة'), onPressed: addPayment)),
          const SizedBox(width: 8),
          Expanded(
              child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.receipt),
                  label: const Text('فاتورة جديدة'),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => NewInvoice(customerId: widget.id)));
                    load();
                  })),
          const SizedBox(width: 12),
        ]),
        const Padding(padding: EdgeInsets.all(8), child: Text('كشف الحساب (اضغط مطولاً على دفعة لحذفها)', style: TextStyle(fontWeight: FontWeight.bold))),
        Expanded(
          child: ListView.separated(
            itemCount: st.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = st[i];
              final debit = dbl(r['debit']), credit = dbl(r['credit']);
              return ListTile(
                dense: true,
                title: Text(str(r['desc'])),
                subtitle: Text([if (r['date'] != '') fmtDate(r['date']), if (str(r['orig']).isNotEmpty) str(r['orig'])].join('\n')),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (debit > 0) Text('\u2066-${moneyC(debit, c!['currency'])}\u2069', style: TextStyle(color: Colors.red.shade700)),
                  if (credit > 0) Text('+${moneyC(credit, c!['currency'])}', style: TextStyle(color: Colors.green.shade700)),
                  Text('الرصيد: ${moneyS(r['balance'], c!['currency'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ]),
                onTap: (r['type'] == 'invoice' || r['type'] == 'purchase')
                    ? () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => r['type'] == 'invoice' ? InvoiceDetail(id: toI(r['ref'])) : PurchaseDetail(id: toI(r['ref']))));
                        load();
                      }
                    : null,
                onLongPress: r['type'] == 'payment'
                    ? () async {
                        if (await confirm(context, 'حذف هذه الدفعة؟')) {
                          await DB.deletePayment(toI(r['ref']));
                          load();
                        }
                      }
                    : null,
              );
            },
          ),
        ),
      ]),
    );
  }
}
