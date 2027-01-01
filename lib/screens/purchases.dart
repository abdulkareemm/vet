import 'package:flutter/material.dart';
import '../db.dart';
import '../pdf_service.dart';
import '../util.dart';
import 'invoices.dart';

// ---------------- قائمة المشتريات ----------------
class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});
  @override
  State<PurchasesScreen> createState() => _PS();
}

class _PS extends State<PurchasesScreen> {
  String q = '';
  List<Row_> list = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await DB.purchases(q: q);
    if (mounted) setState(() => list = r);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المشتريات من الموردين')),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('شراء جديد'),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const NewPurchase()));
            load();
          },
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث باسم المورد أو رقم الفاتورة...', border: OutlineInputBorder()),
              onChanged: (v) {
                q = v;
                load();
              },
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('لا توجد فواتير شراء'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final e = list[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                        child: ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.local_shipping_outlined)),
                          title: Text('شراء ${invNo(e['number'])} - ${str(e['party_name'])}'),
                          subtitle: Text(fmtDate(e['date'])),
                          trailing: Text(moneyC(e['total'], 'USD'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => PurchaseDetail(id: toI(e['id']))));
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

// ---------------- تفاصيل فاتورة شراء ----------------
class PurchaseDetail extends StatefulWidget {
  final int id;
  const PurchaseDetail({super.key, required this.id});
  @override
  State<PurchaseDetail> createState() => _PD();
}

class _PD extends State<PurchaseDetail> {
  Map<String, Object?>? d;

  @override
  void initState() {
    super.initState();
    DB.purchaseFull(widget.id).then((v) => mounted ? setState(() => d = v) : null);
  }

  @override
  Widget build(BuildContext context) {
    if (d == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final p = d!['purchase'] as Row_;
    final party = d!['party'] as Row_;
    final items = (d!['items'] as List).cast<Row_>();
    final name = 'فاتورة_شراء_${invNo(p['number'])}_${safeName(str(party['name']))}';
    return Scaffold(
      appBar: AppBar(title: Text('فاتورة شراء ${invNo(p['number'])}'), actions: [
        IconButton(icon: const Icon(Icons.print), tooltip: 'طباعة', onPressed: () => PdfService.run(context, () => PdfService.purchase(widget.id), name, print: true)),
        IconButton(icon: const Icon(Icons.share), tooltip: 'مشاركة / حفظ PDF', onPressed: () => PdfService.run(context, () => PdfService.purchase(widget.id), name, print: false)),
        IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (await confirm(context, 'حذف فاتورة الشراء؟ ستُخصم الكميات من المخزون ويُعدَّل حساب المورد.')) {
                await DB.deletePurchase(widget.id);
                if (context.mounted) Navigator.pop(context);
              }
            }),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(leading: const Icon(Icons.person), title: Text(str(party['name'])), subtitle: Text(fmtDate(p['date']))),
        const Divider(),
        for (final it in items)
          ListTile(
            title: Text(str(it['product_name'])),
            subtitle: Text('${lineLabel(it)}\nالتكلفة: ${moneyC(it['unit_cost'], 'USD')} ${it['input_unit'] == 'carton' ? 'لل${str(it['pack_unit'])}' : 'للقطعة'}'),
            isThreeLine: true,
            trailing: Text(moneyC(it['line_total'], 'USD'), style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        const Divider(),
        ListTile(title: const Text('إجمالي الشراء', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), trailing: Text(moneyC(p['total'], 'USD'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
        if (str(p['note']).isNotEmpty) ListTile(title: Text('ملاحظات: ${p['note']}')),
      ]),
    );
  }
}

// ---------------- اختيار مادة أو إنشاء مادة جديدة ----------------
Future<Row_?> pickProductOrNew(BuildContext context) => showModalBottomSheet<Row_>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ProdOrNew(),
    );

class _ProdOrNew extends StatefulWidget {
  const _ProdOrNew();
  @override
  State<_ProdOrNew> createState() => _PON();
}

class _PON extends State<_ProdOrNew> {
  List<Row_> list = [];
  @override
  void initState() {
    super.initState();
    search('');
  }

  Future<void> search(String q) async {
    final r = await DB.products(q: q);
    if (mounted) setState(() => list = r);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * .8,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('مادة جديدة (غير موجودة عندي)'),
                onPressed: () => Navigator.pop(context, {'__new': true}),
              ),
            ),
            Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'أو ابحث عن مادة موجودة...', border: OutlineInputBorder()), onChanged: search)),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(
                  title: Text(str(list[i]['name'])),
                  subtitle: Text('المتوفر: ${stockLabel(toI(list[i]['stock_pieces']), toI(list[i]['items_per_carton']), list[i]['pack_unit'])}'),
                  onTap: () => Navigator.pop(context, list[i]),
                ),
              ),
            ),
          ]),
        ),
      );
}

// ---------------- إنشاء مادة جديدة أثناء الشراء ----------------
class NewProductDialog extends StatefulWidget {
  const NewProductDialog({super.key});
  @override
  State<NewProductDialog> createState() => _NPD();
}

class _NPD extends State<NewProductDialog> {
  final name = TextEditingController(), category = TextEditingController(), ipc = TextEditingController(), price = TextEditingController();
  String pack = 'كرتونة';
  List<String> cats = [];
  String? err;

  @override
  void initState() {
    super.initState();
    DB.categories().then((c) {
      if (mounted) setState(() => cats = {...kCats, ...c}.toList());
    });
  }

  Future<void> add() async {
    final n = name.text.trim();
    if (n.isEmpty) return setState(() => err = 'اكتب اسم المادة');
    final d = await DB.db;
    final ex = await d.query('products', where: 'LOWER(name)=?', whereArgs: [n.toLowerCase()]);
    if (ex.isNotEmpty) {
      if (mounted) Navigator.pop(context, ex.first); // موجودة مسبقاً: نستعملها بدل التكرار
      return;
    }
    final k = (pnum(ipc.text) ?? 1).toInt();
    final sp = pnum(price.text) ?? 0;
    final id = await DB.save('products', {
      'name': n,
      'category': category.text.trim().isEmpty ? 'أخرى' : category.text.trim(),
      'currency': 'USD',
      'pack_unit': pack,
      'unit_price': sp,
      'carton_price': sp * (k < 1 ? 1 : k),
      'items_per_carton': k < 1 ? 1 : k,
      'stock_pieces': 0,
      'min_stock': 0,
      'cost_price': 0,
    });
    final p = await DB.product(id);
    if (mounted) Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('مادة جديدة'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('تُضاف تلقائياً إلى مواد المستودع.', style: TextStyle(fontSize: 12)),
            TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: 'اسم المادة', errorText: err)),
            TextField(controller: category, decoration: const InputDecoration(labelText: 'التصنيف')),
            Wrap(spacing: 6, children: [for (final c in cats) ActionChip(label: Text(c), onPressed: () => setState(() => category.text = c))]),
            DropdownButtonFormField<String>(
              value: pack,
              decoration: const InputDecoration(labelText: 'نوع العبوة الكبيرة'),
              items: [for (final k in kPacks) DropdownMenuItem(value: k, child: Text(k))],
              onChanged: (v) => setState(() => pack = v!),
            ),
            TextField(controller: ipc, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'عدد القطع داخل ال$pack', hintText: 'اتركه فارغاً إن كانت تُباع بالقطعة')),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر بيع القطعة بالدولار (اختياري)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: add, child: const Text('إضافة')),
        ],
      );
}

// ---------------- بند شراء: كمية + سعر تكلفة ----------------
class PurchaseItemDialog extends StatefulWidget {
  final Row_ p;
  const PurchaseItemDialog({super.key, required this.p});
  @override
  State<PurchaseItemDialog> createState() => _PID();
}

class _PID extends State<PurchaseItemDialog> {
  bool carton = false;
  final qty = TextEditingController();
  late final TextEditingController cost = TextEditingController(text: numStr0(dbl(widget.p['cost_price'])));

  int get ipc => toI(widget.p['items_per_carton']) < 1 ? 1 : toI(widget.p['items_per_carton']);
  String get pack => str(widget.p['pack_unit']).isEmpty ? 'كرتونة' : str(widget.p['pack_unit']);
  int get q => (pnum(qty.text) ?? 0).toInt();
  double get c => pnum(cost.text) ?? 0;
  int get pieces => carton ? q * ipc : q;
  double get perPiece => carton ? c / ipc : c;

  @override
  Widget build(BuildContext context) {
    final stock = toI(widget.p['stock_pieces']);
    return AlertDialog(
      title: Text(str(widget.p['name'])),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('المخزون الحالي: ${stockLabel(stock, ipc, pack)}'),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: [const ButtonSegment(value: false, label: Text('قطعة')), ButtonSegment(value: true, label: Text(pack))],
            selected: {carton},
            onSelectionChanged: (s) => setState(() {
              carton = s.first;
              final base = dbl(widget.p['cost_price']);
              cost.text = base > 0 ? numStr(rnd(base * (carton ? ipc : 1), 'USD')) : '';
            }),
          ),
          TextField(controller: qty, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: carton ? 'عدد ال$pack' : 'عدد القطع'), onChanged: (_) => setState(() {})),
          TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'سعر الشراء بالدولار (لل${carton ? pack : 'قطعة'})'), onChanged: (_) => setState(() {})),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(carton ? '$q $pack × $ipc قطعة = $pieces قطعة' : '$pieces قطعة'),
              if (carton && c > 0) Text('تكلفة القطعة: ${moneyC(rnd(perPiece, 'USD'), 'USD')}'),
              Text('الإجمالي: ${moneyC(q * c, 'USD')}', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('المخزون بعد الشراء: ${stockLabel(stock + pieces, ipc, pack)}', style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: q <= 0
              ? null
              : () => Navigator.pop<Row_>(context, {
                    'product_id': widget.p['id'],
                    'product_name': widget.p['name'],
                    'input_unit': carton ? 'carton' : 'piece',
                    'qty': q,
                    'items_per_carton': ipc,
                    'total_pieces': pieces,
                    'unit_cost': c,
                    'line_total': q * c,
                    'pack_unit': pack,
                  }),
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}

// ---------------- شراء جديد ----------------
class NewPurchase extends StatefulWidget {
  const NewPurchase({super.key});
  @override
  State<NewPurchase> createState() => _NP();
}

class _NP extends State<NewPurchase> {
  Row_? party;
  final items = <Row_>[];
  final note = TextEditingController();
  double rate = 1;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    DB.rate().then((r) => mounted ? setState(() => rate = r) : null);
  }

  String get acct => party == null ? 'USD' : str(party!['currency']);
  double get total => items.fold(0.0, (s, e) => s + dbl(e['line_total']));

  Future<void> pickParty() async {
    final c = await pickFrom(context, 'ابحث عن بائع (مورد أو زبون)...', (q) => DB.customers(q: q), (c) => 'الرصيد: ${moneyS(c['balance'], c['currency'])}');
    if (c != null) setState(() => party = c);
  }

  Future<void> newParty() async {
    final n = TextEditingController(), ph = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مورد جديد'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: n, autofocus: true, decoration: const InputDecoration(labelText: 'الاسم')),
          TextField(controller: ph, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'الهاتف (اختياري)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إضافة')),
        ],
      ),
    );
    if (ok != true || n.text.trim().isEmpty) return;
    final id = await DB.save('customers', {'name': n.text.trim(), 'phone': ph.text.trim(), 'address': '', 'opening_balance': 0, 'currency': 'USD'});
    final c = await DB.customer(id);
    if (mounted) setState(() => party = c);
  }

  Future<void> addItem() async {
    var p = await pickProductOrNew(context);
    if (p == null || !mounted) return;
    if (p['__new'] == true) {
      p = await showDialog<Row_>(context: context, builder: (_) => const NewProductDialog());
      if (p == null || !mounted) return;
    }
    final it = await showDialog<Row_>(context: context, builder: (_) => PurchaseItemDialog(p: p!));
    if (it != null) setState(() => items.add(it));
  }

  Future<void> save() async {
    if (party == null) return toast(context, 'اختر البائع أولاً');
    if (items.isEmpty) return toast(context, 'أضف مادة واحدة على الأقل');
    if (acct != 'USD' && rate <= 1) return toast(context, 'حدّد سعر الصرف من الشاشة الرئيسية أولاً (حساب هذا الشخص بالليرة)');
    setState(() => saving = true);
    final id = await DB.savePurchase(toI(party!['id']), note.text.trim(), rate, items);
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PurchaseDetail(id: id)));
  }

  @override
  Widget build(BuildContext context) {
    final prev = party == null ? 0.0 : dbl(party!['balance']);
    final inAcct = rnd(conv(total, 'USD', acct, rate), acct);
    final after = prev + inAcct;
    return Scaffold(
      appBar: AppBar(title: const Text('فاتورة شراء جديدة')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('إجمالي الشراء'), Text(moneyC(total, 'USD'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))]),
            if (party != null) ...[
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('رصيد حسابه الآن'), Text(moneyS(prev, acct))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('رصيد حسابه بعد الشراء'), Text(moneyS(after, acct), style: TextStyle(fontWeight: FontWeight.bold, color: balColor(after)))]),
            ],
            const SizedBox(height: 8),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: saving ? null : save, child: const Text('حفظ فاتورة الشراء')),
          ]),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(party == null ? 'اختر البائع (مورد أو زبون موجود)' : str(party!['name'])),
            subtitle: party == null ? null : Text('الرصيد الحالي: ${moneyS(party!['balance'], party!['currency'])}'),
            trailing: const Icon(Icons.arrow_drop_down),
            onTap: pickParty,
          ),
        ),
        Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: newParty, icon: const Icon(Icons.person_add_alt), label: const Text('مورد جديد'))),
        Text('قيمة الشراء تُضاف إلى حساب البائع: إن كان مديناً لك تُخصم من دينه، وإلا تصير ديناً له عليك.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        const SizedBox(height: 8),
        OutlinedButton.icon(icon: const Icon(Icons.add_shopping_cart), label: const Text('إضافة مادة'), onPressed: addItem),
        for (var i = 0; i < items.length; i++)
          Card(
            child: ListTile(
              title: Text(str(items[i]['product_name'])),
              subtitle: Text('${lineLabel(items[i])}\n${moneyC(items[i]['unit_cost'], 'USD')} × ${items[i]['qty']}'),
              isThreeLine: true,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(moneyC(items[i]['line_total'], 'USD'), style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => items.removeAt(i))),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)', border: OutlineInputBorder())),
      ]),
    );
  }
}
