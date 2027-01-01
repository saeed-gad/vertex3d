import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

/// الشعار الافتراضي (Vertex3D) بيتحمّل من assets وقت التشغيل.
class DefaultLogo {
  static Uint8List? bytes;
}

double toD(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);

/// يحوّل الأرقام العربية و"," إلى رقم عادي.
double parseNum(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  var t = s.trim().replaceAll('٫', '.').replaceAll(',', '.');
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(ar[i], '$i');
  }
  return double.tryParse(t) ?? 0;
}

class Company {
  final String name, phone, email, address, taxNumber, commercialReg, country;
  final String currency; // EGP | USD
  final String logoBase64;
  final String prefix;
  final double taxRate;
  final String defaultNotes;
  final String lang; // ar | en
  final bool dark;
  final int nextNumber;

  Company({
    this.name = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.taxNumber = '',
    this.commercialReg = '',
    this.country = 'مصر',
    this.currency = 'EGP',
    this.logoBase64 = '',
    this.prefix = 'INV/',
    this.taxRate = 14,
    this.defaultNotes = '',
    this.lang = 'ar',
    this.dark = false,
    this.nextNumber = 1,
  });

  Uint8List? _bytes;
  Uint8List? get logoBytes {
    if (logoBase64.isEmpty) return DefaultLogo.bytes;
    try {
      return _bytes ??= base64Decode(logoBase64);
    } catch (_) {
      return null;
    }
  }

  factory Company.fromMap(Map<String, dynamic> m) => Company(
        name: m['name'] ?? '',
        phone: m['phone'] ?? '',
        email: m['email'] ?? '',
        address: m['address'] ?? '',
        taxNumber: m['taxNumber'] ?? '',
        commercialReg: m['commercialReg'] ?? '',
        country: m['country'] ?? 'مصر',
        currency: m['currency'] ?? 'EGP',
        logoBase64: m['logoBase64'] ?? '',
        prefix: m['prefix'] ?? 'INV/',
        taxRate: m['taxRate'] == null ? 14 : toD(m['taxRate']),
        defaultNotes: m['defaultNotes'] ?? '',
        lang: m['lang'] ?? 'ar',
        dark: m['dark'] ?? false,
        nextNumber: (m['nextNumber'] ?? 1) as int,
      );

  /// بدون nextNumber عشان التعديل ما يرجّع العداد.
  Map<String, dynamic> toMap() => {
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'taxNumber': taxNumber,
        'commercialReg': commercialReg,
        'country': country,
        'currency': currency,
        'logoBase64': logoBase64,
        'prefix': prefix,
        'taxRate': taxRate,
        'defaultNotes': defaultNotes,
        'lang': lang,
        'dark': dark,
      };

  Company copyWith({
    String? name,
    String? phone,
    String? email,
    String? address,
    String? taxNumber,
    String? commercialReg,
    String? country,
    String? currency,
    String? logoBase64,
    String? prefix,
    double? taxRate,
    String? defaultNotes,
    String? lang,
    bool? dark,
  }) =>
      Company(
        name: name ?? this.name,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        address: address ?? this.address,
        taxNumber: taxNumber ?? this.taxNumber,
        commercialReg: commercialReg ?? this.commercialReg,
        country: country ?? this.country,
        currency: currency ?? this.currency,
        logoBase64: logoBase64 ?? this.logoBase64,
        prefix: prefix ?? this.prefix,
        taxRate: taxRate ?? this.taxRate,
        defaultNotes: defaultNotes ?? this.defaultNotes,
        lang: lang ?? this.lang,
        dark: dark ?? this.dark,
        nextNumber: nextNumber,
      );

  /// مثال: INV/2026/00027 (السنة = سنة الإصدار الحالية، والرقم مسلسل متصل).
  String get nextInvoiceNumber {
    final hasYear = RegExp(r'(19|20)\d\d').hasMatch(prefix);
    final p = hasYear
        ? prefix
        : '${prefix.isEmpty || prefix.endsWith('/') || prefix.endsWith('-') ? prefix : '$prefix/'}${DateTime.now().year}/';
    return '$p${nextNumber.toString().padLeft(5, '0')}';
  }
}

class Client {
  final String id;
  final String name, countryCode, phone, email, address;

  Client({
    this.id = '',
    this.name = '',
    this.countryCode = '+20',
    this.phone = '',
    this.email = '',
    this.address = '',
  });

  /// الرقم الكامل بصيغة دولية بدون + (يصلح لواتساب)
  String get fullPhone {
    var p = phone.replaceAll(RegExp(r'[^0-9]'), '');
    p = p.replaceFirst(RegExp(r'^0+'), '');
    final c = countryCode.replaceAll(RegExp(r'[^0-9]'), '');
    return p.isEmpty ? '' : '$c$p';
  }

  String get displayPhone => phone.isEmpty ? '' : '$countryCode $phone';

  factory Client.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Client(
      id: d.id,
      name: m['name'] ?? '',
      countryCode: m['countryCode'] ?? '+20',
      phone: m['phone'] ?? '',
      email: m['email'] ?? '',
      address: m['address'] ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'countryCode': countryCode,
        'phone': phone,
        'email': email,
        'address': address,
      };
}

class InvoiceItem {
  final String description;
  final double qty, price;
  final double discountPct; // قيمة الخصم (نسبة أو مبلغ حسب discountIsPercent)
  final bool discountIsPercent;
  final String productId; // الصنف المرتبط في المخزن (لو موجود)
  final double cost; // تكلفة الوحدة وقت البيع (للربح)
  InvoiceItem(this.description, this.qty, this.price,
      [this.discountPct = 0,
      this.discountIsPercent = true,
      this.productId = '',
      this.cost = 0]);
  double get gross => qty * price;
  double get discountAmount =>
      (discountIsPercent ? gross * discountPct / 100 : discountPct)
          .clamp(0, gross < 0 ? 0 : gross)
          .toDouble();
  double get total => gross - discountAmount;

  factory InvoiceItem.fromMap(Map<String, dynamic> m) => InvoiceItem(
      m['description'] ?? '',
      toD(m['qty']),
      toD(m['price']),
      toD(m['discountPct']),
      m['discountIsPercent'] ?? true,
      '${m['productId'] ?? ''}',
      toD(m['cost']));
  Map<String, dynamic> toMap() => {
        'description': description,
        'qty': qty,
        'price': price,
        'discountPct': discountPct,
        'discountIsPercent': discountIsPercent,
        'productId': productId,
        'cost': cost
      };
}

class Product {
  final String id;
  final String name;
  final double price;
  final String code;
  final double stock; // الكمية في المخزن
  final double cost; // متوسط تكلفة الوحدة
  final double minStock; // حد التنبيه (0 = بدون تنبيه)
  Product(
      {this.id = '',
      required this.name,
      this.price = 0,
      this.code = '',
      this.stock = 0,
      this.cost = 0,
      this.minStock = 0});

  factory Product.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Product(
        id: d.id,
        name: m['name'] ?? '',
        price: toD(m['price']),
        code: '${m['code'] ?? ''}',
        stock: toD(m['stock']),
        cost: toD(m['cost']),
        minStock: toD(m['minStock']));
  }
  Map<String, dynamic> toMap() =>
      {'name': name, 'price': price, 'code': code, 'stock': stock, 'cost': cost, 'minStock': minStock};
}

enum DisplayStatus { draft, pending, paid, overdue }

/// نفس اليوم في الشهر التالي (لو الشهر أقصر ياخد آخر يوم فيه).
DateTime addMonths(DateTime d, int n) {
  final m0 = d.month - 1 + n;
  final y = d.year + m0 ~/ 12;
  final m = m0 % 12 + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, d.day > last ? last : d.day);
}

class Payment {
  final double amount;
  final DateTime date;
  const Payment(this.amount, this.date);
  Map<String, dynamic> toMap() =>
      {'amount': amount, 'date': Timestamp.fromDate(date)};
  factory Payment.fromMap(Map<String, dynamic> m) => Payment(
      toD(m['amount']),
      m['date'] is Timestamp ? (m['date'] as Timestamp).toDate() : DateTime.now());
}

class Invoice {
  final String id, number;
  final String clientId, clientName, clientPhone, clientAddress;
  final DateTime date, dueDate;
  final List<InvoiceItem> items;
  final double discount, taxRate;
  final bool discountIsPercent; // true = نسبة %, false = مبلغ
  final String notes;
  final String status; // draft | pending | paid
  final double paidAmount;
  final DateTime? paidDate;
  final List<Payment> payments;
  final bool stockApplied; // اتخصمت كمياتها من المخزن
  final DateTime createdAt;

  Invoice({
    this.id = '',
    required this.number,
    required this.clientId,
    required this.clientName,
    this.clientPhone = '',
    this.clientAddress = '',
    required this.date,
    required this.dueDate,
    required this.items,
    this.discount = 0,
    this.discountIsPercent = false,
    this.taxRate = 0,
    this.notes = '',
    this.status = 'draft',
    this.paidAmount = 0,
    this.paidDate,
    this.payments = const [],
    this.stockApplied = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  double get subtotal => items.fold(0, (s, i) => s + i.total);
  /// قيمة الخصم بالمبلغ (محسوبة من النسبة لو الخصم نسبة)
  double get discountAmount =>
      (discountIsPercent ? subtotal * discount / 100 : discount)
          .clamp(0, subtotal)
          .toDouble();
  double get taxable => (subtotal - discountAmount).clamp(0, double.infinity);
  double get tax => taxable * taxRate / 100;
  double get total => taxable + tax;

  /// المدفوع الفعلي (الفاتورة المحددة "مدفوعة" تُعتبر مسددة بالكامل)
  double get paidEff => status == 'paid' ? total : paidAmount.clamp(0, total).toDouble();
  double get due => (total - paidEff).clamp(0, double.infinity).toDouble();

  DisplayStatus get display {
    if (status == 'draft') return DisplayStatus.draft;
    if (status == 'paid' || (total > 0 && paidAmount >= total)) {
      return DisplayStatus.paid;
    }
    final today = DateTime.now();
    final d0 = DateTime(today.year, today.month, today.day);
    return dueDate.isBefore(d0) ? DisplayStatus.overdue : DisplayStatus.pending;
  }

  factory Invoice.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    DateTime dt(dynamic v) =>
        v is Timestamp ? v.toDate() : DateTime.now();
    return Invoice(
      id: d.id,
      number: m['number'] ?? '',
      clientId: m['clientId'] ?? '',
      clientName: m['clientName'] ?? '',
      clientPhone: m['clientPhone'] ?? '',
      clientAddress: m['clientAddress'] ?? '',
      date: dt(m['date']),
      dueDate: dt(m['dueDate']),
      items: ((m['items'] ?? []) as List)
          .map((e) => InvoiceItem.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      discount: toD(m['discount']),
      discountIsPercent: m['discountIsPercent'] ?? false,
      taxRate: toD(m['taxRate']),
      notes: m['notes'] ?? '',
      status: m['status'] ?? 'draft',
      paidAmount: toD(m['paidAmount']),
      paidDate: m['paidDate'] is Timestamp ? (m['paidDate'] as Timestamp).toDate() : null,
      payments: ((m['payments'] ?? []) as List)
          .map((e) => Payment.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      stockApplied: m['stockApplied'] ?? false,
      createdAt: dt(m['createdAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'number': number,
        'clientId': clientId,
        'clientName': clientName,
        'clientPhone': clientPhone,
        'clientAddress': clientAddress,
        'date': Timestamp.fromDate(date),
        'dueDate': Timestamp.fromDate(dueDate),
        'items': items.map((e) => e.toMap()).toList(),
        'discount': discount,
        'discountIsPercent': discountIsPercent,
        'taxRate': taxRate,
        'notes': notes,
        'status': status,
        'paidAmount': paidAmount,
        'paidDate': paidDate == null ? null : Timestamp.fromDate(paidDate!),
        'payments': payments.map((e) => e.toMap()).toList(),
        'stockApplied': stockApplied,
        'total': total,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  Invoice copyWith(
          {String? status, List<InvoiceItem>? items, bool? stockApplied}) =>
      Invoice(
        id: id,
        number: number,
        clientId: clientId,
        clientName: clientName,
        clientPhone: clientPhone,
        clientAddress: clientAddress,
        date: date,
        dueDate: dueDate,
        items: items ?? this.items,
        discount: discount,
        discountIsPercent: discountIsPercent,
        taxRate: taxRate,
        notes: notes,
        status: status ?? this.status,
        paidAmount: paidAmount,
        paidDate: paidDate,
        payments: payments,
        stockApplied: stockApplied ?? this.stockApplied,
        createdAt: createdAt,
      );
}


class PurchaseItem {
  final String productId, name;
  final double qty, cost;
  const PurchaseItem(this.name, this.qty, this.cost, [this.productId = '']);
  double get total => qty * cost;
  factory PurchaseItem.fromMap(Map<String, dynamic> m) => PurchaseItem(
      m['name'] ?? '', toD(m['qty']), toD(m['cost']), '${m['productId'] ?? ''}');
  Map<String, dynamic> toMap() =>
      {'name': name, 'qty': qty, 'cost': cost, 'productId': productId};
}

/// فاتورة شراء من مورّد: بتزوّد المخزن وبتتحسب تكلفة.
class Purchase {
  final String id, supplier, notes;
  final DateTime date, createdAt;
  final List<PurchaseItem> items;
  final double paidAmount;
  Purchase({
    this.id = '',
    this.supplier = '',
    this.notes = '',
    required this.date,
    required this.items,
    this.paidAmount = 0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  double get total => items.fold(0.0, (a, i) => a + i.total);
  double get remaining =>
      (total - paidAmount).clamp(0, double.infinity).toDouble();

  factory Purchase.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    DateTime dt(dynamic v) => v is Timestamp ? v.toDate() : DateTime.now();
    return Purchase(
      id: d.id,
      supplier: m['supplier'] ?? '',
      notes: m['notes'] ?? '',
      date: dt(m['date']),
      items: ((m['items'] ?? []) as List)
          .map((e) => PurchaseItem.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      paidAmount: toD(m['paidAmount']),
      createdAt: dt(m['createdAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'supplier': supplier,
        'notes': notes,
        'date': Timestamp.fromDate(date),
        'items': items.map((e) => e.toMap()).toList(),
        'paidAmount': paidAmount,
        'total': total,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}
