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
  bool synced = true;

  StreamSubscription? _authSub, _companySub, _clientsSub, _invoicesSub, _productsSub;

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
    user = u;
    authReady = true;
    company = null;
    companyLoaded = false;
    clients = [];
    invoices = [];
    products = [];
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

  /// يحفظ الفاتورة ويرجّع الـ id. لو جديدة بيزوّد عدّاد الأرقام.
  String saveInvoice(Invoice inv, {required bool isNew}) {
    final col = _userDoc.collection('invoices');
    final ref = inv.id.isEmpty ? col.doc() : col.doc(inv.id);
    final batch = _db.batch();
    batch.set(ref, inv.toMap());
    if (isNew) {
      batch.set(_userDoc, {'nextNumber': FieldValue.increment(1)},
          SetOptions(merge: true));
    }
    batch.commit().catchError((_) {});
    return ref.id;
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
                stock: p.stock)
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
        'stock': 0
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

  void deleteInvoice(String id) =>
      _userDoc.collection('invoices').doc(id).delete().catchError((_) {});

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
    super.dispose();
  }
}
