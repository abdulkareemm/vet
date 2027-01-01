import 'package:flutter/material.dart';
import '../db.dart';
import '../util.dart';
import 'import_items.dart';

class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key});
  @override
  State<ItemsScreen> createState() => _S();
}

class _S extends State<ItemsScreen> {
  String q = '';
  String? cat;
  List<Row_> items = [];
  List<String> cats = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await DB.products(q: q, cat: cat);
    final c = await DB.categories();
    if (mounted) setState(() {
      items = r;
      cats = c;
      if (cat != null && !c.contains(cat)) cat = null;
    });
  }

  Future<void> edit(Row_? p) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ProductForm(product: p)));
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المواد'), actions: [
          IconButton(
            icon: const Icon(Icons.upload_file),
            tooltip: 'استيراد من Excel',
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportItems()));
              load();
            },
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => edit(null), icon: const Icon(Icons.add), label: const Text('مادة جديدة')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث عن مادة...', border: OutlineInputBorder()),
              onChanged: (v) {
                q = v;
                load();
              },
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
              for (final c in <String?>[null, ...cats])
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: ChoiceChip(
                    label: Text(c ?? 'الكل'),
                    selected: cat == c,
                    onSelected: (_) {
                      cat = c;
                      load();
                    },
                  ),
                ),
            ]),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('لا توجد مواد'))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final p = items[i];
                      final ipc = toI(p['items_per_carton']);
                      final stock = toI(p['stock_pieces']);
                      final pk = str(p['pack_unit']);
                      final low = toI(p['min_stock']) > 0 && stock <= toI(p['min_stock']);
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: ListTile(
                          onTap: () => edit(p),
                          title: Text(str(p['name']), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('${str(p['category'])}\nقطعة: ${moneyC(p['unit_price'], p['currency'])}  |  $pk ($ipc): ${moneyC(p['carton_price'], p['currency'])}'),
                          isThreeLine: true,
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(stockLabel(stock, ipc, pk), style: TextStyle(color: low ? Colors.red : null, fontWeight: FontWeight.bold)),
                            if (low) const Text('مخزون منخفض', style: TextStyle(color: Colors.red, fontSize: 11)),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      );
}

class ProductForm extends StatefulWidget {
  final Row_? product;
  const ProductForm({super.key, this.product});
  @override
  State<ProductForm> createState() => _PF();
}

class _PF extends State<ProductForm> {
  final key = GlobalKey<FormState>();
  late final name = TextEditingController(text: str(widget.product?['name']));
  late final category = TextEditingController(text: widget.product == null ? '' : str(widget.product!['category']));
  late final unit = TextEditingController(text: widget.product == null ? '' : numStr0(dbl(widget.product!['unit_price'])));
  late final carton = TextEditingController(text: widget.product == null ? '' : numStr0(dbl(widget.product!['carton_price'])));
  late final ipc = TextEditingController(text: widget.product == null ? '' : '${toI(widget.product!['items_per_carton'])}');
  late final stock = TextEditingController(text: widget.product == null ? '' : numStr0(toI(widget.product!['stock_pieces']).toDouble()));
  late final minS = TextEditingController(text: widget.product == null ? '' : numStr0(toI(widget.product!['min_stock']).toDouble()));
  late final cost = TextEditingController(text: widget.product == null ? '' : numStr0(dbl(widget.product!['cost_price'])));
  late String cur = (widget.product == null || str(widget.product!['currency']).isEmpty) ? 'USD' : str(widget.product!['currency']);
  late String pack = (widget.product == null || str(widget.product!['pack_unit']).isEmpty) ? 'كرتونة' : str(widget.product!['pack_unit']);
  List<String> cats = [];
  bool auto = true;
  bool stockByCarton = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      auto = (dbl(p['unit_price']) * toI(p['items_per_carton']) - dbl(p['carton_price'])).abs() < 0.001;
    }
    DB.categories().then((c) {
      if (mounted) setState(() => cats = {...kCats, ...c}.toList());
    });
  }

  void recalc() {
    if (!auto) return;
    final u = pnum(unit.text) ?? 0;
    final n = (pnum(ipc.text) ?? 1).toInt();
    carton.text = numStr(u * n);
  }

  Future<void> submit() async {
    if (!key.currentState!.validate()) return;
    final n = (pnum(ipc.text) ?? 1).toInt();
    final s = (pnum(stock.text) ?? 0).toInt();
    await DB.save('products', {
      'id': widget.product?['id'],
      'name': name.text.trim(),
      'category': category.text.trim().isEmpty ? 'أخرى' : category.text.trim(),
      'currency': cur,
      'pack_unit': pack,
      'unit_price': pnum(unit.text) ?? 0,
      'carton_price': pnum(carton.text) ?? 0,
      'items_per_carton': n,
      'stock_pieces': stockByCarton ? s * n : s,
      'min_stock': (pnum(minS.text) ?? 0).toInt(),
      'cost_price': pnum(cost.text) ?? 0,
    });
    if (mounted) Navigator.pop(context);
  }

  String? req(String? v) => (v == null || v.trim().isEmpty) ? 'مطلوب' : null;
  String? numReq(String? v) => pnum(v ?? '') == null ? 'أدخل رقماً صحيحاً' : null;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? 'مادة جديدة' : 'تعديل مادة'), actions: [
        if (p != null)
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, 'حذف هذه المادة؟ (الفواتير القديمة تبقى محفوظة)')) {
                  await DB.deleteProduct(toI(p['id']));
                  if (context.mounted) Navigator.pop(context);
                }
              }),
      ]),
      body: Form(
        key: key,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: name, decoration: const InputDecoration(labelText: 'اسم المادة', border: OutlineInputBorder()), validator: req),
          const SizedBox(height: 12),
          TextFormField(controller: category, decoration: const InputDecoration(labelText: 'التصنيف (اكتب أو اختر)', border: OutlineInputBorder())),
          Wrap(spacing: 6, children: [
            for (final c in cats) ActionChip(label: Text(c), onPressed: () => setState(() => category.text = c)),
          ]),
          const SizedBox(height: 12),
          const Text('عملة تسعير المادة'),
          SegmentedButton<String>(
            segments: [for (final k in kCurs) ButtonSegment(value: k, label: Text(curName(k)))],
            selected: {cur},
            onSelectionChanged: (v) => setState(() => cur = v.first),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: kPacks.contains(pack) ? pack : kPacks.first,
            decoration: const InputDecoration(labelText: 'نوع العبوة الكبيرة', border: OutlineInputBorder()),
            items: [for (final k in kPacks) DropdownMenuItem(value: k, child: Text(k))],
            onChanged: (v) => setState(() => pack = v!),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: ipc,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'عدد القطع داخل ال$pack', hintText: 'اتركه فارغاً إذا تُباع بالقطعة فقط', border: const OutlineInputBorder()),
            validator: (v) => (v == null || v.trim().isEmpty) ? null : ((pnum(v) ?? 0) < 1 ? 'أدخل رقماً ≥ 1' : null),
            onChanged: (_) => setState(recalc),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: unit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'سعر القطعة', border: OutlineInputBorder()),
            validator: optNum,
            onChanged: (_) => setState(recalc),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('حساب سعر ال$pack تلقائياً (سعر القطعة × العدد)'),
            value: auto,
            onChanged: (v) => setState(() {
              auto = v;
              recalc();
            }),
          ),
          TextFormField(
            controller: carton,
            enabled: !auto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'سعر ال$pack', border: const OutlineInputBorder()),
            validator: optNum,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: cost,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'سعر التكلفة للقطعة بالدولار (يُحدَّث تلقائياً عند الشراء)', border: OutlineInputBorder()),
            validator: optNum,
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: stock,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'الكمية في المخزون', border: OutlineInputBorder()),
                validator: optNum,
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<bool>(
              segments: [const ButtonSegment(value: false, label: Text('قطعة')), ButtonSegment(value: true, label: Text(pack))],
              selected: {stockByCarton},
              onSelectionChanged: (s) => setState(() => stockByCarton = s.first),
            ),
          ]),
          if (p != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('الحقل أعلاه يستبدل الكمية الحالية بالقيمة الجديدة.', style: TextStyle(color: Colors.grey.shade600, fontSize: 12))),
          const SizedBox(height: 12),
          TextFormField(
            controller: minS,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'حد التنبيه (بالقطع) - 0 لتعطيله', border: OutlineInputBorder()),
            validator: optNum,
          ),
          const SizedBox(height: 20),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: submit, child: const Text('حفظ')),
        ]),
      ),
    );
  }
}
