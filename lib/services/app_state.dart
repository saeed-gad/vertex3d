import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../google_config.dart';
import '../l10n.dart';
import '../models.dart';

/// حالة التطبيق: تسجيل الدخول + بيانات Firestore (متزامنة وتعمل أوفلاين).
/// مسار البيانات:  users/{uid}  (بيانات الشركة)
///                 users/{uid}/clients/{id}
///                 users/{uid}/invoices/{id}
class AppState extends ChangeNotifier {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  bool authReady = false;
  User? user;

  Company? company;
  bool companyLoaded = false;
  List<Client> clients = [];
  List<Invoice> invoices = [];
  List<Product> products = [];
  List<Purchase> purchases = [];
  bool synced = true;

  StreamSubscription? _authSub, _companySub, _clientsSub, _invoicesSub, _productsSub, _purchasesSub;

  AppState() {
    _authSub = _auth.authStateChanges().listen(_onUser);
  }

  DocumentReference<Map<String, dynamic>> get _userDoc =>
      _db.collection('users').doc(user!.uid);

  void _onUser(User? u) {
    _companySub?.cancel();
    _clientsSub?.cancel();
    _invoicesSub?.cancel();
    _productsSub?.cancel();
    _purchasesSub?.cancel();
    user = u;
    authReady = true;
    company = null;
    companyLoaded = false;
    clients = [];
    invoices = [];
    products = [];
    purchases = [];
    notifyListeners();
    if (u == null) return;

    _companySub = _userDoc.snapshots(includeMetadataChanges: true).listen((s) {
      final data = s.data();
      company = (s.exists && data != null && data['name'] != null)
          ? Company.fromMap(data)
          : null;
      companyLoaded = true;
      if (company != null) _logoMigration();
      synced = !s.metadata.hasPendingWrites && !s.metadata.isFromCache;
      notifyListeners();
    }, onError: (_) {
      companyLoaded = true;
      notifyListeners();
    });

    _clientsSub = _userDoc
        .collection('clients')
        .orderBy('name')
        .snapshots()
        .listen((s) {
      clients = s.docs.map(Client.fromDoc).toList();
      notifyListeners();
    });

    _productsSub = _userDoc
        .collection('products')
        .orderBy('name')
        .snapshots()
        .listen((s) {
      products = s.docs.map(Product.fromDoc).toList();
      _assignMissingCodes();
      notifyListeners();
    });

    _purchasesSub = _userDoc
        .collection('purchases')
        .orderBy('date', descending: true)
        .snapshots()
        .listen((s) {
      purchases = s.docs.map(Purchase.fromDoc).toList();
      notifyListeners();
    });

    _invoicesSub = _userDoc
        .collection('invoices')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen((s) {
      invoices = s.docs.map(Invoice.fromDoc).toList();
      notifyListeners();
    });
  }

  bool _migChecked = false;

  /// مرة واحدة على الجهاز: يمسح أي شعار قديم عشان يظهر شعار Vertex3D الافتراضي.
  Future<void> _logoMigration() async {
    if (_migChecked) return;
    _migChecked = true;
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool('logo_default_v1') == true) return;
      await p.setBool('logo_default_v1', true);
      final c = company;
      if (c != null && c.logoBase64.isNotEmpty) {
        saveCompany(c.copyWith(logoBase64: ''));
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------- Auth

  String _authError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return tr('badEmail');
      case 'weak-password':
        return tr('weakPassword');
      case 'email-already-in-use':
        return tr('emailUsed');
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return tr('badCreds');
      default:
        return '${tr('error')} (${e.code})';
    }
  }

  /// يرجّع نص الخطأ أو null لو نجح.
  Future<String?> signInEmail(String email, String pass) async {
    try {
      await _auth.signInWithEmailAndPassword(
          email: email.trim(), password: pass);
      return null;
    } on FirebaseAuthException catch (e) {
      return _authError(e);
    }
  }

  Future<String?> register(String email, String pass) async {
    try {
      await _auth.createUserWithEmailAndPassword(
          email: email.trim(), password: pass);
      return null;
    } on FirebaseAuthException catch (e) {
      return _authError(e);
    }
  }

  Future<String?> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      return _authError(e);
    }
  }

  Future<String?> signInGoogle() async {
    try {
      final g = await GoogleSignIn(serverClientId: kWebClientId.isEmpty ? null : kWebClientId).signIn();
      if (g == null) return ''; // المستخدم لغى
      final a = await g.authentication;
      final cred = GoogleAuthProvider.credential(
          accessToken: a.accessToken, idToken: a.idToken);
      await _auth.signInWithCredential(cred);
      return null;
    } on FirebaseAuthException catch (e) {
      return _authError(e);
    } catch (e) {
      return '${tr('error')}\n$e';
    }
  }

  Future<void> signOut() async {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    await _auth.signOut();
  }

  // ------------------------------------------------------------- الكتابة
  // ملاحظة: مش بنعمل await على الكتابة لأن Firestore بيخلّص الـ Future
  // بعد تأكيد السيرفر، وده بيعلّق الواجهة لو النت فاصل. الكتابة بتتسجل
  // محلياً فوراً وبتترفع لوحدها لما النت يرجع.

  void saveCompany(Company c, {bool first = false, int? nextNumber}) {
    final data = c.toMap();
    if (first) data['nextNumber'] = 1;
    if (nextNumber != null) data['nextNumber'] = nextNumber;
    _userDoc.set(data, SetOptions(merge: true)).catchError((_) {});
  }

  String saveClient(Client c) {
    final col = _userDoc.collection('clients');
    final ref = c.id.isEmpty ? col.doc() : col.doc(c.id);
    ref.set(c.toMap()).catchError((_) {});
    return ref.id;
  }

  void deleteClient(String id) =>
      _userDoc.collection('clients').doc(id).delete().catchError((_) {});

  Product? productByName(String name) {
    final k = name.trim().toLowerCase();
    if (k.isEmpty) return null;
    for (final p in products) {
      if (p.name.trim().toLowerCase() == k) return p;
    }
    return null;
  }

  Product? _productById(String id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// كميات الأصناف المخصومة (productId -> qty) لفاتورة متسجلة على المخزن.
  Map<String, double> _applied(Invoice? inv) {
    final m = <String, double>{};
    if (inv == null || !inv.stockApplied || inv.status == 'draft') return m;
    for (final i in inv.items) {
      if (i.productId.isEmpty) continue;
      m[i.productId] = (m[i.productId] ?? 0) + i.qty;
    }
    return m;
  }

  /// أصناف كميتها المطلوبة أكبر من المتاح في المخزن (للتحذير قبل الإصدار).
  List<String> stockShortages(List<InvoiceItem> items, Invoice? old) {
    final back = _applied(old);
    final need = <String, double>{};
    for (final i in items) {
      final p = productByName(i.description);
      if (p == null) continue;
      need[p.id] = (need[p.id] ?? 0) + i.qty;
    }
    final out = <String>[];
    need.forEach((id, q) {
      final p = _productById(id)!;
      if (q > p.stock + (back[id] ?? 0) + 0.0001) {
        out.add('${p.name} (${fmtNum(p.stock + (back[id] ?? 0))})');
      }
    });
    return out;
  }

  /// يحفظ الفاتورة ويرجّع الـ id. لو جديدة بيزوّد عدّاد الأرقام.
  /// الفاتورة المُصدرة بتخصم كميات أصنافها من المخزن (ولو اتعدلت/اتمسحت بترجّعها).
  String saveInvoice(Invoice inv, {required bool isNew}) {
    final col = _userDoc.collection('invoices');
    final ref = inv.id.isEmpty ? col.doc() : col.doc(inv.id);
    final old = inv.id.isEmpty ? null : invoiceById(inv.id);
    final apply = inv.status != 'draft' &&
        (old == null || old.stockApplied || old.status == 'draft');
    final items = inv.items.map((i) {
      final p = productByName(i.description);
      if (p == null) return i;
      return InvoiceItem(i.description, i.qty, i.price, i.discountPct,
          i.discountIsPercent, p.id, i.cost > 0 ? i.cost : p.cost);
    }).toList();
    final fin = inv.copyWith(items: items, stockApplied: apply);

    final delta = <String, double>{};
    _applied(old).forEach((k, v) => delta[k] = (delta[k] ?? 0) + v);
    if (apply) {
      for (final i in items) {
        if (i.productId.isEmpty) continue;
        delta[i.productId] = (delta[i.productId] ?? 0) - i.qty;
      }
    }

    final batch = _db.batch();
    batch.set(ref, fin.toMap());
    if (isNew) {
      batch.set(_userDoc, {'nextNumber': FieldValue.increment(1)},
          SetOptions(merge: true));
    }
    delta.forEach((id, d) {
      if (d == 0 || _productById(id) == null) return;
      batch.update(_userDoc.collection('products').doc(id),
          {'stock': FieldValue.increment(d)});
    });
    batch.commit().catchError((_) {});
    return ref.id;
  }

  // ------------------------------------------------------------ المشتريات

  /// يحفظ فاتورة شراء: يزوّد المخزن ويحسب متوسط التكلفة (ولو تعديل يرجّع القديم الأول).
  void savePurchase(Purchase p, {Purchase? old}) {
    final col = _userDoc.collection('purchases');
    final ref = p.id.isEmpty ? col.doc() : col.doc(p.id);
    final batch = _db.batch();

    // الكميات القديمة المفروض تتشال
    final oldQty = <String, double>{};
    if (old != null) {
      for (final i in old.items) {
        if (i.productId.isEmpty || _productById(i.productId) == null) continue;
        oldQty[i.productId] = (oldQty[i.productId] ?? 0) + i.qty;
      }
    }

    // تجميع الأصناف الجديدة
    final items = <PurchaseItem>[];
    final addQty = <String, double>{};
    final addVal = <String, double>{};
    final newProducts = <String, List<double>>{}; // name -> [qty, value]
    final newRefs = <String, DocumentReference<Map<String, dynamic>>>{};
    var codeExtra = 0;
    for (final i in p.items) {
      final pr = productByName(i.name);
      if (pr != null) {
        items.add(PurchaseItem(i.name, i.qty, i.cost, pr.id));
        addQty[pr.id] = (addQty[pr.id] ?? 0) + i.qty;
        addVal[pr.id] = (addVal[pr.id] ?? 0) + i.qty * i.cost;
      } else {
        final k = i.name.trim().toLowerCase();
        final r = newRefs.putIfAbsent(k, () => _userDoc.collection('products').doc());
        items.add(PurchaseItem(i.name, i.qty, i.cost, r.id));
        final e = newProducts.putIfAbsent(k, () => [0, 0]);
        e[0] += i.qty;
        e[1] += i.qty * i.cost;
      }
    }
    final names = <String, String>{};
    for (final i in p.items) {
      names[i.name.trim().toLowerCase()] = i.name.trim();
    }
    final fin = Purchase(
        id: p.id,
        supplier: p.supplier,
        notes: p.notes,
        date: p.date,
        items: items,
        paidAmount: p.paidAmount,
        createdAt: p.createdAt);
    batch.set(ref, fin.toMap());

    final touched = <String>{...oldQty.keys, ...addQty.keys};
    for (final id in touched) {
      final pr = _productById(id)!;
      final base = pr.stock - (oldQty[id] ?? 0);
      final q = addQty[id] ?? 0;
      final upd = <String, dynamic>{
        'stock': FieldValue.increment(q - (oldQty[id] ?? 0))
      };
      if (q > 0) {
        final unit = addVal[id]! / q;
        upd['cost'] = base > 0
            ? (base * pr.cost + addVal[id]!) / (base + q)
            : unit;
      }
      batch.update(_userDoc.collection('products').doc(id), upd);
    }
    newProducts.forEach((k, v) {
      batch.set(newRefs[k]!, {
        'name': names[k] ?? k,
        'price': 0,
        'code': nextProductCode(codeExtra++),
        'stock': v[0],
        'cost': v[0] > 0 ? v[1] / v[0] : 0,
        'minStock': 0
      });
    });
    batch.commit().catchError((_) {});
  }

  void deletePurchase(Purchase p) {
    final batch = _db.batch();
    final q = <String, double>{};
    for (final i in p.items) {
      if (i.productId.isEmpty || _productById(i.productId) == null) continue;
      q[i.productId] = (q[i.productId] ?? 0) + i.qty;
    }
    batch.delete(_userDoc.collection('purchases').doc(p.id));
    q.forEach((id, v) => batch.update(_userDoc.collection('products').doc(id),
        {'stock': FieldValue.increment(-v)}));
    batch.commit().catchError((_) {});
  }

  /// كام لسه عليك لكل مورّد.
  Map<String, double> supplierBalances() {
    final m = <String, double>{};
    for (final p in purchases) {
      final k = p.supplier.trim().isEmpty ? '—' : p.supplier.trim();
      m[k] = (m[k] ?? 0) + p.remaining;
    }
    m.removeWhere((k, v) => v < 0.005);
    return m;
  }

  // ------------------------------------------------------------ الأصناف

  /// كود تلقائي للصنف: P0001, P0002 ...
  String nextProductCode([int extra = 0]) {
    var mx = 0;
    for (final p in products) {
      final m = RegExp(r'^P(\d+)$').firstMatch(p.code.trim().toUpperCase());
      if (m != null) {
        final n = int.parse(m.group(1)!);
        if (n > mx) mx = n;
      }
    }
    return 'P${(mx + 1 + extra).toString().padLeft(4, '0')}';
  }

  final _codedIds = <String>{};
  /// الأصناف القديمة اللي من غير كود تاخد كود تلقائي مرة واحدة.
  void _assignMissingCodes() {
    var k = 0;
    for (final p in products) {
      if (p.code.trim().isNotEmpty || _codedIds.contains(p.id)) continue;
      _codedIds.add(p.id);
      _userDoc
          .collection('products')
          .doc(p.id)
          .update({'code': nextProductCode(k++), 'stock': p.stock})
          .catchError((_) {});
    }
  }

  void saveProduct(Product p) {
    final col = _userDoc.collection('products');
    final ref = p.id.isEmpty ? col.doc() : col.doc(p.id);
    final code = p.code.trim().isEmpty ? nextProductCode() : p.code.trim();
    ref
        .set(Product(
                id: p.id,
                name: p.name,
                price: p.price,
                code: code,
                stock: p.stock,
                cost: p.cost,
                minStock: p.minStock)
            .toMap())
        .catchError((_) {});
  }

  /// إضافة كمية للمخزن (تقدر تكون سالبة للتخفيض).
  void addStock(String id, double qty) => _userDoc
      .collection('products')
      .doc(id)
      .update({'stock': FieldValue.increment(qty)}).catchError((_) {});

  void deleteProduct(String id) =>
      _userDoc.collection('products').doc(id).delete().catchError((_) {});

  /// أي صنف جديد في الفاتورة بيتسجل بسعره (لو الاسم موجود قبل كده ما بنغيّرش سعره).
  void rememberProducts(Iterable<InvoiceItem> items) {
    final known = products.map((p) => p.name.trim().toLowerCase()).toSet();
    var added = 0;
    for (final i in items) {
      final name = i.description.trim();
      final k = name.toLowerCase();
      if (k.isEmpty || known.contains(k)) continue;
      known.add(k);
      _userDoc
          .collection('products')
          .doc()
          .set({
        'name': name,
        'price': i.price,
        'code': nextProductCode(added++),
        'stock': 0,
        'cost': 0,
        'minStock': 0
      }).catchError((_) {});
    }
  }

  void setInvoiceStatus(String id, String status) => _userDoc
      .collection('invoices')
      .doc(id)
      .update({'status': status}).catchError((_) {});

  /// تحديد الفاتورة كمدفوعة بالكامل = دفعة بالمتبقي.
  void markPaid(Invoice inv) => addPayment(inv, inv.due, DateTime.now());

  void _writePayments(Invoice inv, List<Payment> pays, double paid,
      DateTime dueDate, DateTime? paidDate) {
    final done = inv.total > 0 && paid >= inv.total - 0.005;
    _userDoc.collection('invoices').doc(inv.id).update({
      'payments': pays.map((e) => e.toMap()).toList(),
      'paidAmount': paid,
      'paidDate': paidDate == null ? null : Timestamp.fromDate(paidDate),
      'dueDate': Timestamp.fromDate(dueDate),
      'status': done ? 'paid' : 'pending',
    }).catchError((_) {});
  }

  /// تسجيل دفعة: لو لسه فيه باقي، الاستحقاق التالي = نفس يوم الدفع الشهر الجاي.
  void addPayment(Invoice inv, double amount, DateTime date) {
    if (amount <= 0) return;
    final amt = amount > inv.due ? inv.due : amount;
    final paid = (inv.paidEff + amt).clamp(0, inv.total).toDouble();
    final done = inv.total > 0 && paid >= inv.total - 0.005;
    _writePayments(inv, [...inv.payments, Payment(amt, date)], paid,
        done ? inv.dueDate : addMonths(date, 1), date);
  }

  /// تعديل مبلغ/تاريخ دفعة موجودة.
  void editPayment(Invoice inv, int index, double amount, DateTime date) {
    final old = inv.payments[index].amount;
    final room = inv.total - (inv.paidEff - old);
    final amt = amount > room ? room : amount;
    if (amt <= 0) return;
    final pays = [...inv.payments]..[index] = Payment(amt, date);
    final paid = (inv.paidEff - old + amt).clamp(0, inv.total).toDouble();
    final last = pays.map((e) => e.date).reduce((a, b) => a.isAfter(b) ? a : b);
    final done = inv.total > 0 && paid >= inv.total - 0.005;
    _writePayments(inv, pays, paid, done ? inv.dueDate : addMonths(last, 1), last);
  }

  void removePayment(Invoice inv, int index) {
    final pays = [...inv.payments]..removeAt(index);
    final removed = inv.payments[index].amount;
    final paid = (inv.paidEff - removed).clamp(0, inv.total).toDouble();
    final last = pays.isEmpty ? null : pays.last.date;
    _writePayments(inv, pays, paid,
        last == null ? inv.dueDate : addMonths(last, 1), last);
  }

  void deleteInvoice(String id) {
    final inv = invoiceById(id);
    final batch = _db.batch();
    batch.delete(_userDoc.collection('invoices').doc(id));
    _applied(inv).forEach((pid, q) {
      if (_productById(pid) == null) return;
      batch.update(_userDoc.collection('products').doc(pid),
          {'stock': FieldValue.increment(q)});
    });
    batch.commit().catchError((_) {});
  }

  // ---------------------------------------------------------- مساعدات

  Invoice? invoiceById(String id) {
    for (final i in invoices) {
      if (i.id == id) return i;
    }
    return null;
  }

  Client? clientById(String id) {
    for (final c in clients) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// إجمالي المبالغ المستحقة لفواتير بحالة معينة (المتبقي بعد الدفعات)
  double dueFor(DisplayStatus s) => invoices
      .where((i) => i.display == s)
      .fold(0.0, (a, i) => a + i.due);

  double get totalPaid => invoices
      .where((i) => i.display != DisplayStatus.draft)
      .fold(0.0, (a, i) => a + i.paidEff);

  double get totalBilled => invoices
      .where((i) => i.display != DisplayStatus.draft)
      .fold(0.0, (a, i) => a + i.total);

  @override
  void dispose() {
    _authSub?.cancel();
    _companySub?.cancel();
    _clientsSub?.cancel();
    _invoicesSub?.cancel();
    _productsSub?.cancel();
    _purchasesSub?.cancel();
    super.dispose();
  }
}
