// lib/features/expenses/expense_form_screen.dart
import 'dart:convert';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/decimal_utils.dart';
import '../../core/widgets/shared_widgets.dart';

class _ExpenseLineItem {
  final String? productId;
  final String productName;
  double unitCost;
  int quantity;

  _ExpenseLineItem({
    this.productId,
    required this.productName,
    required this.unitCost,
    this.quantity = 1,
  });

  bool get isInventory => productId != null && productId!.isNotEmpty;
  double get subtotal => DecimalUtils.roundMoney(unitCost * quantity);

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'productName': productName,
        'unitCost': unitCost,
        'quantity': quantity,
        'subtotal': subtotal,
      };

  factory _ExpenseLineItem.fromJson(Map<String, dynamic> json) =>
      _ExpenseLineItem(
        productId: json['productId']?.toString(),
        productName: json['productName']?.toString() ?? '',
        unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0.0,
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      );
}

class ExpenseFormScreen extends ConsumerStatefulWidget {
  final String? expenseId;
  const ExpenseFormScreen({super.key, this.expenseId});

  @override
  ConsumerState<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends ConsumerState<ExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _category = 'Suministros';
  String? _selectedSupplierId;
  String _status = 'paid';
  DateTime _date = DateTime.now();
  bool _isLoading = false;
  final List<_ExpenseLineItem> _items = [];
  final Map<String, int> _originalInventoryQty = {};

  final List<String> _categories = [
    'Suministros',
    'Servicios Públicos',
    'Alquiler',
    'Salarios',
    'Mantenimiento',
    'Transporte',
    'Impuestos',
    'Otros'
  ];

  bool get _isEdit => widget.expenseId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _loadExpense();
    }
  }

  Future<void> _loadExpense() async {
    setState(() => _isLoading = true);
    try {
      final db = ref.read(databaseProvider);
      final exp = await db.expensesDao.getById(widget.expenseId!);
      if (exp == null || !mounted) return;

      final loadedItems = <_ExpenseLineItem>[];
      _originalInventoryQty.clear();

      if (exp.itemsJson != null && exp.itemsJson!.isNotEmpty) {
        try {
          final decoded = jsonDecode(exp.itemsJson!) as List<dynamic>;
          for (final raw in decoded) {
            final item =
                _ExpenseLineItem.fromJson(raw as Map<String, dynamic>);
            loadedItems.add(item);
            if (item.isInventory) {
              _originalInventoryQty[item.productId!] =
                  (_originalInventoryQty[item.productId!] ?? 0) +
                      item.quantity;
            }
          }
        } catch (_) {}
      }

      setState(() {
        _amountCtrl.text = exp.amount.toStringAsFixed(2);
        _descCtrl.text = exp.description;
        _category =
            _categories.contains(exp.category) ? exp.category : 'Otros';
        _selectedSupplierId = exp.supplierId;
        _status = exp.status;
        _date = exp.date;
        _items
          ..clear()
          ..addAll(loadedItems);
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _syncAmountFromItems() {
    if (_items.isEmpty) return;
    final total = _items.fold<double>(0.0, (s, i) => s + i.subtotal);
    _amountCtrl.text = DecimalUtils.roundMoney(total).toStringAsFixed(2);
    if (_descCtrl.text.trim().isEmpty) {
      _descCtrl.text = _items.length == 1
          ? 'Compra: ${_items.first.productName}'
          : 'Compra de ${_items.length} suministros';
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _addSupplyFromInventory(List<Product> products) async {
    Product? chosen;
    final costCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');

    final line = await showDialog<_ExpenseLineItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Comprar Artículo de Inventario'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<Product>(
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Producto / Suministro *',
                  ),
                  initialValue: chosen,
                  items: products
                      .map((p) => DropdownMenuItem(
                            value: p,
                            child: Text('${p.name} (Stock: ${p.stock})'),
                          ))
                      .toList(),
                  onChanged: (p) {
                    setDialogState(() {
                      chosen = p;
                      if (p != null) {
                        final defaultCost = p.cost > 0 ? p.cost : p.price;
                        costCtrl.text = defaultCost.toStringAsFixed(2);
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: costCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Costo unitario *',
                          prefixText: '\$ ',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Cantidad *',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (chosen == null) return;
                final unitCost = DecimalUtils.parse(costCtrl.text) ?? 0.0;
                final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                if (unitCost < 0 || qty <= 0) return;

                Navigator.pop(
                  ctx,
                  _ExpenseLineItem(
                    productId: chosen!.id,
                    productName: chosen!.name,
                    unitCost: DecimalUtils.roundMoney(unitCost),
                    quantity: qty,
                  ),
                );
              },
              child: const Text('Agregar al Gasto'),
            ),
          ],
        ),
      ),
    );

    if (line != null && mounted) {
      setState(() {
        final idx =
            _items.indexWhere((i) => i.productId == line.productId && i.isInventory);
        if (idx >= 0) {
          _items[idx].quantity += line.quantity;
          _items[idx].unitCost = line.unitCost;
        } else {
          _items.add(line);
        }
        _syncAmountFromItems();
      });
    }
  }

  Future<void> _addManualSupplyLine() async {
    final nameCtrl = TextEditingController();
    final costCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');

    final line = await showDialog<_ExpenseLineItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Agregar Concepto de Gasto'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Concepto / Suministro *',
                  hintText: 'Ej. Fundas, papel térmico, transporte',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: costCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Costo unitario *',
                        prefixText: '\$ ',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Cant.'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final cost = DecimalUtils.parse(costCtrl.text) ?? 0.0;
              final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
              if (name.isEmpty || cost <= 0 || qty <= 0) return;

              Navigator.pop(
                ctx,
                _ExpenseLineItem(
                  productName: name,
                  unitCost: DecimalUtils.roundMoney(cost),
                  quantity: qty,
                ),
              );
            },
            child: const Text('Agregar'),
          ),
        ],
      ),
    );

    if (line != null && mounted) {
      setState(() {
        _items.add(line);
        _syncAmountFromItems();
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      final db = ref.read(databaseProvider);
      final bId = ref.read(currentBusinessIdProvider);
      final id = widget.expenseId ?? const Uuid().v4();
      final now = DateTime.now();

      final parsedAmount = DecimalUtils.roundMoney(
        DecimalUtils.parse(_amountCtrl.text) ??
            _items.fold<double>(0.0, (s, i) => s + i.subtotal),
      );
      final encodedItems = _items.isEmpty
          ? null
          : jsonEncode(_items.map((e) => e.toJson()).toList());

      // Compute inventory stock deltas (newQty - oldQty)
      final newInventoryQty = <String, int>{};
      for (final item in _items) {
        if (item.isInventory) {
          newInventoryQty[item.productId!] =
              (newInventoryQty[item.productId!] ?? 0) + item.quantity;
        }
      }
      final allProductIds = {
        ..._originalInventoryQty.keys,
        ...newInventoryQty.keys,
      };

      for (final pid in allProductIds) {
        final delta =
            (newInventoryQty[pid] ?? 0) - (_originalInventoryQty[pid] ?? 0);
        if (delta != 0) {
          await db.productsDao.adjustStock(
            pid,
            delta,
            clampAtZero: true,
          );
        }
      }

      final companion = ExpensesCompanion(
        id: drift.Value(id),
        amount: drift.Value(parsedAmount),
        description: drift.Value(_descCtrl.text.trim()),
        category: drift.Value(_category),
        supplierId: drift.Value(_selectedSupplierId),
        itemsJson: drift.Value(encodedItems),
        status: drift.Value(_status),
        date: drift.Value(_date),
        businessId: drift.Value(bId),
        updatedAt: drift.Value(now),
      );

      if (_isEdit) {
        await db.expensesDao.updateExpense(companion);
      } else {
        await db.expensesDao.insertExpense(companion);
      }

      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsStreamProvider).value ?? [];
    final suppliers = ref.watch(suppliersStreamProvider).value ?? [];
    final currencyFmt = ref.watch(currencyFormatterProvider);
    final validSupplierId =
        suppliers.any((s) => s.id == _selectedSupplierId)
            ? _selectedSupplierId
            : null;

    return LoadingOverlay(
      isLoading: _isLoading,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEdit ? 'Editar Gasto / Compra' : 'Nuevo Gasto / Compra'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => context.pop(),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.2)),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.money_off_rounded,
                            size: 38, color: AppColors.error),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _amountCtrl,
                          readOnly: _items.isNotEmpty,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              color: AppColors.error),
                          decoration: InputDecoration(
                            hintText: '0.00',
                            prefixText: '${currencyFmt.currencySymbol} ',
                            border: InputBorder.none,
                            helperText: _items.isNotEmpty
                                ? 'Calculado automáticamente según los artículos'
                                : null,
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Requerido';
                            final parsed = DecimalUtils.parse(v);
                            if (parsed == null || parsed <= 0) {
                              return 'Monto inválido';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Supplies / Inventory purchase lines (inverse invoice behavior)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(16),
                      border:
                          Border.all(color: Theme.of(context).dividerColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.inventory_2_rounded,
                                color: AppColors.primary, size: 20),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Artículos / Suministros (Opcional)',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Los artículos vinculados al inventario sumarán automáticamente su stock al guardar.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: products.isEmpty
                                  ? null
                                  : () => _addSupplyFromInventory(products),
                              icon: const Icon(Icons.add_box_rounded, size: 18),
                              label: const Text('Sumar al Inventario'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _addManualSupplyLine,
                              icon: const Icon(Icons.receipt_long_rounded,
                                  size: 18),
                              label: const Text('Concepto Manual'),
                            ),
                          ],
                        ),
                        if (_items.isNotEmpty) ...[
                          const Divider(height: 24),
                          ..._items.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final item = entry.value;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                radius: 18,
                                backgroundColor: item.isInventory
                                    ? AppColors.success.withValues(alpha: 0.15)
                                    : Colors.grey.withValues(alpha: 0.15),
                                child: Icon(
                                  item.isInventory
                                      ? Icons.add_business_rounded
                                      : Icons.receipt_rounded,
                                  size: 18,
                                  color: item.isInventory
                                      ? AppColors.success
                                      : Colors.grey,
                                ),
                              ),
                              title: Text(item.productName,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14)),
                              subtitle: Text(
                                '${item.quantity} x ${currencyFmt.format(item.unitCost)}'
                                '${item.isInventory ? ' (+${item.quantity} stock)' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    currencyFmt.format(item.subtotal),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded,
                                        color: AppColors.error, size: 18),
                                    onPressed: () {
                                      setState(() {
                                        _items.removeAt(idx);
                                        if (_items.isNotEmpty) {
                                          _syncAmountFromItems();
                                        }
                                      });
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  TextFormField(
                    controller: _descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Descripción del gasto',
                      prefixIcon: Icon(Icons.description_rounded),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Requerido' : null,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(
                      labelText: 'Categoría',
                      prefixIcon: Icon(Icons.category_rounded),
                    ),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setState(() => _category = v!),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    initialValue: validSupplierId,
                    decoration: const InputDecoration(
                      labelText: 'Proveedor (Opcional)',
                      prefixIcon: Icon(Icons.business_rounded),
                    ),
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('Gasto General')),
                      ...suppliers.map((s) => DropdownMenuItem(
                            value: s.id,
                            child: Text(s.name),
                          )),
                    ],
                    onChanged: (v) => setState(() => _selectedSupplierId = v),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_today_rounded,
                        color: AppColors.primary),
                    title: Text(
                      'Fecha: ${DateFormat('dd/MM/yyyy HH:mm').format(_date)}',
                    ),
                    trailing: const Icon(Icons.edit_calendar_rounded),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _date = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                            _date.hour,
                            _date.minute,
                          );
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Compra a Crédito'),
                    subtitle: const Text(
                        'El gasto se marcará como pendiente de pago.'),
                    value: _status == 'pending',
                    onChanged: (v) =>
                        setState(() => _status = v ? 'pending' : 'paid'),
                    secondary: Icon(
                      _status == 'pending'
                          ? Icons.timer_outlined
                          : Icons.check_circle_outline,
                      color: _status == 'pending'
                          ? AppColors.warning
                          : AppColors.success,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 52,
                    child: GradientButton(
                      label: _isEdit ? 'Guardar Cambios' : 'Registrar Gasto',
                      icon: Icons.check_circle_outline_rounded,
                      onTap: _save,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
