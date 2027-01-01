import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'db.dart';
import 'util.dart';

/// نسخ احتياطي بصيغة JSON (لا يعتمد على نسخ ملف قاعدة البيانات نفسه، فهو أكثر أماناً)
class Backup {
  static const tables = ['products', 'customers', 'invoices', 'invoice_items', 'payments', 'purchases', 'purchase_items', 'settings'];

  static Future<Uint8List> create() async {
    final d = await DB.db;
    final data = <String, Object?>{};
    for (final t in tables) {
      data[t] = await d.query(t);
    }
    final json = jsonEncode({
      'app': 'vet_warehouse',
      'format': 3,
      'sign': 'negative_means_owes',
      'created': DateTime.now().toIso8601String(),
      'tables': data,
    });
    return Uint8List.fromList(utf8.encode(json));
  }

  /// يقبل ملف JSON من هذا التطبيق، أو ملف قاعدة بيانات .db قديم. يرجع ملخصاً نصياً
  static Future<String> restore(Uint8List bytes) async {
    final tablesData = <String, List<Map<String, Object?>>>{};
    var negateOpening = false;

    final isSqlite = bytes.length > 16 && String.fromCharCodes(bytes.sublist(0, 15)) == 'SQLite format 3';
    if (isSqlite) {
      final tmp = await getTemporaryDirectory();
      final f = File('${tmp.path}/restore_tmp.db');
      await f.writeAsBytes(bytes, flush: true);
      final old = await openDatabase(f.path, readOnly: true, singleInstance: false);
      try {
        final ver = await old.getVersion();
        negateOpening = ver < 3; // النسخ القديمة كان الموجب فيها = عليه دين
        for (final t in tables) {
          try {
            tablesData[t] = [for (final r in await old.query(t)) Map<String, Object?>.from(r)];
          } catch (_) {
            tablesData[t] = [];
          }
        }
      } finally {
        await old.close();
      }
    } else {
      final Object? j;
      try {
        j = jsonDecode(utf8.decode(bytes));
      } catch (_) {
        throw 'الملف ليس نسخة احتياطية صالحة لهذا التطبيق';
      }
      if (j is! Map || j['tables'] is! Map) throw 'الملف ليس نسخة احتياطية صالحة لهذا التطبيق';
      negateOpening = j['sign'] != 'negative_means_owes';
      final tb = j['tables'] as Map;
      for (final t in tables) {
        final rows = tb[t];
        tablesData[t] = rows is List ? [for (final r in rows) Map<String, Object?>.from(r as Map)] : [];
      }
    }

    final d = await DB.db;
    await d.transaction((tx) async {
      for (final t in tables) {
        await tx.delete(t);
      }
      for (final t in tables) {
        final cols = (await tx.rawQuery('PRAGMA table_info($t)')).map((e) => str(e['name'])).toSet();
        for (final row in tablesData[t]!) {
          final m = <String, Object?>{for (final e in row.entries) if (cols.contains(e.key)) e.key: e.value};
          if ((t == 'invoices' || t == 'payments' || t == 'purchases') && !row.containsKey('sent_at')) m['sent_at'] = row['date'];
          if (t == 'customers' && negateOpening && m['opening_balance'] != null) {
            m['opening_balance'] = -dbl(m['opening_balance']);
          }
          await tx.insert(t, m, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
    return 'تمت الاستعادة: ${tablesData['products']!.length} مادة، ${tablesData['customers']!.length} زبون، ${tablesData['invoices']!.length} فاتورة، ${tablesData['payments']!.length} دفعة';
  }
}
