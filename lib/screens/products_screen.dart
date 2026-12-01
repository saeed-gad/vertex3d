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
    final cur = context.read<AppState>().company!.currency;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p == null ? tr('addProduct') : tr('editProduct')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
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
        ]),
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
          Product(id: p?.id ?? '', name: name.text.trim(), price: parseNum(price.text)));
    }
    name.dispose();
    price.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cur = s.company!.currency;
    final cs = Theme.of(context).colorScheme;
    final q = _q.text.trim().toLowerCase();
    final list =
        s.products.where((p) => q.isEmpty || p.name.toLowerCase().contains(q)).toList();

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
                        subtitle: Text(money(p.price, cur)),
                        onTap: () => _edit(p),
                        trailing: IconButton(
                          icon: Icon(Icons.delete_outline, color: cs.error),
                          onPressed: () async {
                            if (await confirm(context, tr('confirmDelete'))) {
                              s.deleteProduct(p.id);
                            }
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
