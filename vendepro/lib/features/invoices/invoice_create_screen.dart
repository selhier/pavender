// lib/features/invoices/invoice_create_screen.dart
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
import '../../core/utils/dr_utils.dart';
import 'package:simple_barcode_scanner/simple_barcode_scanner.dart';

class _CartItem {
  final String id;
  final String name;
  final double unitPrice;
  final bool isService;
  final int minStock;
  int quantity;
  double discount;
  final double taxRate;

  _CartItem({
    required this.id,
    required this.name,
    required this.unitPrice,
    this.isService = false,
    this.minStock = 5,
    this.quantity = 1,
    this.discount = 0,
    required this.taxRate,
  });

  double get subtotal =>
      DecimalUtils.roundMoney(unitPrice * quantity * (1 - discount / 100));

  double itemTaxAmountFor(bool applyItbis, double defaultTaxRate) {
    if (!applyItbis) return 0.0;
    final rate = isService ? defaultTaxRate : taxRate;
    return DecimalUtils.roundMoney(subtotal * rate);
  }
}

class InvoiceCreateScreen extends ConsumerStatefulWidget {
  final String? invoiceId;
  const InvoiceCreateScreen({super.key, this.invoiceId});
  @override
  ConsumerState<InvoiceCreateScreen> createState() =>
      _InvoiceCreateScreenState();
}

class _InvoiceCreateScreenState extends ConsumerState<InvoiceCreateScreen> {
  final List<_CartItem> _cart = [];
  final Map<String, int> _originalInventoryQty = {};
  Invoice? _editingInvoice;
  dynamic _selectedCustomer;
  String _paymentMethod = 'cash';
  final _notesCtrl = TextEditingController();
  final _taxIdCtrl = TextEditingController();
  bool _isLoading = false;
  bool _isValidatingRnc = false;
  bool _applyItbis = true;
  String _productSearch = '';
  String? _selectedCategoryId;
  String _currency = 'DOP';
  final _exchangeRateCtrl = TextEditingController(text: '1.0');
  String? _ncfType; // DR Localization

  bool get _isEdit => widget.invoiceId != null;

  double get _subtotal =>
      DecimalUtils.roundMoney(_cart.fold(0.0, (s, i) => s + i.subtotal));

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _loadExistingInvoice();
    }
  }

  Future<void> _loadExistingInvoice() async {
    setState(() => _isLoading = true);
    try {
      final db = ref.read(databaseProvider);
      final inv = await db.invoicesDao.getById(widget.invoiceId!);
      if (inv == null || !mounted) return;
      final items = await db.invoicesDao.getItems(inv.id);
      final customer = inv.customerId != null
          ? await db.customersDao.getById(inv.customerId!)
          : null;

      _originalInventoryQty.clear();
      final loadedCart = <_CartItem>[];
      for (final item in items) {
        final isService = item.productId.startsWith('service_');
        final prod =
            isService ? null : await db.productsDao.getById(item.productId);
        if (!isService) {
          _originalInventoryQty[item.productId] =
              (_originalInventoryQty[item.productId] ?? 0) + item.quantity;
        }
        final inferredRate = item.subtotal > 0 && item.taxAmount > 0
            ? (item.taxAmount / item.subtotal)
            : (prod?.taxRate ?? 0.18);
        loadedCart.add(_CartItem(
          id: item.productId,
          name: item.productName,
          unitPrice: item.unitPrice,
          isService: isService || prod == null,
          minStock: prod?.minStock ?? 5,
          quantity: item.quantity,
          discount: item.discount,
          taxRate: prod?.taxRate ?? inferredRate,
        ));
      }

      if (!mounted) return;
      setState(() {
        _editingInvoice = inv;
        _selectedCustomer = customer ??
            ((inv.customerName != null && inv.customerName != 'Cliente general')
                ? (name: inv.customerName!, id: inv.customerId)
                : null);
        _paymentMethod = inv.paymentMethod;
        _currency = inv.currency;
        _exchangeRateCtrl.text = inv.exchangeRate.toString();
        _ncfType = inv.ncfType;
        _taxIdCtrl.text = inv.customerTaxId ?? '';
        _notesCtrl.text = inv.notes ?? '';
        _applyItbis = inv.taxAmount > 0;
        _cart
          ..clear()
          ..addAll(loadedCart);
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsStreamProvider).value ?? [];
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final business = ref.watch(businessProvider).valueOrNull;
    final cardFeePct = ref.watch(cardFeeProvider).value ?? 0.0;
    final isMobile = MediaQuery.of(context).size.width < 768;
    final defaultTaxRate =
        (business != null && business.taxRate > 0) ? business.taxRate / 100.0 : 0.18;
    double totalTaxAmount = DecimalUtils.roundMoney(
      _cart.fold(0.0, (s, i) => s + i.itemTaxAmountFor(_applyItbis, defaultTaxRate)),
    );
    double fee = _paymentMethod == 'card'
        ? DecimalUtils.roundMoney((_subtotal + totalTaxAmount) * (cardFeePct / 100.0))
        : 0.0;
    double finalTotal =
        DecimalUtils.roundMoney(_subtotal + totalTaxAmount + fee);

    final width = MediaQuery.of(context).size.width;
    Widget cartPanel = Container(
      width: isMobile ? double.infinity : (width * 0.3).clamp(320.0, 450.0),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(left: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: _CustomerSelector(
              selected: _selectedCustomer,
              onSelect: (c) => setState(() => _selectedCustomer = c),
            ),
          ),
          const Divider(height: 1),
          // Cart items
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Selecciona productos o agrega un servicio',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey)),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => _showAddServiceDialog(defaultTaxRate),
                            icon: const Icon(Icons.miscellaneous_services_rounded, size: 18),
                            label: const Text('Agregar Servicio'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: _cart.length,
                    itemBuilder: (_, i) => _CartItemTile(
                      item: _cart[i],
                      onRemove: () => setState(() => _cart.removeAt(i)),
                      onQuantityChange: (q) =>
                          setState(() => _cart[i].quantity = q),
                      onDiscountChange: (d) =>
                          setState(() => _cart[i].discount = d),
                    ),
                  ),
          ),
          const Divider(height: 1),
          // Scrollable summary / actions section
          Flexible(
            child: Scrollbar(
              thumbVisibility: true,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Aplicar ITBIS',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _applyItbis ? 'Impuesto incluido en cálculo' : 'Factura exenta (0%)',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    value: _applyItbis,
                    onChanged: (v) => setState(() => _applyItbis = v),
                  ),
                  const SizedBox(height: 4),
                  _SummaryRow('Subtotal', '\$${_subtotal.toStringAsFixed(2)}'),
                  _SummaryRow(
                    _applyItbis ? 'ITBIS / Impuesto' : 'ITBIS (Exento)',
                    '\$${totalTaxAmount.toStringAsFixed(2)}',
                  ),
                  if (_paymentMethod == 'card' && fee > 0)
                    _SummaryRow('Comisión Tarjeta', '\$${fee.toStringAsFixed(2)}'),
                  const Divider(),
                  _SummaryRow('TOTAL', '\$${finalTotal.toStringAsFixed(2)}', isTotal: true),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _currency,
                          decoration: const InputDecoration(
                            labelText: 'Moneda',
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'DOP', child: Text('DOP (RD\$)')),
                            DropdownMenuItem(value: 'USD', child: Text('USD (US\$)')),
                          ],
                          onChanged: (v) => setState(() => _currency = v!),
                        ),
                      ),
                      if (_currency == 'USD') ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            controller: _exchangeRateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Tasa RD\$',
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _paymentMethod,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Método de pago',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('💵 Efectivo')),
                      DropdownMenuItem(value: 'card', child: Text('💳 Tarjeta')),
                      DropdownMenuItem(
                          value: 'transfer', child: Text('🏦 Transferencia')),
                    ],
                    onChanged: (v) => setState(() => _paymentMethod = v!),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: _ncfType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Tipo de Comprobante (RD)',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Sin Comprobante')),
                      ...DRUtils.ncfTypes.entries.map((e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          )),
                    ],
                    onChanged: (v) => setState(() => _ncfType = v),
                  ),
                  const SizedBox(height: 12),
                  if (_ncfType != null) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _taxIdCtrl,
                            decoration: const InputDecoration(
                              labelText: 'RNC / Cédula',
                              hintText: 'Ej. 131996035',
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                            ),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: _isValidatingRnc ? null : _lookupRNC,
                          icon: _isValidatingRnc
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.search_rounded),
                          tooltip: 'Validar RNC en DGII',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: GradientButton(
                      label: _isEdit ? 'Guardar Cambios' : 'Emitir Factura',
                      icon: Icons.receipt_rounded,
                      onTap: _cart.isEmpty
                          ? null
                          : () => _save(
                                finalTotal,
                                totalTaxAmount,
                                fee,
                                defaultTaxRate,
                              ),
                      isLoading: _isLoading,
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
        ],
      ),
    );

    Widget bodyContent = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: AppSearchBar(
                  hint: 'Buscar producto...',
                  onChanged: (v) => setState(() => _productSearch = v),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.qr_code_scanner_rounded,
                        color: AppColors.primary),
                    onPressed: () async {
                      var res = await SimpleBarcodeScanner.scanBarcode(
                        context,
                        barcodeAppBar: const BarcodeAppBar(
                          appBarTitle: 'Escanear Producto',
                          centerTitle: false,
                          enableBackButton: true,
                          backButtonIcon: Icon(Icons.arrow_back_ios),
                        ),
                        isShowFlashIcon: true,
                        delayMillis: 500,
                      );
                      if (res is String && res != '-1') {
                        final p =
                            products.where((p) => p.sku == res).firstOrNull;
                        if (p != null) {
                          _addToCart(p);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text('Agregado: ${p.name}'),
                                backgroundColor: AppColors.success),
                          );
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Producto no encontrado'),
                                backgroundColor: AppColors.error),
                          );
                        }
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: () => _showAddServiceDialog(defaultTaxRate),
                icon: const Icon(Icons.miscellaneous_services_rounded, size: 18),
                label: Text(isMobile ? 'Servicio' : 'Agregar Servicio'),
              ),
            ],
          ),
        ),
        if (categories.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: const Text('Todas'),
                    selected: _selectedCategoryId == null,
                    onSelected: (_) => setState(() => _selectedCategoryId = null),
                  ),
                ),
                ...categories.map((c) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text('${c.icon} ${c.name}'),
                        selected: _selectedCategoryId == c.id,
                        onSelected: (selected) => setState(
                          () => _selectedCategoryId = selected ? c.id : null,
                        ),
                      ),
                    )),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisExtent: 110,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: _filteredProducts(products).length,
            itemBuilder: (_, i) {
              final p = _filteredProducts(products)[i];
              final inCart = _cart.any((c) => c.id == p.id);
              return GestureDetector(
                onTap: () => _addToCart(p),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: inCart
                        ? AppColors.primary.withValues(alpha: 0.15)
                        : Theme.of(context).cardTheme.color,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: inCart
                          ? AppColors.primary
                          : Theme.of(context).dividerColor,
                      width: inCart ? 2 : 1,
                    ),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Icon(Icons.inventory_2_rounded,
                              color: AppColors.primary, size: 20),
                          if (inCart)
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                color: AppColors.primary,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.check_rounded,
                                  color: Colors.white, size: 12),
                            ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        p.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '\$${p.price.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 14),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );

    return Scaffold(
      endDrawer: isMobile ? Drawer(child: cartPanel) : null,
      appBar: AppBar(
        title: Text(_isEdit ? 'Editar Factura' : 'Nueva Factura'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
        actions: [
          if (isMobile)
            Builder(
              builder: (context) => IconButton(
                icon: Badge(
                  label: Text(_cart.length.toString()),
                  isLabelVisible: _cart.isNotEmpty,
                  child: const Icon(Icons.shopping_cart_rounded),
                ),
                onPressed: () => Scaffold.of(context).openEndDrawer(),
              ),
            ),
          if (!isMobile && _cart.isNotEmpty)
            TextButton.icon(
              onPressed: () =>
                  _save(finalTotal, totalTaxAmount, fee, defaultTaxRate),
              icon: const Icon(Icons.check_rounded, color: AppColors.success),
              label: Text(_isEdit ? 'Guardar' : 'Emitir',
                  style: const TextStyle(
                      color: AppColors.success, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
      body: LoadingOverlay(
        isLoading: _isLoading,
        child: isMobile 
            ? bodyContent 
            : Row(
                children: [
                  Expanded(child: bodyContent),
                  cartPanel,
                ],
              ),
      ),
    );
  }

  List _filteredProducts(List products) {
    return products.where((p) {
      final matchesCat =
          _selectedCategoryId == null || p.categoryId == _selectedCategoryId;
      if (!matchesCat) return false;
      if (_productSearch.isEmpty) return true;
      final q = _productSearch.toLowerCase();
      return (p.name as String).toLowerCase().contains(q) ||
          ((p.sku as String?)?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  void _addToCart(dynamic product) {
    setState(() {
      final idx = _cart.indexWhere((c) => !c.isService && c.id == product.id);
      if (idx >= 0) {
        _cart[idx].quantity++;
      } else {
        _cart.add(_CartItem(
          id: product.id as String,
          name: product.name as String,
          unitPrice: product.price as double,
          minStock: product.minStock as int? ?? 5,
          taxRate: product.taxRate as double,
        ));
      }
    });
  }

  Future<void> _showAddServiceDialog(double defaultTaxRate) async {
    final descCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');

    final item = await showDialog<_CartItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Agregar Servicio / Concepto'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Descripción del servicio *',
                  hintText: 'Ej. Mantenimiento de equipo',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Precio *',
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
                        labelText: 'Cant.',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _applyItbis
                    ? 'Aplicará ITBIS (${(defaultTaxRate * 100).toStringAsFixed(0)}%) según el interruptor de la factura.'
                    : 'Factura exenta de ITBIS (puedes activarlo en el resumen).',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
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
              final name = descCtrl.text.trim();
              final price = DecimalUtils.parse(priceCtrl.text) ?? 0.0;
              final qty = int.tryParse(qtyCtrl.text.trim()) ?? 1;
              if (name.isEmpty || price <= 0 || qty <= 0) return;

              Navigator.pop(
                ctx,
                _CartItem(
                  id: 'service_${const Uuid().v4()}',
                  name: name,
                  unitPrice: DecimalUtils.roundMoney(price),
                  quantity: qty,
                  isService: true,
                  taxRate: defaultTaxRate,
                ),
              );
            },
            child: const Text('Agregar'),
          ),
        ],
      ),
    );

    if (item != null && mounted) {
      setState(() => _cart.add(item));
    }
  }

  Future<void> _lookupRNC() async {
    if (_taxIdCtrl.text.isEmpty) return;
    setState(() => _isValidatingRnc = true);
    try {
      final res = await ref.read(taxServiceProvider).lookupRNC(_taxIdCtrl.text);
      if (res != null) {
        setState(() {
          _taxIdCtrl.text = res['rnc'] ?? _taxIdCtrl.text;
          if (_selectedCustomer == null) {
            // For general customer, we update the name display for this invoice
            _selectedCustomer = (name: res['name'] ?? 'Cliente general', id: null);
          }
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('RNC Validado: ${res['name']}'),
              backgroundColor: AppColors.success,
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No se encontró información para este RNC'),
              backgroundColor: AppColors.error,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isValidatingRnc = false);
    }
  }

  Future<void> _save(
    double total,
    double taxAmount,
    double feeAmount,
    double defaultTaxRate,
  ) async {
    if (_cart.isEmpty) return;
    if (_ncfType != null && _taxIdCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('El RNC/Cédula es obligatorio para facturas con NCF'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    setState(() => _isLoading = true);
    try {
      final db = ref.read(databaseProvider);
      final bId = ref.read(currentBusinessIdProvider);
      final id = widget.invoiceId ?? const Uuid().v4();
      final invoiceNum = _editingInvoice?.invoiceNumber ??
          'FAC-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';

      String? ncf = _editingInvoice?.ncf;
      if (_ncfType != null && (ncf == null || _editingInvoice?.ncfType != _ncfType)) {
        ncf = await db.ncfDao.getNextNCF(bId, _ncfType!);
        if (ncf == null) {
          setState(() => _isLoading = false);
          // Auto-init dialog
          final confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Secuencia no encontrada'),
              content: Text(
                  'No tienes una secuencia activa para ${DRUtils.ncfTypes[_ncfType]}. ¿Deseas iniciar una automática desde el número 1 hasta el 10,000?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Configurar Manual')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Iniciar Automática')),
              ],
            ),
          );

          if (confirm == true) {
            setState(() => _isLoading = true);
            await db.ncfDao.upsert(NcfSequencesCompanion(
              id: drift.Value(const Uuid().v4()),
              type: drift.Value(_ncfType!),
              prefix: const drift.Value('B'),
              from: const drift.Value(1),
              to: const drift.Value(10000),
              lastUsed: const drift.Value(0),
              businessId: drift.Value(bId),
              isActive: const drift.Value(true),
            ));
            // Retry getNextNCF
            ncf = await db.ncfDao.getNextNCF(bId, _ncfType!);
          }

          if (ncf == null) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('No hay secuencias de NCF disponibles.')),
              );
            }
            return;
          }
        }
      } else if (_ncfType == null) {
        ncf = null;
      }

      final String status = _paymentMethod == 'credit' ? 'issued' : 'paid';
      final now = DateTime.now();
      final totalDiscount = DecimalUtils.roundMoney(
        _cart.fold<double>(
          0.0,
          (s, i) => s + (i.unitPrice * i.quantity - i.subtotal),
        ),
      );
      final exchangeRate = DecimalUtils.parse(_exchangeRateCtrl.text) ?? 1.0;

      if (_isEdit) {
        await db.invoicesDao.updateInvoice(InvoicesCompanion(
          id: drift.Value(id),
          invoiceNumber: drift.Value(invoiceNum),
          ncf: drift.Value(ncf),
          ncfType: drift.Value(_ncfType),
          customerId: drift.Value(_selectedCustomer?.id),
          customerName:
              drift.Value(_selectedCustomer?.name ?? 'Cliente general'),
          customerTaxId:
              drift.Value(_taxIdCtrl.text.isEmpty ? null : _taxIdCtrl.text),
          status: drift.Value(status),
          subtotal: drift.Value(_subtotal),
          taxAmount: drift.Value(taxAmount),
          discountAmount: drift.Value(totalDiscount),
          total: drift.Value(total),
          paymentMethod: drift.Value(_paymentMethod),
          currency: drift.Value(_currency),
          exchangeRate: drift.Value(exchangeRate),
          businessId: drift.Value(bId),
          notes: drift.Value(_notesCtrl.text.isEmpty ? null : _notesCtrl.text),
          updatedAt: drift.Value(now),
        ));

        final newCompanions = _cart
            .map((item) => InvoiceItemsCompanion(
                  id: drift.Value(const Uuid().v4()),
                  invoiceId: drift.Value(id),
                  productId: drift.Value(item.id),
                  productName: drift.Value(item.name),
                  unitPrice: drift.Value(item.unitPrice),
                  quantity: drift.Value(item.quantity),
                  discount: drift.Value(item.discount),
                  taxAmount: drift.Value(
                      item.itemTaxAmountFor(_applyItbis, defaultTaxRate)),
                  subtotal: drift.Value(item.subtotal),
                ))
            .toList();
        await db.invoicesDao.replaceItems(id, newCompanions);

        // Compute stock differences between original and edited cart
        final newInventoryQty = <String, int>{};
        final minStockById = <String, int>{};
        final nameById = <String, String>{};
        for (final item in _cart) {
          if (!item.isService) {
            newInventoryQty[item.id] =
                (newInventoryQty[item.id] ?? 0) + item.quantity;
            minStockById[item.id] = item.minStock;
            nameById[item.id] = item.name;
          }
        }
        final allProdIds = {
          ..._originalInventoryQty.keys,
          ...newInventoryQty.keys,
        };
        final List<String> lowStockItems = [];
        for (final pid in allProdIds) {
          final delta =
              (_originalInventoryQty[pid] ?? 0) - (newInventoryQty[pid] ?? 0);
          if (delta != 0) {
            final nextStock = await db.productsDao.adjustStock(pid, delta);
            if (delta < 0 && nextStock <= (minStockById[pid] ?? 5)) {
              lowStockItems.add(nameById[pid] ?? pid);
            }
          }
        }

        if (mounted) {
          context.pop();
        }
        return;
      }

      await db.invoicesDao.insertInvoice(InvoicesCompanion(
        id: drift.Value(id),
        invoiceNumber: drift.Value(invoiceNum),
        ncf: drift.Value(ncf),
        ncfType: drift.Value(_ncfType),
        customerId: drift.Value(_selectedCustomer?.id),
        customerName:
            drift.Value(_selectedCustomer?.name ?? 'Cliente general'),
        customerTaxId: drift.Value(_taxIdCtrl.text.isEmpty ? null : _taxIdCtrl.text),
        status: drift.Value(status),
        subtotal: drift.Value(_subtotal),
        taxAmount: drift.Value(taxAmount),
        discountAmount: drift.Value(totalDiscount),
        total: drift.Value(total),
        paymentMethod: drift.Value(_paymentMethod),
        currency: drift.Value(_currency),
        exchangeRate: drift.Value(exchangeRate),
        businessId: drift.Value(bId),
        notes: drift.Value(_notesCtrl.text.isEmpty ? null : _notesCtrl.text),
        createdAt: drift.Value(now),
        issuedAt: drift.Value(now),
        updatedAt: drift.Value(now),
      ));

      final List<String> lowStockItems = [];
      for (final item in _cart) {
        await db.invoicesDao.insertItem(InvoiceItemsCompanion(
          id: drift.Value(const Uuid().v4()),
          invoiceId: drift.Value(id),
          productId: drift.Value(item.id),
          productName: drift.Value(item.name),
          unitPrice: drift.Value(item.unitPrice),
          quantity: drift.Value(item.quantity),
          discount: drift.Value(item.discount),
          taxAmount: drift.Value(
              item.itemTaxAmountFor(_applyItbis, defaultTaxRate)),
          subtotal: drift.Value(item.subtotal),
        ));

        if (!item.isService) {
          // Decrease stock using relative delta so concurrent sales merge cleanly
          final nextStock = await db.productsDao.adjustStock(
            item.id,
            -item.quantity,
          );

          // Check for low stock alert
          if (nextStock <= item.minStock) {
            lowStockItems.add(item.name);
          }
        }
      }

      if (mounted) {
        if (lowStockItems.isNotEmpty) {
          await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                  const SizedBox(width: 8),
                  const Text('Alerta de Stock Bajo'),
                ],
              ),
              content: Text('Los siguientes productos han quedado bajo el mínimo y requieren reposición:\n\n• ${lowStockItems.join('\n• ')}'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Entendido'),
                ),
              ],
            ),
          );
        }
        
        if (mounted) {
          // Check for low NCF alert if NCF was used
          if (ncf != null && _ncfType != null) {
            final remaining = await db.ncfDao.getRemainingNCF(bId, _ncfType!);
            if (remaining < 10) {
              await showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.orange),
                      SizedBox(width: 8),
                      Text('NCF Agotándose'),
                    ],
                  ),
                  content: Text('Atención: Solo quedan $remaining números disponibles en la secuencia de ${DRUtils.ncfTypes[_ncfType]}. Por favor, solicite una nueva secuencia pronto.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido')),
                  ],
                ),
              );
            }
          }

          if (mounted) {
            context.pop();
            context.push('/invoices/$id');
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al emitir factura: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _taxIdCtrl.dispose();
    _exchangeRateCtrl.dispose();
    super.dispose();
  }
}

class _CartItemTile extends StatelessWidget {
  final _CartItem item;
  final VoidCallback onRemove;
  final ValueChanged<int> onQuantityChange;
  final ValueChanged<double> onDiscountChange;

  const _CartItemTile({
    required this.item,
    required this.onRemove,
    required this.onQuantityChange,
    required this.onDiscountChange,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(item.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 13)),
                      ),
                      if (item.isService) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Servicio',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                    icon: const Icon(Icons.close_rounded,
                        size: 16, color: AppColors.error),
                    onPressed: onRemove,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints()),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    _QuantityBtn(
                        icon: Icons.remove_rounded,
                        onTap: () {
                          if (item.quantity > 1) {
                            onQuantityChange(item.quantity - 1);
                          }
                        }),
                    const SizedBox(width: 10),
                    Text('${item.quantity}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 10),
                    _QuantityBtn(
                        icon: Icons.add_rounded,
                        onTap: () => onQuantityChange(item.quantity + 1)),
                  ],
                ),
                Text(
                  '\$${item.subtotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                      color: AppColors.primary, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.local_offer_rounded, size: 14, color: Colors.grey),
                const SizedBox(width: 4),
                const Text('Desc:', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () async {
                    final res = await _showDiscountDialog(context, item.discount);
                    if (res != null) onDiscountChange(res);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text('${item.discount.toStringAsFixed(0)}%', 
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.accent)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<double?> _showDiscountDialog(BuildContext context, double current) async {
    final ctrl = TextEditingController(text: current.toStringAsFixed(0));
    return showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aplicar Descuento'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Porcentaje (%)',
            suffixText: '%',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              (DecimalUtils.parse(ctrl.text) ?? 0.0).clamp(0.0, 100.0),
            ),
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
  }
}

class _QuantityBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _QuantityBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 16, color: AppColors.primary),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isTotal;
  const _SummaryRow(this.label, this.value, {this.isTotal = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: isTotal ? 16 : 13,
                  fontWeight:
                      isTotal ? FontWeight.w800 : FontWeight.w400,
                  color: isTotal 
                      ? AppColors.primary 
                      : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7))),
          Text(value,
              style: TextStyle(
                  fontSize: isTotal ? 16 : 13,
                  fontWeight:
                      isTotal ? FontWeight.w800 : FontWeight.w600,
                  color: isTotal
                      ? AppColors.primary
                      : Theme.of(context).colorScheme.onSurface)),
        ],
      ),
    );
  }
}

class _CustomerSelector extends ConsumerWidget {
  final dynamic selected;
  final ValueChanged<dynamic> onSelect;
  const _CustomerSelector({this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers = ref.watch(customersStreamProvider).value ?? [];
    return GestureDetector(
      onTap: () => _showPicker(context, customers),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.person_rounded,
                color: AppColors.primary, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selected?.name ?? 'Cliente general',
                style: const TextStyle(
                    color: AppColors.primary, fontWeight: FontWeight.w600),
              ),
            ),
            const Icon(Icons.arrow_drop_down_rounded,
                color: AppColors.primary),
          ],
        ),
      ),
    );
  }

  void _showPicker(BuildContext context, List customers) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey[400],
                borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.person_outline_rounded),
            title: const Text('Cliente general'),
            onTap: () {
              onSelect(null);
              Navigator.pop(context);
            },
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              itemCount: customers.length,
              itemBuilder: (_, i) => ListTile(
                leading: const Icon(Icons.person_rounded,
                    color: AppColors.primary),
                title: Text(customers[i].name),
                subtitle: Text(customers[i].phone ?? ''),
                onTap: () {
                  onSelect(customers[i]);
                  Navigator.pop(context);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
