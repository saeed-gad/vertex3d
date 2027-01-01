import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class _Agg {
  double bought = 0, sold = 0, revenue = 0, cost = 0;
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _period = 0; // 0 شهر، 1 شهر فات، 2 سنة، 3 الكل

  bool _inPeriod(DateTime d) {
    final now = DateTime.now();
    switch (_period) {
      case 0:
        return d.year == now.year && d.month == now.month;
      case 1:
        final l = DateTime(now.year, now.month - 1, 1);
        return d.year == l.year && d.month == l.month;
      case 2:
        return d.year == now.year;
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final cur = app.company!.currency;
    final cs = Theme.of(context).colorScheme;

    // ---------- الحسابات
    final agg = <String, _Agg>{};
    _Agg of(String id) => agg.putIfAbsent(id, () => _Agg());

    for (final p in app.purchases) {
      for (final i in p.items) {
        if (i.productId.isNotEmpty) of(i.productId).bought += i.qty;
      }
    }
    double sales = 0, revenue = 0, cost = 0, collected = 0, purchasesIn = 0;
    var noCost = 0;
    for (final inv in app.invoices) {
      if (inv.status == 'draft') continue;
      final inP = _inPeriod(inv.date);
      if (inP) sales += inv.taxable;
      if (!inv.stockApplied) continue;
      final factor = inv.subtotal > 0 ? inv.taxable / inv.subtotal : 1.0;
      var invRev = 0.0, invCost = 0.0;
      for (final it in inv.items) {
        if (it.productId.isEmpty || it.cost <= 0) {
          if (inP) noCost++;
          continue;
        }
        final rev = it.total * factor;
        final c = it.qty * it.cost;
        final a = of(it.productId);
        a.sold += it.qty;
        if (inP) {
          a.revenue += rev;
          a.cost += c;
          invRev += rev;
          invCost += c;
        }
      }
      if (inP) {
        revenue += invRev;
        cost += invCost;
        final share = inv.total > 0 ? (inv.paidEff / inv.total).clamp(0, 1) : 0;
        collected += (invRev - invCost) * share;
      }
    }
    for (final p in app.purchases) {
      if (_inPeriod(p.date)) purchasesIn += p.total;
    }
    final profit = revenue - cost;
    final stockValue =
        app.products.fold(0.0, (a, p) => a + (p.stock > 0 ? p.stock * p.cost : 0));
    final low = app.products
        .where((p) => (p.minStock > 0 && p.stock <= p.minStock) || p.stock < 0)
        .toList();
    final prods = [...app.products]..sort((a, b) =>
        (agg[b.id]?.revenue ?? 0) - (agg[b.id]?.cost ?? 0) >
                (agg[a.id]?.revenue ?? 0) - (agg[a.id]?.cost ?? 0)
            ? 1
            : -1);

    Widget kv(String k, String v, {Color? color, bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(
                child: Text(k,
                    style: TextStyle(
                        fontWeight: big ? FontWeight.w800 : FontWeight.w500))),
            Text(v,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: big ? 18 : 14,
                    color: color)),
          ]),
        );

    final labels = [tr('pMonth'), tr('pLast'), tr('pYear'), tr('pAll')];
    return Scaffold(
      appBar: AppBar(title: Text(tr('reports'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(spacing: 8, children: [
            for (var i = 0; i < 4; i++)
              ChoiceChip(
                label: Text(labels[i]),
                selected: _period == i,
                onSelected: (_) => setState(() => _period = i),
              ),
          ]),
          const SizedBox(height: 12),
          SectionCard(
            child: Column(children: [
              kv(tr('salesNet'), money(sales, cur)),
              kv(tr('cogs'), money(cost, cur)),
              const Divider(height: 16),
              kv(tr('profit'), money(profit, cur),
                  big: true, color: profit >= 0 ? kGreen : cs.error),
              if (revenue > 0)
                kv(tr('margin'), '${fmtNum(profit / revenue * 100)}%'),
              kv(tr('collectedProfit'), money(collected, cur)),
              const Divider(height: 16),
              kv(tr('purchasesIn'), money(purchasesIn, cur)),
              kv(tr('stockValue'), money(stockValue, cur)),
            ]),
          ),
          if (noCost > 0) ...[
            const SizedBox(height: 8),
            Text(tr('profitNote', ['$noCost']),
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ],
          if (low.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(tr('lowStockList'),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final p in low)
              Card(
                color: cs.errorContainer,
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.warning_amber_rounded,
                      color: cs.onErrorContainer),
                  title: Text(p.name,
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: cs.onErrorContainer)),
                  trailing: Text(fmtNum(p.stock),
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: cs.onErrorContainer)),
                ),
              ),
          ],
          const SizedBox(height: 16),
          Text(tr('productsReport'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final p in prods)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p.code.isEmpty ? '' : '${p.code} · '}${p.name}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                        child: Text(
                            '${tr('bought')}: ${fmtNum(agg[p.id]?.bought ?? 0)}')),
                    Expanded(
                        child: Text(
                            '${tr('sold')}: ${fmtNum(agg[p.id]?.sold ?? 0)}')),
                    Expanded(
                        child: Text('${tr('stockLeft')}: ${fmtNum(p.stock)}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: p.stock <= 0 ? cs.error : null))),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                      '${tr('profit')}: ${money((agg[p.id]?.revenue ?? 0) - (agg[p.id]?.cost ?? 0), cur)}',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
