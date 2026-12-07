// lib/features/invoices/invoice_detail_screen.dart
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/shared_widgets.dart';
import '../reports/pdf_generator_service.dart';

class InvoiceDetailScreen extends ConsumerWidget {
  final String invoiceId;
  const InvoiceDetailScreen({super.key, required this.invoiceId});

  @visibleForTesting
  static String buildWhatsAppPdfLinkMessage({
    required Invoice invoice,
    required String pdfUrl,
    BusinessesData? business,
  }) {
    final businessName = business?.name ?? 'VendePro';
    final symbol = business?.currencySymbol ?? '\$';
    return 'Hola${invoice.customerName != null ? ' ${invoice.customerName}' : ''}, '
        'desde *$businessName* te compartimos el PDF de tu factura *${invoice.invoiceNumber}* '
        'por $symbol${invoice.total.toStringAsFixed(2)}:\n$pdfUrl';
  }

  @visibleForTesting
  static Uri buildWhatsAppUri({
    required String phone,
    required String message,
  }) {
    var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10 &&
        (digits.startsWith('809') ||
            digits.startsWith('829') ||
            digits.startsWith('849'))) {
      digits = '1$digits';
    }
    final encoded = Uri.encodeComponent(message);
    if (digits.isEmpty) {
      return Uri.parse('https://wa.me/?text=$encoded');
    }
    return Uri.parse('https://wa.me/$digits?text=$encoded');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    final bId = ref.watch(currentBusinessIdProvider);
    final role = ref.watch(userRoleProvider);
    // Watch streams so edits and partial payments refresh automatically
    ref.watch(invoicesStreamProvider);
    ref.watch(invoicePaymentsStreamProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle de Factura'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        actions: [
          if (role == 'admin')
            IconButton(
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => context.push('/invoices/edit/$invoiceId'),
              tooltip: 'Editar Factura',
            ),
          IconButton(
            icon: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
            onPressed: () => _handleWhatsAppPdf(context, ref),
            tooltip: 'Enviar PDF por WhatsApp',
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded,
                color: AppColors.accent),
            onPressed: () => _handlePrint(context, ref, isTicket: false),
            tooltip: 'Generar PDF',
          ),
          IconButton(
            icon: const Icon(Icons.receipt_long_rounded,
                color: AppColors.success),
            onPressed: () => _handlePrint(context, ref, isTicket: true),
            tooltip: 'Imprimir Ticket POS',
          ),
        ],
      ),
      body: FutureBuilder(
        future: Future.wait([
          db.invoicesDao.getById(invoiceId),
          db.invoicesDao.getItems(invoiceId),
          db.businessDao.getBusiness(bId),
          (db.select(db.invoicePayments)
                ..where((p) => p.invoiceId.equals(invoiceId)))
              .get(),
        ]),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(
                child: CircularProgressIndicator(color: AppColors.primary));
          }
          final invoice = snap.data![0] as Invoice?;
          final items = snap.data![1] as List<InvoiceItem>;
          final business = snap.data![2] as BusinessesData?;
          final payments = snap.data![3] as List<InvoicePayment>;
          final paidAmount = payments.fold<double>(0.0, (s, p) => s + p.amount);

          if (invoice == null) {
            return const Center(child: Text('Factura no encontrada'));
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header card
                _InvoiceHeader(invoice: invoice, business: business),
                const SizedBox(height: 20),
                // Items
                _ItemsSection(items: items),
                const SizedBox(height: 20),
                // Totals
                _TotalsSection(invoice: invoice, paidAmount: paidAmount),
                const SizedBox(height: 20),
                // Responsive Actions
                LayoutBuilder(
                  builder: (context, constraints) {
                    final btnWidth = constraints.maxWidth >= 600
                        ? ((constraints.maxWidth - 24) / 3).clamp(160.0, 260.0)
                        : (constraints.maxWidth >= 360
                            ? (constraints.maxWidth - 12) / 2
                            : constraints.maxWidth);

                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: btnWidth,
                          child: GradientButton(
                            label: 'PDF WhatsApp',
                            icon: Icons.chat_rounded,
                            gradient: const LinearGradient(
                              colors: [Color(0xFF25D366), Color(0xFF128C7E)],
                            ),
                            onTap: () => _handleWhatsAppPdf(context, ref),
                          ),
                        ),
                        SizedBox(
                          width: btnWidth,
                          child: GradientButton(
                            label: 'PDF (Carta)',
                            icon: Icons.picture_as_pdf_rounded,
                            gradient: AppColors.gradientAccent,
                            onTap: () =>
                                _handlePrint(context, ref, isTicket: false),
                          ),
                        ),
                        SizedBox(
                          width: btnWidth,
                          child: GradientButton(
                            label: 'Ticket (POS)',
                            icon: Icons.receipt_long_rounded,
                            gradient: AppColors.gradientSuccess,
                            onTap: () =>
                                _handlePrint(context, ref, isTicket: true),
                          ),
                        ),
                        if (role == 'admin')
                          SizedBox(
                            width: btnWidth,
                            child: GradientButton(
                              label: 'Editar Factura',
                              icon: Icons.edit_rounded,
                              onTap: () =>
                                  context.push('/invoices/edit/$invoiceId'),
                            ),
                          ),
                        if (invoice.status == 'issued')
                          SizedBox(
                            width: btnWidth,
                            child: GradientButton(
                              label: 'Cobrar',
                              icon: Icons.check_circle_rounded,
                              onTap: () async {
                                await db.invoicesDao
                                    .updateStatus(invoiceId, 'paid');
                                if (context.mounted) context.pop();
                              },
                            ),
                          ),
                        if (invoice.paymentMethod == 'credit' ||
                            invoice.status == 'issued' ||
                            paidAmount > 0)
                          SizedBox(
                            width: btnWidth,
                            child: GradientButton(
                              label: invoice.status == 'paid'
                                  ? 'Ver Abonos'
                                  : 'Registrar Abono',
                              icon: Icons.payments_rounded,
                              gradient: AppColors.gradientWarning,
                              onTap: () => context
                                  .push('/invoices/$invoiceId/payments'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleWhatsAppPdf(BuildContext context, WidgetRef ref) async {
    final db = ref.read(databaseProvider);
    final bId = ref.read(currentBusinessIdProvider);
    final invoice = await db.invoicesDao.getById(invoiceId);
    if (invoice == null) return;
    final items = await db.invoicesDao.getItems(invoiceId);
    final business = await db.businessDao.getBusiness(bId);
    final customer = invoice.customerId != null
        ? await db.customersDao.getById(invoice.customerId!)
        : null;

    if (!context.mounted) return;

    final phoneCtrl = TextEditingController(text: customer?.phone ?? '');
    var isSending = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.picture_as_pdf_rounded, color: Color(0xFF25D366)),
              SizedBox(width: 8),
              Expanded(child: Text('Enviar PDF por WhatsApp')),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF25D366).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.description_rounded,
                            color: Color(0xFF25D366)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'factura_${invoice.invoiceNumber}.pdf',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Teléfono WhatsApp (opcional)',
                      hintText: 'Ej. 8095551234 o +18095551234',
                      helperText:
                          'En móvil adjunta el archivo PDF directo; en Web envía el enlace al PDF o descarga el PDF para adjuntarlo.',
                      helperMaxLines: 2,
                      prefixIcon: Icon(Icons.phone_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSending ? null : () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            OutlinedButton.icon(
              onPressed: isSending
                  ? null
                  : () async {
                      setDialogState(() => isSending = true);
                      try {
                        final bytes =
                            await PDFGeneratorService().buildInvoicePdfBytes(
                          invoice: invoice,
                          items: items,
                          business: business,
                        );
                        await Share.shareXFiles(
                          [
                            XFile.fromData(
                              bytes,
                              name: 'factura_${invoice.invoiceNumber}.pdf',
                              mimeType: 'application/pdf',
                            ),
                          ],
                          subject: 'Factura ${invoice.invoiceNumber}',
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() => isSending = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Error al compartir PDF: $e'),
                              backgroundColor: AppColors.error,
                            ),
                          );
                        }
                      }
                    },
              icon: const Icon(Icons.attach_file_rounded, size: 18),
              label: const Text('Adjuntar Archivo PDF'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white,
              ),
              onPressed: isSending
                  ? null
                  : () async {
                      setDialogState(() => isSending = true);
                      try {
                        final pdfBytes =
                            await PDFGeneratorService().buildInvoicePdfBytes(
                          invoice: invoice,
                          items: items,
                          business: business,
                        );
                        final filename =
                            'factura_${invoice.invoiceNumber}.pdf';

                        // Mobile native share sheet attaches PDF directly to WhatsApp
                        if (!kIsWeb) {
                          await Share.shareXFiles(
                            [
                              XFile.fromData(
                                pdfBytes,
                                name: filename,
                                mimeType: 'application/pdf',
                              ),
                            ],
                            subject: 'Factura ${invoice.invoiceNumber}',
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          return;
                        }

                        // On Web: upload PDF to Firebase Storage to send direct PDF link via WhatsApp
                        String? downloadUrl;
                        final fbUser = Firebase.apps.isNotEmpty
                            ? FirebaseAuth.instance.currentUser
                            : null;
                        if (fbUser != null) {
                          try {
                            final storageRef = FirebaseStorage.instance.ref(
                              'businesses/$bId/invoices/${invoice.id}.pdf',
                            );
                            await storageRef.putData(
                              pdfBytes,
                              SettableMetadata(contentType: 'application/pdf'),
                            );
                            downloadUrl = await storageRef.getDownloadURL();
                          } catch (_) {
                            downloadUrl = null;
                          }
                        }

                        if (downloadUrl != null) {
                          final uri = buildWhatsAppUri(
                            phone: phoneCtrl.text.trim(),
                            message: buildWhatsAppPdfLinkMessage(
                              invoice: invoice,
                              pdfUrl: downloadUrl,
                              business: business,
                            ),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        } else {
                          // Offline / Storage unavailable fallback: share/download PDF file locally
                          await Share.shareXFiles(
                            [
                              XFile.fromData(
                                pdfBytes,
                                name: filename,
                                mimeType: 'application/pdf',
                              ),
                            ],
                            subject: 'Factura ${invoice.invoiceNumber}',
                          );
                          final uri = buildWhatsAppUri(
                            phone: phoneCtrl.text.trim(),
                            message:
                                'Hola, te envío tu factura ${invoice.invoiceNumber} en PDF.',
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        }
                      } catch (e) {
                        setDialogState(() => isSending = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Error al enviar PDF: $e'),
                              backgroundColor: AppColors.error,
                            ),
                          );
                        }
                      }
                    },
              icon: isSending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: const Text('Enviar PDF WhatsApp'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handlePrint(BuildContext context, WidgetRef ref, {required bool isTicket}) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
              SizedBox(width: 16),
              Text('Preparando documento...'),
            ],
          ),
          backgroundColor: AppColors.primary,
          duration: Duration(seconds: 1),
        ),
      );

      final db = ref.read(databaseProvider);
      final bId = ref.read(currentBusinessIdProvider);
      final invoice = await db.invoicesDao.getById(invoiceId);
      final items = await db.invoicesDao.getItems(invoiceId);
      final business = await db.businessDao.getBusiness(bId);

      if (invoice == null) return;

      final pdfService = PDFGeneratorService();
      if (isTicket) {
        await pdfService.generateInvoiceTicket(
          invoice: invoice,
          items: items,
          business: business,
        );
      } else {
        await pdfService.generateInvoiceStandard(
          invoice: invoice,
          items: items,
          business: business,
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al generar documento: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }
}

class _InvoiceHeader extends StatelessWidget {
  final dynamic invoice;
  final dynamic business;
  const _InvoiceHeader({required this.invoice, this.business});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.gradient,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    invoice.invoiceNumber ?? '---',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 22),
                  ),
                  Text(
                    business?.name ?? 'Mi Negocio',
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8), fontSize: 14),
                  ),
                ],
              ),
              StatusBadge(status: invoice.status),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.person_rounded,
                  color: Colors.white70, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  invoice.customerName ?? 'Cliente general',
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
          if (invoice.customerTaxId != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.badge_rounded,
                    color: Colors.white70, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'RNC: ${invoice.customerTaxId}',
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.payment_rounded,
                  color: Colors.white70, size: 16),
              const SizedBox(width: 6),
              Text(
                _paymentLabel(invoice.paymentMethod),
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _paymentLabel(String? method) {
    switch (method) {
      case 'card':
        return 'Tarjeta';
      case 'transfer':
        return 'Transferencia';
      default:
        return 'Efectivo';
    }
  }
}

class _ItemsSection extends StatelessWidget {
  final List items;
  const _ItemsSection({required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Productos',
                style: Theme.of(context).textTheme.titleSmall),
          ),
          const Divider(height: 1),
          ...items.map((item) => ListTile(
                title: Text(item.productName,
                    style: const TextStyle(fontSize: 14)),
                subtitle: Text(
                    '${item.quantity} × \$${item.unitPrice.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                trailing: Text(
                  '\$${item.subtotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
              )),
        ],
      ),
    );
  }
}

class _TotalsSection extends StatelessWidget {
  final dynamic invoice;
  final double paidAmount;
  const _TotalsSection({required this.invoice, this.paidAmount = 0.0});

  @override
  Widget build(BuildContext context) {
    final total = (invoice.total as num).toDouble();
    final remaining = (total - paidAmount).clamp(0.0, double.infinity);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        children: [
          _TotalRow('Subtotal', '\$${invoice.subtotal.toStringAsFixed(2)}'),
          _TotalRow('Impuesto', '\$${invoice.taxAmount.toStringAsFixed(2)}'),
          if ((invoice.discountAmount as double) > 0)
            _TotalRow('Descuento',
                '-\$${invoice.discountAmount.toStringAsFixed(2)}',
                color: AppColors.success),
          if (invoice.total - invoice.subtotal - invoice.taxAmount - invoice.discountAmount > 0.01)
            _TotalRow('Comisión Tarjeta', '\$${(invoice.total - invoice.subtotal - invoice.taxAmount - invoice.discountAmount).toStringAsFixed(2)}'),
          const Divider(),
          _TotalRow('TOTAL', '\$${total.toStringAsFixed(2)}',
              isTotal: true),
          if (paidAmount > 0 && invoice.status != 'paid') ...[
            const SizedBox(height: 4),
            _TotalRow('Abonado', '\$${paidAmount.toStringAsFixed(2)}',
                color: AppColors.success),
            _TotalRow('Saldo Pendiente', '\$${remaining.toStringAsFixed(2)}',
                color: AppColors.warning),
          ],
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isTotal;
  final Color? color;
  const _TotalRow(this.label, this.value, {this.isTotal = false, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: isTotal ? 16 : 14,
                  fontWeight:
                      isTotal ? FontWeight.w800 : FontWeight.w500,
                  color: isTotal
                      ? AppColors.primary
                      : Theme.of(context).colorScheme.onSurface)),
          Text(value,
              style: TextStyle(
                  fontSize: isTotal ? 16 : 14,
                  fontWeight:
                      isTotal ? FontWeight.w800 : FontWeight.w600,
                  color: color ??
                      (isTotal ? AppColors.primary : null))),
        ],
      ),
    );
  }
}
