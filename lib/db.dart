import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'util.dart';

class ReportData {
  double sales = 0, payments = 0;
  int invoices = 0;
  List<(String, double)> topQty = [], topValue = [], buyers = [], payers = [], debtors = [], monthly = [];
}

class DB {
  static Database? _db;
  static Future<String> get path async => p.join(await getDatabasesPath(), 'vet_warehouse.db');
  static Future<Database> get db async => _db ??= await _open();

  static Future<Database> _open() async {
    return openDatabase(
      await path,
      version: 5,
      onCreate: (d, v) async {
        await d.execute('''CREATE TABLE products(
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT,
          unit_price REAL NOT NULL DEFAULT 0, carton_price REAL NOT NULL DEFAULT 0,
          items_per_carton INTEGER NOT NULL DEFAULT 1, stock_pieces INTEGER NOT NULL DEFAULT 0,
          min_stock INTEGER NOT NULL DEFAULT 0, currency TEXT NOT NULL DEFAULT 'USD',
          pack_unit TEXT NOT NULL DEFAULT 'كرتونة')''');
        await d.execute('''CREATE TABLE customers(
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT, address TEXT,
          opening_balance REAL NOT NULL DEFAULT 0, currency TEXT NOT NULL DEFAULT 'USD')''');
        await d.execute('''CREATE TABLE invoices(
          id INTEGER PRIMARY KEY AUTOINCREMENT, number INTEGER NOT NULL, customer_id INTEGER NOT NULL,
          date TEXT NOT NULL, total REAL NOT NULL, note TEXT,
          currency TEXT NOT NULL DEFAULT 'USD', rate REAL NOT NULL DEFAULT 1, edited_at TEXT, sent_at TEXT)''');
        await d.execute('''CREATE TABLE invoice_items(
          id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_id INTEGER NOT NULL, product_id INTEGER,
          product_name TEXT, input_unit TEXT, qty INTEGER, items_per_carton INTEGER,
          total_pieces INTEGER, unit_price REAL, line_total REAL,
          pack_unit TEXT NOT NULL DEFAULT 'كرتونة', usd_price REAL)''');
        await d.execute('''CREATE TABLE payments(
          id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER NOT NULL, date TEXT NOT NULL,
          amount REAL NOT NULL, method TEXT, note TEXT,
          currency TEXT NOT NULL DEFAULT 'USD', rate REAL NOT NULL DEFAULT 1, sent_at TEXT)''');
        await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
      },
      onUpgrade: (d, old, v) async {
        if (old < 2) {
          await d.execute("ALTER TABLE products ADD COLUMN currency TEXT NOT NULL DEFAULT 'USD'");
          await d.execute("ALTER TABLE customers ADD COLUMN currency TEXT NOT NULL DEFAULT 'USD'");
          await d.execute("ALTER TABLE invoices ADD COLUMN currency TEXT NOT NULL DEFAULT 'USD'");
          await d.execute('ALTER TABLE invoices ADD COLUMN rate REAL NOT NULL DEFAULT 1');
          await d.execute('ALTER TABLE invoices ADD COLUMN edited_at TEXT');
          await d.execute("ALTER TABLE payments ADD COLUMN currency TEXT NOT NULL DEFAULT 'USD'");
          await d.execute('ALTER TABLE payments ADD COLUMN rate REAL NOT NULL DEFAULT 1');
        }
        if (old < 3) {
          await d.execute("ALTER TABLE products ADD COLUMN pack_unit TEXT NOT NULL DEFAULT 'كرتونة'");
          await d.execute("ALTER TABLE invoice_items ADD COLUMN pack_unit TEXT NOT NULL DEFAULT 'كرتونة'");
          // تغيير اتجاه الرصيد: السالب = عليه دين
          await d.execute('UPDATE customers SET opening_balance = -opening_balance');
        }
        if (old < 5) {
          // علامة "أُرسلت للمحاسب". السجلات الموجودة تُعتبر مُرسلة حتى لا تدخل في أول تقرير
          await d.execute('ALTER TABLE invoices ADD COLUMN sent_at TEXT');
          await d.execute('ALTER TABLE payments ADD COLUMN sent_at TEXT');
          await d.execute('UPDATE invoices SET sent_at = date');
          await d.execute('UPDATE payments SET sent_at = date');
        }
        if (old < 4) {
          // سعر الإدخال بالدولار لكل بند (يُستنتج للفواتير القديمة من سعرها وسعر صرفها)
          await d.execute('ALTER TABLE invoice_items ADD COLUMN usd_price REAL');
          await d.execute('''UPDATE invoice_items SET usd_price = (
            SELECT CASE WHEN i.currency='USD' OR i.rate <= 0 THEN invoice_items.unit_price
                        ELSE invoice_items.unit_price / i.rate END
            FROM invoices i WHERE i.id = invoice_items.invoice_id)''');
        }
      },
    );
  }

  static Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  // ---------- عام ----------
  static Future<int> save(String table, Row_ m) async {
    final d = await db;
    final data = Map<String, Object?>.from(m);
    final id = data.remove('id');
    if (id == null) return d.insert(table, data);
    await d.update(table, data, where: 'id=?', whereArgs: [id]);
    return id as int;
  }

  // ---------- سعر الصرف ----------
  static Future<double> rate() async => double.tryParse((await settings())['rate'] ?? '') ?? 1;

  static Future<void> setRate(double r) async {
    await setSetting('rate', r.toString());
    await setSetting('rate_date', DateTime.now().toIso8601String());
  }

  // ---------- المواد ----------
  static Future<List<Row_>> products({String q = '', String? cat}) async {
    final d = await db;
    final w = <String>[];
    final a = <Object?>[];
    if (q.isNotEmpty) {
      w.add('name LIKE ?');
      a.add('%$q%');
    }
    if (cat != null) {
      w.add('category = ?');
      a.add(cat);
    }
    return d.query('products', where: w.isEmpty ? null : w.join(' AND '), whereArgs: a, orderBy: 'name');
  }

  static Future<List<String>> categories() async {
    final r = await (await db).rawQuery("SELECT DISTINCT category FROM products WHERE category IS NOT NULL AND category != '' ORDER BY category");
    return [for (final e in r) str(e['category'])];
  }

  static Future<Row_?> product(int id) async {
    final r = await (await db).query('products', where: 'id=?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  /// استيراد مواد: يطابق بالاسم؛ إن وُجدت المادة يحدّث الحقول المرسلة فقط (إن كان update=true) وإلا يتخطاها
  static Future<(int, int, int)> importProducts(List<Row_> rows, {required bool update}) async {
    final d = await db;
    var added = 0, updated = 0, skipped = 0;
    await d.transaction((t) async {
      for (final r in rows) {
        final ex = await t.query('products', columns: ['id'], where: 'LOWER(name)=?', whereArgs: [str(r['name']).toLowerCase()]);
        if (ex.isEmpty) {
          await t.insert('products', {
            'unit_price': 0,
            'carton_price': 0,
            'items_per_carton': 1,
            'stock_pieces': 0,
            'min_stock': 0,
            'currency': 'USD',
            'category': 'أخرى',
            'pack_unit': 'كرتونة',
            ...r,
          });
          added++;
        } else if (update) {
          await t.update('products', r, where: 'id=?', whereArgs: [ex.first['id']]);
          updated++;
        } else {
          skipped++;
        }
      }
    });
    return (added, updated, skipped);
  }

  static Future<void> deleteProduct(int id) async =>
      (await db).delete('products', where: 'id=?', whereArgs: [id]);

  static Future<List<Row_>> lowStock() async => (await db).query('products',
      where: 'min_stock > 0 AND stock_pieces <= min_stock', orderBy: 'stock_pieces');

  // ---------- الزبائن ----------
  /// الرصيد بعملة حساب الزبون: الافتتاحي + الفواتير - الدفعات (كل حركة محوّلة بسعر صرفها وقت إصدارها)
  static Future<List<Row_>> customers({String q = ''}) async {
    final d = await db;
    final cs = await d.query('customers', where: 'name LIKE ? OR phone LIKE ?', whereArgs: ['%$q%', '%$q%'], orderBy: 'name');
    final inv = await d.rawQuery('SELECT customer_id, total, currency, rate FROM invoices');
    final pay = await d.rawQuery('SELECT customer_id, amount, currency, rate FROM payments');
    final bal = {for (final c in cs) toI(c['id']): dbl(c['opening_balance'])};
    final cur = {for (final c in cs) toI(c['id']): str(c['currency'])};
    for (final i in inv) {
      final id = toI(i['customer_id']);
      if (!bal.containsKey(id)) continue;
      bal[id] = bal[id]! - conv(dbl(i['total']), str(i['currency']), cur[id]!, dbl(i['rate']));
    }
    for (final x in pay) {
      final id = toI(x['customer_id']);
      if (!bal.containsKey(id)) continue;
      bal[id] = bal[id]! + conv(dbl(x['amount']), str(x['currency']), cur[id]!, dbl(x['rate']));
    }
    return [for (final c in cs) {...c, 'balance': bal[toI(c['id'])]}];
  }

  static Future<Row_> customer(int id) async {
    final all = await customers();
    return all.firstWhere((c) => toI(c['id']) == id);
  }

  static Future<bool> deleteCustomer(int id) async {
    final d = await db;
    final n = Sqflite.firstIntValue(await d.rawQuery(
            'SELECT (SELECT COUNT(*) FROM invoices WHERE customer_id=?) + (SELECT COUNT(*) FROM payments WHERE customer_id=?)',
            [id, id])) ??
        0;
    if (n > 0) return false;
    await d.delete('customers', where: 'id=?', whereArgs: [id]);
    return true;
  }

  static Future<void> addPayment(int cid, double amount, String currency, double rate, String method, String note, DateTime date) async =>
      (await db).insert('payments', {
        'customer_id': cid,
        'date': date.toIso8601String(),
        'amount': amount,
        'currency': currency,
        'rate': rate,
        'method': method,
        'note': note
      });

  static Future<void> deletePayment(int id) async =>
      (await db).delete('payments', where: 'id=?', whereArgs: [id]);

  /// كشف الحساب بعملة حساب الزبون. أول سطر = الرصيد الافتتاحي
  static Future<List<Row_>> statement(int cid) async {
    final d = await db;
    final c = (await d.query('customers', where: 'id=?', whereArgs: [cid])).first;
    final acct = str(c['currency']);
    final inv = await d.query('invoices', where: 'customer_id=?', whereArgs: [cid]);
    final pay = await d.query('payments', where: 'customer_id=?', whereArgs: [cid]);
    String orig(Row_ r, double amt) {
      final cu = str(r['currency']);
      return cu == acct ? '' : '${moneyC(amt, cu)} (1\$ = ${money(r['rate'])} ل.س)';
    }

    final rows = <Row_>[];
    for (final i in inv) {
      final t = dbl(i['total']);
      rows.add({
        'date': i['date'],
        'type': 'invoice',
        'desc': 'فاتورة رقم ${invNo(i['number'])}${i['edited_at'] == null ? '' : ' (معدّلة)'}',
        'debit': conv(t, str(i['currency']), acct, dbl(i['rate'])),
        'credit': 0.0,
        'orig': orig(i, t),
        'ref': i['id']
      });
    }
    for (final x in pay) {
      final note = str(x['note']).isEmpty ? '' : ' - ${x['note']}';
      final a = dbl(x['amount']);
      rows.add({
        'date': x['date'],
        'type': 'payment',
        'desc': 'دفعة (${x['method']})$note',
        'debit': 0.0,
        'credit': conv(a, str(x['currency']), acct, dbl(x['rate'])),
        'orig': orig(x, a),
        'ref': x['id']
      });
    }
    rows.sort((a, b) {
      final c1 = str(a['date']).compareTo(str(b['date']));
      return c1 != 0 ? c1 : toI(a['ref']).compareTo(toI(b['ref']));
    });
    var run = dbl(c['opening_balance']);
    final out = <Row_>[
      {'date': '', 'type': 'opening', 'desc': 'الرصيد الافتتاحي', 'debit': 0.0, 'credit': 0.0, 'balance': run, 'orig': '', 'ref': 0}
    ];
    for (final r in rows) {
      run += dbl(r['credit']) - dbl(r['debit']);
      r['balance'] = run;
      out.add(r);
    }
    return out;
  }

  // ---------- الفواتير ----------
  static Future<List<Row_>> invoices({String q = '', List<int>? ids}) async {
    final d = await db;
    if (ids != null) {
      return d.rawQuery(
          'SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id=i.customer_id WHERE i.id IN (${ids.join(',')}) ORDER BY i.number');
    }
    return d.rawQuery(
        'SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id=i.customer_id '
        'WHERE c.name LIKE ? OR CAST(i.number AS TEXT) LIKE ? ORDER BY i.id DESC',
        ['%$q%', '%$q%']);
  }

  static Future<Map<String, Object?>> invoiceFull(int id) async {
    final d = await db;
    final inv = (await d.query('invoices', where: 'id=?', whereArgs: [id])).first;
    final cust = (await d.query('customers', where: 'id=?', whereArgs: [inv['customer_id']])).first;
    final items = await d.query('invoice_items', where: 'invoice_id=?', whereArgs: [id], orderBy: 'id');
    return {'invoice': inv, 'customer': cust, 'items': items};
  }

  static Future<void> _writeItems(Transaction t, int id, List<Row_> items) async {
    for (final it in items) {
      await t.insert('invoice_items', {
        'invoice_id': id,
        'product_id': it['product_id'],
        'product_name': it['product_name'],
        'input_unit': it['input_unit'],
        'qty': it['qty'],
        'items_per_carton': it['items_per_carton'],
        'total_pieces': it['total_pieces'],
        'unit_price': it['unit_price'],
        'line_total': it['line_total'],
        'pack_unit': it['pack_unit'] ?? 'كرتونة',
        'usd_price': it['usd_price'],
      });
      await t.rawUpdate('UPDATE products SET stock_pieces = stock_pieces - ? WHERE id=?',
          [toI(it['total_pieces']), it['product_id']]);
    }
  }

  static Future<void> _restoreStock(Transaction t, int id) async {
    final old = await t.query('invoice_items', where: 'invoice_id=?', whereArgs: [id]);
    for (final it in old) {
      await t.rawUpdate('UPDATE products SET stock_pieces = stock_pieces + ? WHERE id=?',
          [toI(it['total_pieces']), it['product_id']]);
    }
  }

  static double _sum(List<Row_> items) => items.fold<double>(0, (s, e) => s + dbl(e['line_total']));

  static Future<int> saveInvoice(int cid, String note, String currency, double rate, List<Row_> items) async {
    final d = await db;
    return d.transaction((t) async {
      final next = (Sqflite.firstIntValue(await t.rawQuery('SELECT MAX(number) FROM invoices')) ?? 0) + 1;
      final id = await t.insert('invoices', {
        'number': next,
        'customer_id': cid,
        'date': DateTime.now().toIso8601String(),
        'total': _sum(items),
        'note': note,
        'currency': currency,
        'rate': rate,
      });
      await _writeItems(t, id, items);
      return id;
    });
  }

  /// تعديل فاتورة صادرة: يُرجع كميات البنود القديمة للمخزون ثم يطبّق الجديدة. الرقم والتاريخ يبقيان.
  static Future<void> updateInvoice(int id, int cid, String note, String currency, double rate, List<Row_> items) async {
    final d = await db;
    await d.transaction((t) async {
      await _restoreStock(t, id);
      await t.delete('invoice_items', where: 'invoice_id=?', whereArgs: [id]);
      await t.update(
          'invoices',
          {
            'customer_id': cid,
            'total': _sum(items),
            'note': note,
            'currency': currency,
            'rate': rate,
            'edited_at': DateTime.now().toIso8601String(),
            'sent_at': null, // الفاتورة المعدّلة تُرسل للمحاسب من جديد
          },
          where: 'id=?',
          whereArgs: [id]);
      await _writeItems(t, id, items);
    });
  }

  static Future<void> deleteInvoice(int id) async {
    final d = await db;
    await d.transaction((t) async {
      await _restoreStock(t, id);
      await t.delete('invoice_items', where: 'invoice_id=?', whereArgs: [id]);
      await t.delete('invoices', where: 'id=?', whereArgs: [id]);
    });
  }

  // ---------- إرسال التقرير اليومي للمحاسب ----------
  static Future<List<Row_>> unsentInvoices() async => (await db).rawQuery(
      'SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id=i.customer_id WHERE i.sent_at IS NULL ORDER BY i.number');

  static Future<List<Row_>> unsentPayments() async => (await db).rawQuery(
      'SELECT p.*, c.name AS customer_name FROM payments p JOIN customers c ON c.id=p.customer_id WHERE p.sent_at IS NULL ORDER BY p.date');

  static Future<void> markSent(List<int> inv, List<int> pay) async {
    final d = await db;
    final now = DateTime.now().toIso8601String();
    if (inv.isNotEmpty) await d.rawUpdate('UPDATE invoices SET sent_at=? WHERE id IN (${inv.join(',')})', [now]);
    if (pay.isNotEmpty) await d.rawUpdate('UPDATE payments SET sent_at=? WHERE id IN (${pay.join(',')})', [now]);
  }

  // ---------- التقارير (كل المبالغ بالدولار) ----------
  static const _months = ['كانون2', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران', 'تموز', 'آب', 'أيلول', 'تشرين1', 'تشرين2', 'كانون1'];

  static Future<ReportData> reports(DateTime? from) async {
    final d = await db;
    final f = from?.toIso8601String();
    final a = f == null ? <Object?>[] : <Object?>[f];
    double usd(Object? amt, Object? cur, Object? rate) => conv(dbl(amt), str(cur), 'USD', dbl(rate));
    List<(String, double)> top(Map<String, double> m, [int n = 8]) {
      final l = [for (final e in m.entries) (e.key, e.value)]..sort((x, y) => y.$2.compareTo(x.$2));
      return l.where((e) => e.$2 > 0).take(n).toList();
    }

    final r = ReportData();
    final inv = await d.rawQuery('SELECT i.total, i.currency, i.rate, c.name AS cname FROM invoices i JOIN customers c ON c.id=i.customer_id ${f == null ? '' : 'WHERE i.date >= ?'}', a);
    final buyers = <String, double>{};
    for (final x in inv) {
      final v = usd(x['total'], x['currency'], x['rate']);
      r.sales += v;
      buyers[str(x['cname'])] = (buyers[str(x['cname'])] ?? 0) + v;
    }
    r.invoices = inv.length;
    r.buyers = top(buyers);

    final its = await d.rawQuery('SELECT it.product_name AS pname, it.total_pieces AS pcs, it.line_total AS lt, i.currency, i.rate FROM invoice_items it JOIN invoices i ON i.id=it.invoice_id ${f == null ? '' : 'WHERE i.date >= ?'}', a);
    final qty = <String, double>{}, val = <String, double>{};
    for (final x in its) {
      final k = str(x['pname']);
      qty[k] = (qty[k] ?? 0) + dbl(x['pcs']);
      val[k] = (val[k] ?? 0) + usd(x['lt'], x['currency'], x['rate']);
    }
    r.topQty = top(qty);
    r.topValue = top(val);

    final pays = await d.rawQuery('SELECT p.amount, p.currency, p.rate, c.name AS cname FROM payments p JOIN customers c ON c.id=p.customer_id ${f == null ? '' : 'WHERE p.date >= ?'}', a);
    final payers = <String, double>{};
    for (final x in pays) {
      final v = usd(x['amount'], x['currency'], x['rate']);
      r.payments += v;
      payers[str(x['cname'])] = (payers[str(x['cname'])] ?? 0) + v;
    }
    r.payers = top(payers);

    final rt = await rate();
    final debts = <String, double>{};
    for (final c in await customers()) {
      final b = dbl(c['balance']);
      if (b < 0) debts[str(c['name'])] = conv(-b, str(c['currency']), 'USD', rt);
    }
    r.debtors = top(debts);

    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 5, 1);
    final byM = <String, double>{};
    for (var m = 0; m < 6; m++) {
      final dt = DateTime(now.year, now.month - 5 + m, 1);
      byM[DateFormat('yyyy-MM').format(dt)] = 0;
    }
    final mi = await d.rawQuery('SELECT date, total, currency, rate FROM invoices WHERE date >= ?', [start.toIso8601String()]);
    for (final x in mi) {
      final k = str(x['date']).substring(0, 7);
      if (byM.containsKey(k)) byM[k] = byM[k]! + usd(x['total'], x['currency'], x['rate']);
    }
    r.monthly = [for (final e in byM.entries) (_months[int.parse(e.key.substring(5)) - 1], e.value)];
    return r;
  }

  // ---------- إحصائيات وإعدادات ----------
  static Future<Map<String, double>> stats() async {
    final d = await db;
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final r = await d.rawQuery('SELECT currency, SUM(total) AS t FROM invoices WHERE date LIKE ? GROUP BY currency', ['$today%']);
    final out = <String, double>{'today_USD': 0, 'today_SYP': 0, 'debt_USD': 0, 'debt_SYP': 0};
    for (final x in r) {
      out['today_${x['currency']}'] = dbl(x['t']);
    }
    for (final c in await customers()) {
      final b = dbl(c['balance']);
      if (b < 0) out['debt_${c['currency']}'] = (out['debt_${c['currency']}'] ?? 0) - b;
    }
    return out;
  }

  static Future<Map<String, String>> settings() async {
    final r = await (await db).query('settings');
    return {for (final e in r) str(e['k']): str(e['v'])};
  }

  static Future<void> setSetting(String k, String v) async =>
      (await db).insert('settings', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
}
