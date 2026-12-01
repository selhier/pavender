// lib/features/quotes/quote_detail_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' as drift;
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/utils/dr_utils.dart';

class QuoteDetailScreen extends ConsumerWidget {
  final String quoteId;
  const QuoteDetailScreen({super.key, required this.quoteId});

  Future<void> _showConversionDialog(BuildContext context, WidgetRef ref, Quote quote) async {
    final ncfAsync = ref.read(ncfSequencesProvider);
    final ncfList = ncfAsync.value ?? [];
    
    String? selectedNcfType;
    String selectedPaymentMethod = 'cash';
    
    final result = await showDialog<Map<String, String?>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Convertir a Factura'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Seleccione los detalles para la facturación fiscal.'),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'Tipo de NCF', border: OutlineInputBorder()),
                hint: const Text('Sin comprobante (Consumo)'),
                value: selectedNcfType,
                items: [
                  const DropdownMenuItem(value: null, child: Text('Sin comprobante')),
                  ...ncfList.map((s) => DropdownMenuItem(
                    value: s.type, 
                    child: Text(DRUtils.ncfTypes[s.type] ?? 'Comprobante ${s.type}'),
                  )),
                ],
                onChanged: (v) => setState(() => selectedNcfType = v),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'Método de Pago', border: OutlineInputBorder()),
                value: selectedPaymentMethod,
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Efectivo')),
                  DropdownMenuItem(value: 'card', child: Text('Tarjeta')),
                  DropdownMenuItem(value: 'transfer', child: Text('Transferencia')),
                  DropdownMenuItem(value: 'credit', child: Text('Crédito')),
                ],
                onChanged: (v) => setState(() => selectedPaymentMethod = v!),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'ncfType': selectedNcfType,
                'paymentMethod': selectedPaymentMethod,
              }),
              child: const Text('Generar Factura'),
            ),
          ],
        ),
      ),
    );

    if (result != null) {
      await _executeConversion(
        context, 
        ref, 
        quote, 
        result['ncfType'], 
        result['paymentMethod']!,
      );
    }
  }

  Future<void> _executeConversion(
    BuildContext context, 
    WidgetRef ref, 
    Quote quote, 
    String? ncfType, 
    String paymentMethod
  ) async {
    final db = ref.read(databaseProvider);
    final bId = ref.read(currentBusinessIdProvider);
    final items = await db.quotesDao.getItems(quote.id);
    
    final invId = const Uuid().v4();
    final today = DateTime.now();

    // Generate NCF if selected
    String? ncf;
    if (ncfType != null) {
      ncf = await db.ncfDao.getNextNCF(bId, ncfType);
    }
    
    // Hardcoded simple sequence for invoice number if NCF is not used as primary ID
    final invNum = ncf ?? 'F-${DateFormat('Hm').format(today)}';

    try {
      await db.transaction(() async {
        // 1. Create Invoice
        await db.invoicesDao.insertInvoice(InvoicesCompanion(
          id: drift.Value(invId),
          invoiceNumber: drift.Value(invNum),
          customerId: drift.Value(quote.customerId),
          customerName: drift.Value(quote.customerName),
          subtotal: drift.Value(quote.subtotal),
          taxAmount: drift.Value(quote.taxAmount),
          total: drift.Value(quote.total),
          status: drift.Value(paymentMethod == 'credit' ? 'issued' : 'paid'),
          paymentMethod: drift.Value(paymentMethod),
          ncf: drift.Value(ncf),
          ncfType: drift.Value(ncfType),
          businessId: drift.Value(bId),
          createdAt: drift.Value(today),
          issuedAt: drift.Value(today),
          updatedAt: drift.Value(today),
        ));

        // 2. Create Items & Update Stock
        for (final item in items) {
          await db.invoicesDao.insertItem(InvoiceItemsCompanion(
            id: drift.Value(const Uuid().v4()),
            invoiceId: drift.Value(invId),
            productId: drift.Value(item.productId),
            productName: drift.Value(item.productName),
            unitPrice: drift.Value(item.unitPrice),
            quantity: drift.Value(item.quantity),
            taxAmount: drift.Value(item.taxAmount),
            subtotal: drift.Value(item.subtotal),
          ));

          // Update Stock using relative delta
          await db.productsDao.adjustStock(item.productId, -item.quantity);
        }

        // 3. Mark Quote as Converted
        await db.quotesDao.updateStatus(quote.id, 'converted');
      });

      if (context.mounted) {
        context.push('/invoices/$invId');
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    final currencyFmt = ref.watch(currencyFormatterProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle de Cotización'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
            tooltip: 'Eliminar cotización',
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('¿Eliminar cotización?'),
                  content: const Text('Esta acción no se puede deshacer.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancelar')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Eliminar',
                            style: TextStyle(color: AppColors.error))),
                  ],
                ),
              );
              if (confirm == true) {
                await db.quotesDao.deleteQuote(quoteId);
                if (context.mounted) context.pop();
              }
            },
          ),
        ],
      ),
      body: FutureBuilder(
        future: Future.wait([
          db.quotesDao.getById(quoteId),
          db.quotesDao.getItems(quoteId),
        ]),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final quote = snapshot.data![0] as Quote;
          final items = snapshot.data![1] as List<QuoteItem>;

          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(quote.quoteNumber, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                        Text('Creado el ${DateFormat('dd/MM/yyyy').format(quote.createdAt)}'),
                      ],
                    ),
                    _StatusChip(status: quote.status),
                  ],
                ),
                const SizedBox(height: 32),
                Text('CLIENTE: ${quote.customerName}', style: const TextStyle(fontWeight: FontWeight.bold)),
                const Divider(height: 48),
                Expanded(
                  child: ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final item = items[i];
                      return ListTile(
                        title: Text(item.productName),
                        trailing: Text(currencyFmt.format(item.subtotal)),
                        subtitle: Text('${item.quantity} x ${currencyFmt.format(item.unitPrice)}'),
                      );
                    },
                  ),
                ),
                const Divider(),
                _SummaryRow('Total', currencyFmt.format(quote.total), isBold: true),
                const SizedBox(height: 32),
                if (quote.status == 'pending')
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: GradientButton(
                      label: 'Convertir en Factura',
                      icon: Icons.receipt_long_rounded,
                      onTap: () => _showConversionDialog(context, ref, quote),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _SummaryRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontWeight: isBold ? FontWeight.bold : null, fontSize: isBold ? 18 : null)),
        Text(value, style: TextStyle(fontWeight: isBold ? FontWeight.bold : null, fontSize: isBold ? 18 : null, color: AppColors.primary)),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    Color color = status == 'pending' ? Colors.orange : Colors.green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: color)),
      child: Text(status.toUpperCase(), style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
    );
  }
}
