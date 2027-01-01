import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/app_state.dart';
import '../widgets/common.dart';

class PurchasesScreen extends StatelessWidget {
  const PurchasesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cur = s.company!.currency;
    final cs = Theme.of(context).colorScheme;
    final owed = s.supplierBalances();
    final total = s.purchases.fold(0.0, (a, p) => a + p.total);

    return Scaffold(
      appBar: AppBar(title: Text(tr('purchases'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const PurchaseFormScreen())),
        icon: const Icon(Icons.add),
        label: Text(tr('newPurchase')),
      ),
      body: s.purchases.isEmpty
          ? Center(
              child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(tr('noPurchases'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant)),
            ))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              children: [
                SectionCard(
                  child: Column(children: [
                    Row(children: [
                      Expanded(child: Text(tr('totalPurchases'))),
                      Text(money(total, cur),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                    if (owed.isNotEmpty) ...[
                      const Divider(height: 20),
                      Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(tr('owedToSuppliers'),
                              style: const TextStyle(fontWeight: FontWeight.w800))),
                      for (final e in owed.entries)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(children: [
                            Expanded(child: Text(e.key)),
                            Text(money(e.value, cur),
                                style: TextStyle(
                                    fontWeight: FontWeight.w700, color: cs.error)),
                          ]),
                        ),
                    ],
                  ]),
                ),
                const SizedBox(height: 8),
                for (final p in s.purchases)
                  Card(
                    child: ListTile(
                      title: Text(p.supplier.isEmpty ? tr('purchases') : p.supplier,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          '${fmtDate(p.date)} · ${p.items.length} ${tr('qty')}\n'
                          '${tr('paidToSupplier')}: ${money(p.paidAmount, cur)}'
                          '${p.remaining > 0 ? ' · ${tr('amountDueShort')}: ${money(p.remaining, cur)}' : ''}'),
                      isThreeLine: true,
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(money(p.total, cur),
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        IconButton(
                          icon: Icon(Icons.delete_outline, color: cs.error),
                          onPressed: () async {
                            if (await confirm(context, tr('confirmDelete'))) {
                              s.deletePurchase(p);
                            }
                          },
                        ),
                      ]),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => PurchaseFormScreen(existing: p))),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PItem {
  final name = TextEditingController();
  final qty = TextEditingController(text: '1');
  final cost = TextEditingController();
  final focus = FocusNode();
  _PItem([PurchaseItem? i]) {
    if (i != null) {
      name.text = i.name;
      qty.text = fmtNum(i.qty).replaceAll(',', '');
      cost.text = fmtNum(i.cost).replaceAll(',', '');
    }
  }
  double get total => parseNum(qty.text) * parseNum(cost.text);
  void dispose() {
    name.dispose();
    qty.dispose();
    cost.dispose();
    focus.dispose();
  }
}

class PurchaseFormScreen extends StatefulWidget {
  final Purchase? existing;
  const PurchaseFormScreen({super.key, this.existing});
  @override
  State<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends State<PurchaseFormScreen> {
  final _supplier = TextEditingController();
  final _paid = TextEditingController(text: '0');
  final _notes = TextEditingController();
  final _items = <_PItem>[];
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _supplier.text = e.supplier;
      _paid.text = fmtNum(e.paidAmount).replaceAll(',', '');
      _notes.text = e.notes;
      _date = e.date;
      _items.addAll(e.items.map((i) => _PItem(i)));
    } else {
      _items.add(_PItem());
    }
  }

  @override
  void dispose() {
    for (final i in _items) {
      i.dispose();
    }
    _supplier.dispose();
    _paid.dispose();
    _notes.dispose();
    super.dispose();
  }

  double get _total => _items.fold(0.0, (a, i) => a + i.total);

  void _save() {
    final app = context.read<AppState>();
    final items = _items
        .where((i) => i.name.text.trim().isNotEmpty && parseNum(i.qty.text) > 0)
        .map((i) => PurchaseItem(
            i.name.text.trim(), parseNum(i.qty.text), parseNum(i.cost.text)))
        .toList();
    if (items.isEmpty) {
      toast(context, tr('addAnItem'));
      return;
    }
    final e = widget.existing;
    app.savePurchase(
        Purchase(
          id: e?.id ?? '',
          supplier: _supplier.text.trim(),
          notes: _notes.text.trim(),
          date: _date,
          items: items,
          paidAmount: parseNum(_paid.text).clamp(0, double.infinity).toDouble(),
          createdAt: e?.createdAt,
        ),
        old: e);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final cur = app.company!.currency;
    final cs = Theme.of(context).colorScheme;
    final suppliers = app.purchases
        .map((p) => p.supplier.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    final paid = parseNum(_paid.text).clamp(0, double.infinity).toDouble();

    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null
              ? tr('newPurchase')
              : tr('editPurchase'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(tr('purchaseHint'),
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          Labeled(
            tr('supplier'),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: _supplier.text),
              optionsBuilder: (v) => suppliers.where((n) =>
                  n.toLowerCase().contains(v.text.trim().toLowerCase()) &&
                  n != v.text.trim()),
              onSelected: (v) => _supplier.text = v,
              fieldViewBuilder: (ctx, ctrl, focus, _) => TextField(
                controller: ctrl,
                focusNode: focus,
                onChanged: (v) => _supplier.text = v,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.all(12),
            child: InkWell(
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => _date = d);
              },
              child: Row(children: [
                const Icon(Icons.event),
                const SizedBox(width: 8),
                Text(fmtDate(_date),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          for (var n = 0; n < _items.length; n++) _itemCard(n, app, cur, cs),
          TextButton.icon(
            onPressed: () => setState(() => _items.add(_PItem())),
            icon: const Icon(Icons.add),
            label: Text(tr('addLine')),
          ),
          const SizedBox(height: 8),
          SectionCard(
            child: Column(children: [
              Row(children: [
                Expanded(
                    child: Text(tr('grandTotal'),
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                Text(money(_total, cur),
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 20,
                        color: cs.primary)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Text(tr('paidToSupplier'))),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _paid,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.center,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Text(tr('amountDueShort'))),
                Text(
                    money(
                        (_total - paid).clamp(0, double.infinity).toDouble(), cur),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ]),
          ),
          const SizedBox(height: 12),
          Labeled(tr('notes'), TextField(controller: _notes, maxLines: 3)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: Text(tr('save')),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _itemCard(int n, AppState app, String cur, ColorScheme cs) {
    final it = _items[n];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: RawAutocomplete<Product>(
              textEditingController: it.name,
              focusNode: it.focus,
              displayStringForOption: (p) => p.name,
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                final list = app.products
                    .where((p) =>
                        q.isEmpty ||
                        p.name.toLowerCase().contains(q) ||
                        p.code.toLowerCase().contains(q))
                    .toList();
                if (list.length == 1 && list.first.name.toLowerCase() == q) {
                  return const <Product>[];
                }
                return list.take(8);
              },
              onSelected: (p) => setState(() {
                if (it.cost.text.trim().isEmpty && p.cost > 0) {
                  it.cost.text = fmtNum(p.cost).replaceAll(',', '');
                }
              }),
              fieldViewBuilder: (ctx, ctrl, focus, _) => TextField(
                controller: ctrl,
                focusNode: focus,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                    hintText: tr('description'), fillColor: cs.surface),
              ),
              optionsViewBuilder: (ctx, onSelected, options) => Align(
                alignment: AlignmentDirectional.topStart,
                child: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints:
                        const BoxConstraints(maxWidth: 320, maxHeight: 240),
                    child: ListView(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      children: [
                        for (final p in options)
                          ListTile(
                            dense: true,
                            title: Text(p.name),
                            subtitle: Text(
                                '${p.code.isEmpty ? '' : '${p.code} · '}${tr('inStock', [fmtNum(p.stock)])}',
                                style: const TextStyle(fontSize: 11)),
                            onTap: () => onSelected(p),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_items.length > 1)
            IconButton(
              icon: Icon(Icons.close, color: cs.error),
              onPressed: () => setState(() => _items.removeAt(n).dispose()),
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: it.qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('qty'), fillColor: cs.surface),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: it.cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              onChanged: (_) => setState(() {}),
              decoration:
                  InputDecoration(labelText: tr('unitCost'), fillColor: cs.surface),
            ),
          ),
          const SizedBox(width: 8),
          Text(money(it.total, cur),
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ]),
    );
  }
}
