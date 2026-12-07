// lib/features/inventory/product_form_screen.dart
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/decimal_utils.dart';
import '../../core/widgets/shared_widgets.dart';
import 'package:simple_barcode_scanner/simple_barcode_scanner.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  final String? productId;
  const ProductFormScreen({super.key, this.productId});

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _sku = TextEditingController();
  final _price = TextEditingController();
  final _cost = TextEditingController();
  final _stock = TextEditingController();
  final _minStock = TextEditingController();
  final _description = TextEditingController();
  final _brand = TextEditingController();
  final _subCategory = TextEditingController();
  String _unit = 'unidad';
  String? _categoryId;
  double _taxRate = 0.18;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.productId != null) _loadProduct();
  }

  Future<void> _loadProduct() async {
    final db = ref.read(databaseProvider);
    final p = await db.productsDao.getById(widget.productId!);
    if (p != null && mounted) {
      setState(() {
        _name.text = p.name;
        _sku.text = p.sku ?? '';
        _price.text = p.price.toString();
        _cost.text = p.cost.toString();
        _stock.text = p.stock.toString();
        _minStock.text = p.minStock.toString();
        _description.text = p.description ?? '';
        _brand.text = p.brand ?? '';
        _subCategory.text = p.subCategory ?? '';
        _unit = p.unit;
        _categoryId = p.categoryId;
        _taxRate = p.taxRate;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final db = ref.read(databaseProvider);
      final bId = ref.read(currentBusinessIdProvider);
      final id = widget.productId ?? const Uuid().v4();

      final companion = ProductsCompanion(
        id: drift.Value(id),
        name: drift.Value(_name.text.trim()),
        sku: drift.Value(_sku.text.trim().isEmpty ? null : _sku.text.trim()),
        price: drift.Value(DecimalUtils.roundMoney(DecimalUtils.parse(_price.text) ?? 0)),
        cost: drift.Value(DecimalUtils.roundMoney(DecimalUtils.parse(_cost.text) ?? 0)),
        stock: drift.Value(int.tryParse(_stock.text) ?? 0),
        minStock: drift.Value(int.tryParse(_minStock.text) ?? 5),
        description: drift.Value(_description.text.isEmpty
            ? null
            : _description.text),
        unit: drift.Value(_unit),
        categoryId: drift.Value(_categoryId),
        brand: drift.Value(_brand.text.isEmpty ? null : _brand.text),
        subCategory: drift.Value(_subCategory.text.isEmpty ? null : _subCategory.text),
        taxRate: drift.Value(_taxRate),
        businessId: drift.Value(bId),
        updatedAt: drift.Value(DateTime.now()),
      );
      await db.productsDao.upsert(companion);
      
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al guardar: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.productId != null;
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final validCategoryId =
        categories.any((c) => c.id == _categoryId) ? _categoryId : null;
    return LoadingOverlay(
      isLoading: _isLoading,
      child: Scaffold(
        appBar: AppBar(
          title: Text(isEdit ? 'Editar Producto' : 'Nuevo Producto'),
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
                  _buildSection('Información Básica', [
                    _buildField(
                      'Nombre del producto *', 
                      _name,
                      action: TextInputAction.next,
                      validator: (v) => v!.isEmpty ? 'Requerido' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(child: _buildField('Código SKU', _sku, action: TextInputAction.next)),
                        const SizedBox(width: 12),
                        IconButton(
                          onPressed: () async {
                            var res = await SimpleBarcodeScanner.scanBarcode(
                              context,
                              barcodeAppBar: const BarcodeAppBar(
                                appBarTitle: 'Escanear Código',
                                centerTitle: false,
                                enableBackButton: true,
                                backButtonIcon: Icon(Icons.arrow_back_ios),
                              ),
                              isShowFlashIcon: true,
                              delayMillis: 500,
                            );
                            if (res is String && res != '-1') {
                              setState(() => _sku.text = res);
                            }
                          },
                          icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary, size: 28),
                          tooltip: 'Escanear Código',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: _buildField('Marca', _brand, action: TextInputAction.next)),
                      const SizedBox(width: 12),
                      Expanded(child: _buildField('Sub-Categoría', _subCategory, action: TextInputAction.next)),
                    ]),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: validCategoryId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Categoría',
                        prefixIcon: Icon(Icons.category_rounded, size: 20),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Sin categoría'),
                        ),
                        ...categories.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text('${c.icon} ${c.name}'),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _categoryId = v),
                    ),
                    const SizedBox(height: 12),
                    _buildField('Descripción', _description, maxLines: 3, action: TextInputAction.next),
                  ]),
                  const SizedBox(height: 20),
                  _buildSection('Precios', [
                    Row(children: [
                      Expanded(
                        child: _buildField(
                          'Precio de Venta *', 
                          _price,
                          prefix: '\$',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          action: TextInputAction.next,
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Requerido';
                            if (DecimalUtils.parse(v) == null) return 'Número inválido';
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildField(
                          'Costo', 
                          _cost,
                          prefix: '\$',
                          action: TextInputAction.next,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<double>(
                      initialValue: _taxRate,
                      decoration: const InputDecoration(
                        labelText: 'Tasa de ITBIS',
                        prefixIcon: Icon(Icons.percent_rounded, size: 20),
                      ),
                      items: const [
                        DropdownMenuItem(value: 0.18, child: Text('ITBIS Normal (18%)')),
                        DropdownMenuItem(value: 0.16, child: Text('ITBIS Reducido (16%)')),
                        DropdownMenuItem(value: 0.08, child: Text('ITBIS Reducido (8%)')),
                        DropdownMenuItem(value: 0.0, child: Text('Exento (0%)')),
                      ],
                      onChanged: (v) => setState(() => _taxRate = v!),
                    ),
                  ]),
                  const SizedBox(height: 20),
                  _buildSection('Inventario', [
                    Row(children: [
                      Expanded(
                        child: _buildField(
                          'Stock actual *', 
                          _stock,
                          keyboardType: TextInputType.number,
                          action: TextInputAction.next,
                          validator: (v) => v!.isEmpty ? 'Requerido' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildField(
                      'Stock mínimo', 
                      _minStock,
                      action: TextInputAction.done,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _unit,
                  decoration: const InputDecoration(labelText: 'Unidad'),
                  items: ['unidad', 'kg', 'g', 'lt', 'ml', 'caja', 'paquete']
                      .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                      .toList(),
                  onChanged: (v) => setState(() => _unit = v!),
                ),
              ]),
              const SizedBox(height: 32),
              SizedBox(
                height: 52,
                child: GradientButton(
                  label: isEdit ? 'Guardar Cambios' : 'Crear Producto',
                  icon: isEdit ? Icons.save_rounded : Icons.add_rounded,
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

  Widget _buildSection(String title, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(color: AppColors.primary)),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    String? prefix,
    TextInputType? keyboardType,
    TextInputAction? action,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
      textInputAction: action,
      decoration: InputDecoration(
        labelText: label,
        prefixText: prefix,
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _sku.dispose();
    _price.dispose();
    _cost.dispose();
    _stock.dispose();
    _minStock.dispose();
    _description.dispose();
    _brand.dispose();
    _subCategory.dispose();
    super.dispose();
  }
}
