// lib/features/inventory/inventory_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:drift/drift.dart' as drift;
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/database/app_database.dart';
import 'package:uuid/uuid.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:share_plus/share_plus.dart';

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen>
    with SingleTickerProviderStateMixin {
  final _searchController = TextEditingController();
  String _search = '';
  String? _selectedCategoryId;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(productsStreamProvider);
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final categoryNamesById = {for (final c in categories) c.id: '${c.icon} ${c.name}'};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventario'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) {
              if (value == 'import') _importInventory();
              if (value == 'export') _exportCSV();
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.upload_file_rounded),
                  title: Text('Importar Inventario (Excel/CSV)'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ),
              const PopupMenuItem(
                value: 'export',
                child: ListTile(
                  leading: Icon(Icons.download_rounded),
                  title: Text('Exportar CSV'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: Colors.grey,
          tabs: const [
            Tab(text: 'Productos'),
            Tab(text: 'Categorías'),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: AppSearchBar(
              hint: 'Buscar producto, código...',
              controller: _searchController,
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          if (categories.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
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
                          onSelected: (selected) => setState(() {
                            _selectedCategoryId = selected ? c.id : null;
                          }),
                        ),
                      )),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Products tab
                productsAsync.when(
                  loading: () => ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: 5,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, __) => const SkeletonProductCard(),
                  ),
                  error: (e, _) => Center(child: Text('Error: $e')),
                  data: (products) {
                    final filtered = products.where((p) {
                      final matchesCat = _selectedCategoryId == null ||
                          p.categoryId == _selectedCategoryId;
                      if (!matchesCat) return false;
                      if (_search.isEmpty) return true;
                      final q = _search.toLowerCase();
                      return p.name.toLowerCase().contains(q) ||
                          (p.sku?.toLowerCase().contains(q) ?? false);
                    }).toList();

                    if (filtered.isEmpty) {
                      return IllustrationEmptyState(
                        primaryIcon: Icons.inventory_2_rounded,
                        secondaryIcon: Icons.add_box_rounded,
                        title: 'Sin productos',
                        subtitle: _selectedCategoryId != null
                            ? 'No hay productos en esta categoría.'
                            : 'Agrega tu primer producto al inventario y comienza a vender.',
                        actionLabel: _selectedCategoryId != null
                            ? 'Ver Todos'
                            : 'Agregar Producto',
                        onAction: () {
                          if (_selectedCategoryId != null) {
                            setState(() => _selectedCategoryId = null);
                          } else {
                            context.push('/inventory/new');
                          }
                        },
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final p = filtered[i];
                        return _ProductCard(
                          product: p,
                          index: i,
                          categoryLabel: p.categoryId != null
                              ? categoryNamesById[p.categoryId]
                              : null,
                        )
                            .animate(delay: (i * 40).ms)
                            .fadeIn()
                            .slideX(begin: 0.1);
                      },
                    );
                  },
                ),
                // Categories tab
                _CategoriesList(
                  search: _search,
                  onSelectCategory: (catId) {
                    setState(() => _selectedCategoryId = catId);
                    _tabController.animateTo(0);
                  },
                  onEditCategory: (cat) =>
                      _showCategoryDialog(context, existing: cat),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          if (_tabController.index == 0) {
            context.push('/inventory/new');
          } else {
            _showCategoryDialog(context);
          }
        },
        backgroundColor: AppColors.primary,
        child: const Icon(Icons.add_rounded, color: Colors.white),
      ),
    );
  }

  void _showCategoryDialog(BuildContext context, {Category? existing}) {
    final isEdit = existing != null;
    final ctrl = TextEditingController(text: existing?.name ?? '');
    const icons = ['📦', '🏷️', '🍔', '🥤', '💻', '👕', '🔧', '🧴', '📚', '⚡'];
    String selectedIcon = existing?.icon ?? '🏷️';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Editar Categoría' : 'Nueva Categoría'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre de categoría',
                    hintText: 'Ej. Postres',
                  ),
                  autofocus: true,
                ),
                const SizedBox(height: 16),
                const Text('Ícono',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: icons.map((icon) {
                    final selected = icon == selectedIcon;
                    return GestureDetector(
                      onTap: () => setDialogState(() => selectedIcon = icon),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.primary.withValues(alpha: 0.2)
                              : Colors.grey.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected
                                ? AppColors.primary
                                : Colors.transparent,
                            width: 1.5,
                          ),
                        ),
                        child: Text(icon, style: const TextStyle(fontSize: 20)),
                      ),
                    );
                  }).toList(),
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
              onPressed: () async {
                if (ctrl.text.trim().isEmpty) return;
                final db = ref.read(databaseProvider);
                final bId = ref.read(currentBusinessIdProvider);
                final id = existing?.id ?? const Uuid().v4();
                await db.productsDao.upsertCategory(
                  CategoriesCompanion(
                    id: drift.Value(id),
                    name: drift.Value(ctrl.text.trim()),
                    businessId: drift.Value(bId),
                    icon: drift.Value(selectedIcon),
                    updatedAt: drift.Value(DateTime.now()),
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(
                isEdit ? 'Guardar' : 'Crear',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _importInventory() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'xlsx', 'xls'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final fileData = file.bytes;
      if (fileData == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Error al leer archivo.')),
          );
        }
        return;
      }
      
      List<List<dynamic>> rows = [];

      if (file.extension == 'csv') {
        final csvString = utf8.decode(fileData);
        rows = const CsvToListConverter().convert(csvString);
      } else if (file.extension == 'xlsx' || file.extension == 'xls') {
        final excel = Excel.decodeBytes(fileData);
        for (var table in excel.tables.keys) {
          final sheet = excel.tables[table];
          if (sheet == null) continue;
          for (var row in sheet.rows) {
            rows.add(row.map((cell) => cell?.value).toList());
          }
          break; // Only import the first sheet
        }
      }

      if (rows.isEmpty || rows.length <= 1) return; 

      final db = ref.read(databaseProvider);
      final bId = ref.read(currentBusinessIdProvider);
      
      int imported = 0;
      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        if (row.isEmpty || row[0] == null || row[0].toString().trim().isEmpty) {
          continue;
        }
        
        final name = row[0].toString();
        final sku = row.length > 1 ? row[1]?.toString() ?? '' : '';
        final price = row.length > 2 ? double.tryParse(row[2].toString()) ?? 0.0 : 0.0;
        final cost = row.length > 3 ? double.tryParse(row[3].toString()) ?? 0.0 : 0.0;
        final stock = row.length > 4 ? int.tryParse(row[4].toString()) ?? 0 : 0;
        
        final uuid = const Uuid().v4();
        await db.productsDao.upsert(ProductsCompanion(
          id: drift.Value(uuid),
          name: drift.Value(name),
          sku: drift.Value(sku.isEmpty ? null : sku),
          price: drift.Value(price),
          cost: drift.Value(cost),
          stock: drift.Value(stock),
          businessId: drift.Value(bId),
          isActive: const drift.Value(true),
        ));
        imported++;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$imported productos importados', 
              style: const TextStyle(color: Colors.white)), 
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e', 
              style: const TextStyle(color: Colors.white)), 
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _exportCSV() async {
    final db = ref.read(databaseProvider);
    final bId = ref.read(currentBusinessIdProvider);
    final products = await db.productsDao.watchAll(bId).first;
    
    List<List<dynamic>> rows = [
      ["Nombre", "SKU", "Precio", "Costo", "Stock"]
    ];
    
    for(var p in products) {
      rows.add([p.name, p.sku ?? '', p.price, p.cost, p.stock]);
    }
    
    String csv = const ListToCsvConverter().convert(rows);
    await Share.share(csv, subject: 'Inventario.csv');
  }
}

class _ProductCard extends StatelessWidget {
  final dynamic product;
  final int index;
  final String? categoryLabel;
  const _ProductCard({
    required this.product,
    required this.index,
    this.categoryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final isLowStock = product.stock <= product.minStock;

    return Card(
      child: InkWell(
        onTap: () => context.push('/inventory/edit/${product.id}'),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              // Product icon/image
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: AppColors.gradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.inventory_2_rounded,
                    color: Colors.white, size: 26),
              ),
              const SizedBox(width: 16),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    if (product.sku != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'SKU: ${product.sku}',
                        style: const TextStyle(
                            color: Colors.grey, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isLowStock
                                ? AppColors.warning.withValues(alpha: 0.15)
                                : AppColors.success.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Stock: ${product.stock} ${product.unit}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isLowStock
                                  ? AppColors.warning
                                  : AppColors.success,
                            ),
                          ),
                        ),
                        if (isLowStock) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.warning_amber_rounded,
                              color: AppColors.warning, size: 14),
                        ],
                        if (categoryLabel != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              categoryLabel!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              // Price
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '\$${product.price.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: AppColors.primary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Costo: \$${product.cost.toStringAsFixed(2)}',
                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoriesList extends ConsumerWidget {
  final String search;
  final ValueChanged<String> onSelectCategory;
  final ValueChanged<Category> onEditCategory;

  const _CategoriesList({
    required this.search,
    required this.onSelectCategory,
    required this.onEditCategory,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catsAsync = ref.watch(categoriesStreamProvider);
    final products = ref.watch(productsStreamProvider).value ?? [];

    return catsAsync.when(
      loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary)),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (cats) {
        final filtered = search.isEmpty
            ? cats
            : cats
                .where((c) => c.name.toLowerCase().contains(search.toLowerCase()))
                .toList();

        if (filtered.isEmpty) {
          return const Center(
            child: Text(
              'No hay categorías registradas',
              style: TextStyle(color: Colors.grey),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: filtered.length,
          itemBuilder: (_, i) {
            final cat = filtered[i];
            final count =
                products.where((p) => p.categoryId == cat.id).length;

            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Text(cat.icon, style: const TextStyle(fontSize: 24)),
                title: Text(cat.name,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('$count producto(s)',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Editar categoría',
                      icon: const Icon(Icons.edit_rounded, size: 20),
                      onPressed: () => onEditCategory(cat),
                    ),
                    IconButton(
                      tooltip: 'Eliminar categoría',
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: AppColors.error, size: 20),
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('¿Eliminar categoría?'),
                            content: Text(
                              'Se eliminará "${cat.name}". Los productos asignados quedarán sin categoría.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancelar'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text(
                                  'Eliminar',
                                  style: TextStyle(color: AppColors.error),
                                ),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await ref
                              .read(databaseProvider)
                              .productsDao
                              .deleteCategory(cat.id);
                        }
                      },
                    ),
                  ],
                ),
                onTap: () => onSelectCategory(cat.id),
              ),
            );
          },
        );
      },
    );
  }
}
