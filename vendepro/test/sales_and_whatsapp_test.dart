import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:vendepro/core/database/app_database.dart';
import 'package:vendepro/core/providers/providers.dart';
import 'package:vendepro/features/dashboard/sales_analytics_screen.dart';
import 'package:vendepro/features/invoices/invoice_detail_screen.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  group('SalesAnalyticsScreen', () {
    testWidgets('defaults to current month and filters by previous month',
        (tester) async {
      final now = DateTime.now();
      final thisMonthInv = Invoice(
        id: 'inv-now',
        invoiceNumber: 'FAC-MES-ACTUAL',
        status: 'paid',
        subtotal: 1000,
        taxAmount: 180,
        discountAmount: 0,
        total: 1180,
        paymentMethod: 'cash',
        currency: 'DOP',
        exchangeRate: 1.0,
        businessId: 'biz-1',
        synced: true,
        issuedAt: DateTime(now.year, now.month, 5, 10),
        createdAt: DateTime(now.year, now.month, 5, 10),
        updatedAt: DateTime(now.year, now.month, 5, 10),
      );
      final prevDate = DateTime(now.year, now.month - 1, 10, 14);
      final prevMonthInv = Invoice(
        id: 'inv-prev',
        invoiceNumber: 'FAC-MES-ANTERIOR',
        status: 'paid',
        subtotal: 500,
        taxAmount: 90,
        discountAmount: 0,
        total: 590,
        paymentMethod: 'card',
        currency: 'DOP',
        exchangeRate: 1.0,
        businessId: 'biz-1',
        synced: true,
        issuedAt: prevDate,
        createdAt: prevDate,
        updatedAt: prevDate,
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            invoicesStreamProvider.overrideWith(
              (ref) => Stream.value([thisMonthInv, prevMonthInv]),
            ),
            currencyFormatterProvider.overrideWithValue(
              NumberFormat.currency(symbol: 'RD\$', decimalDigits: 2),
            ),
          ],
          child: const MaterialApp(home: SalesAnalyticsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('FAC-MES-ACTUAL'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Facturas del Período (1)'), findsOneWidget);
      expect(find.text('FAC-MES-ACTUAL'), findsOneWidget);
      expect(find.text('FAC-MES-ANTERIOR'), findsNothing);

      // Scroll back up to top and switch to Mes Anterior
      await tester.drag(find.byType(ListView), const Offset(0, 800));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Mes Anterior'));
      await tester.tap(find.text('Mes Anterior'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('FAC-MES-ANTERIOR'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('FAC-MES-ANTERIOR'), findsOneWidget);
      expect(find.text('FAC-MES-ACTUAL'), findsNothing);
    });
  });

  group('WhatsApp invoice sharing helpers', () {
    test('builds formatted message and normalizes DR phone numbers', () {
      final inv = Invoice(
        id: 'inv-wa',
        invoiceNumber: 'FAC-999',
        customerName: 'María López',
        ncf: 'B0100000007',
        status: 'paid',
        subtotal: 200,
        taxAmount: 36,
        discountAmount: 0,
        total: 236,
        paymentMethod: 'transfer',
        currency: 'DOP',
        exchangeRate: 1.0,
        businessId: 'biz-1',
        synced: true,
        issuedAt: DateTime(2026, 5, 1, 9, 30),
        createdAt: DateTime(2026, 5, 1, 9, 30),
        updatedAt: DateTime(2026, 5, 1, 9, 30),
      );
      final biz = BusinessesData(
        id: 'biz-1',
        name: 'TechSoluciones',
        currency: 'DOP',
        currencySymbol: 'RD\$',
        taxRate: 18,
        commissionRate: 5,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final msg = InvoiceDetailScreen.buildWhatsAppPdfLinkMessage(
        invoice: inv,
        pdfUrl: 'https://example.com/factura.pdf',
        business: biz,
      );
      expect(msg, contains('*TechSoluciones*'));
      expect(msg, contains('FAC-999'));
      expect(msg, contains('RD\$236.00'));
      expect(msg, contains('https://example.com/factura.pdf'));

      final drUri = InvoiceDetailScreen.buildWhatsAppUri(
        phone: '(809) 555-1234',
        message: msg,
      );
      expect(drUri.host, 'wa.me');
      expect(drUri.path, '/18095551234');

      final noPhoneUri = InvoiceDetailScreen.buildWhatsAppUri(
        phone: '',
        message: msg,
      );
      expect(noPhoneUri.path, '/');
      expect(noPhoneUri.queryParameters['text'], msg);
    });
  });
}
