import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/app_state.dart';
import '../widgets/common.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});
  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _edit([Product? p]) async {
    final name = TextEditingController(text: p?.name ?? '');
    final price = TextEditingController(
        text: p == null ? '' : fmtNum(p.price).replaceAll(',', ''));
    final code = TextEditingController(text: p?.code ?? '');
    final stock = TextEditingController(
        text: p == null ? '0' : fmtNum(p.stock).replaceAll(',', ''));
    final minS = TextEditingController(
        text: p == null || p.minStock == 0 ? '' : fmtNum(p.minStock).replaceAll(',', ''));
    final cur = context.read<AppState>().company!.currency;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p == null ? tr('addProduct') : tr('editProduct')),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: code,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                  labelText: tr('productCode'), helperText: tr('codeAuto'))),
          const SizedBox(height: 12),
          TextField(
              controller: name,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('productName'))),
          const SizedBox(height: 12),
          TextField(
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: '${tr('price')} (${currencySymbol(cur)})')),
          const SizedBox(height: 12),
          TextField(
              controller: stock,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('stockQty'))),
          const SizedBox(height: 12),
          TextField(
              controller: minS,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('minStock'))),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(90, 42)),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('save'))),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty && mounted) {
      context.read<AppState>().saveProduct(
          Product(
              id: p?.id ?? '',
              name: name.text.trim(),
              price: parseNum(price.text),
              code: code.text.trim(),
              stock: parseNum(stock.text),
              cost: p?.cost ?? 0,
              minStock: parseNum(minS.text)));
    }
    name.dispose();
    price.dispose();
    code.dispose();
    stock.dispose();
    minS.dispose();
  }

  Future<void> _addStock(Product p) async {
    final qty = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${tr('addStock')} – ${p.name}'),
        content: TextField(
            controller: qty,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: tr('qtyToAdd'),
                helperText: tr('inStock', [fmtNum(p.stock)]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: Text(tr('save'))),
        ],
      ),
    );
    final n = parseNum(qty.text);
    if (ok == true && n != 0 && mounted) {
      context.read<AppState>().addStock(p.id, n);
    }
    qty.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cur = s.company!.currency;
    final cs = Theme.of(context).colorScheme;
    final q = _q.text.trim().toLowerCase();
    final list =
        s.products
        .where((p) =>
            q.isEmpty ||
            p.name.toLowerCase().contains(q) ||
            p.code.toLowerCase().contains(q))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(tr('products'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(tr('addProduct')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                hintText: tr('searchProducts'), prefixIcon: const Icon(Icons.search)),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(tr('noProducts'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant)),
                ))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = list[i];
                    return Card(
                      child: ListTile(
                        title: Text(p.name,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            '${p.code.isEmpty ? '' : '${p.code} · '}${money(p.price, cur)}${p.cost > 0 ? ' · ${tr('unitCost')}: ${money(p.cost, cur)}' : ''}\n${tr('inStock', [fmtNum(p.stock)])}${p.minStock > 0 && p.stock <= p.minStock ? '  ⚠ ${tr('lowStock')}' : ''}'),
                        isThreeLine: true,
                        onTap: () => _edit(p),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: tr('addStock'),
                            icon: Icon(Icons.add_box_outlined, color: cs.primary),
                            onPressed: () => _addStock(p),
                          ),
                          IconButton(
                            icon: Icon(Icons.delete_outline, color: cs.error),
                            onPressed: () async {
                              if (await confirm(context, tr('confirmDelete'))) {
                                s.deleteProduct(p.id);
                              }
                            },
                          ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
