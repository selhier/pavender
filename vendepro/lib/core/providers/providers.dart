// lib/core/providers/providers.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/app_database.dart';
import '../sync/sync_service.dart';
import '../services/tax_service.dart';
import 'auth_provider.dart';
export 'auth_provider.dart';

// Shared Preferences
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Initialize this in main.dart');
});

// Database
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

// Firestore
final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

// Sync Service
final syncServiceProvider = Provider<SyncService>((ref) {
  final db = ref.watch(databaseProvider);
  final firestore = ref.watch(firestoreProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  final service = SyncService(db, firestore, bId);
  service.startListening();
  ref.onDispose(service.dispose);
  return service;
});

// Current business ID mapping comes from auth_provider.dart

// Products stream
final productsStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.productsDao.watchAll(bId);
});

// Categories stream
final categoriesStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.productsDao.watchCategories(bId);
});

// Local employees stream
final usersStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.authDao.watchByBusiness(bId);
});

// Low stock products (reactive to product stream updates)
final lowStockProvider = FutureProvider.autoDispose((ref) {
  ref.watch(productsStreamProvider);
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.productsDao.getLowStock(bId);
});

// Invoices stream
final invoicesStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.invoicesDao.watchAll(bId);
});

// Invoice partial payments stream
final invoicePaymentsStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.invoicesDao.watchAllPayments(bId);
});

// Customers stream
final customersStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.customersDao.watchAll(bId);
});

// Card Fee from Business Settings (reactive to local/cloud updates)
final cardFeeProvider = StreamProvider<double>((ref) {
  final db = ref.watch(databaseProvider);
  return db.businessDao
      .watchSetting('card_fee_percentage')
      .map((val) => double.tryParse(val ?? '0') ?? 0.0);
});

// Tax Rate from Business
final taxRateProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  final b = await db.businessDao.getBusiness(bId);
  return b?.taxRate ?? 0.0;
});

// Expenses stream
final expensesStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.expensesDao.watchAllByBusiness(bId);
});

// Business info
final businessProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.businessDao.watchBusiness(bId);
});

// Dynamic currency formatter using active business currencySymbol
final currencyFormatterProvider = Provider.autoDispose<NumberFormat>((ref) {
  final symbol = ref.watch(businessProvider).valueOrNull?.currencySymbol ?? '\$';
  return NumberFormat.currency(symbol: symbol, decimalDigits: 2);
});

// Total sales today (reactive to invoice stream updates)
final salesTodayProvider = FutureProvider.autoDispose((ref) {
  ref.watch(invoicesStreamProvider);
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  final today = DateTime.now();
  final startOfDay = DateTime(today.year, today.month, today.day);
  return db.invoicesDao.getTotalSales(bId, from: startOfDay);
});

// Total sales this month (reactive to invoice stream updates)
final salesMonthProvider = FutureProvider.autoDispose((ref) {
  ref.watch(invoicesStreamProvider);
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  final today = DateTime.now();
  final startOfMonth = DateTime(today.year, today.month, 1);
  return db.invoicesDao.getTotalSales(bId, from: startOfMonth);
});

// Theme mode preference
final themeModeProvider = StateProvider<bool>((ref) => true); // true = dark

// Tax Service
final taxServiceProvider = Provider<TaxService>((ref) => TaxService());

// NCF Sequences
final ncfSequencesProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.ncfDao.watchAll(bId);
});

// Total Accounts Receivable (reactive to invoice & partial payment updates)
final totalReceivableProvider = FutureProvider.autoDispose((ref) async {
  ref.watch(invoicesStreamProvider);
  final allPayments = ref.watch(invoicePaymentsStreamProvider).valueOrNull;
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  final invoices = await db.invoicesDao.getAll(bId);
  final payments = allPayments ??
      await (db.select(db.invoicePayments)
            ..where((p) => p.businessId.equals(bId)))
          .get();

  final paidByInvoice = <String, double>{};
  for (final p in payments) {
    paidByInvoice[p.invoiceId] = (paidByInvoice[p.invoiceId] ?? 0.0) + p.amount;
  }

  return invoices
      .where((inv) => inv.status == 'issued')
      .fold<double>(0.0, (acc, inv) {
    final paid = paidByInvoice[inv.id] ?? 0.0;
    final remaining = (inv.total - paid).clamp(0.0, double.infinity);
    return acc + remaining;
  });
});

// Balance per customer (reactive to partial payments)
final customerBalanceProvider = FutureProvider.family<double, String>((ref, customerId) async {
  ref.watch(invoicesStreamProvider);
  ref.watch(invoicePaymentsStreamProvider);
  final db = ref.watch(databaseProvider);
  final invoices = await db.invoicesDao.getByCustomer(customerId);
  final issuedInvoices = invoices
      .where((inv) => inv.status == 'issued')
      .toList();
  
  double totalDebt = issuedInvoices.fold(0, (acc, inv) => acc + inv.total);
  
  // Fetch all payments for these invoices
  double totalPaid = 0;
  for (final inv in issuedInvoices) {
    final payments = await (db.select(db.invoicePayments)..where((p) => p.invoiceId.equals(inv.id))).get();
    totalPaid += payments.fold(0.0, (s, p) => s + p.amount);
  }
  
  return (totalDebt - totalPaid).clamp(0, double.infinity);
});

// Total Accounts Payable
final totalPayableProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.expensesDao.watchAllByBusiness(bId).map((expenses) => 
    expenses.where((e) => e.status == 'pending').fold<double>(0, (acc, e) => acc + e.amount)
  );
});

// Quotes Providers
final quotesStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.quotesDao.watchAll(bId);
});

final suppliersStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.suppliersDao.watchAll(bId);
});

// Active Cash Session Provider
final activeSessionProvider = StreamProvider.autoDispose<CashSession?>((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  final user = ref.watch(localUserProvider);
  if (user == null) return Stream.value(null);
  return db.cashSessionsDao.watchActiveSession(bId, user.id);
});

final purchaseOrdersStreamProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(databaseProvider);
  final bId = ref.watch(currentBusinessIdProvider);
  return db.purchaseOrdersDao.watchAll(bId);
});
