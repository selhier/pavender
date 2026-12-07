import 'dart:convert';
import 'package:drift/drift.dart';
import '../../utils/password_hasher.dart';
import '../app_database.dart';
import '../tables/tables.dart';

part 'daos.g.dart';

String _snakeToCamel(String s) {
  return s.replaceAllMapped(RegExp(r'_([a-z])'), (match) => match.group(1)!.toUpperCase());
}

Map<String, dynamic> _mapCompanion(UpdateCompanion companion) {
  return companion.toColumns(true).map((key, value) {
    final camelKey = _snakeToCamel(key);
    if (value is Variable) {
      final val = value.value;
      if (val is DateTime) {
        return MapEntry(camelKey, val.toIso8601String());
      }
      return MapEntry(camelKey, val);
    }
    return MapEntry(camelKey, null);
  });
}

@DriftAccessor(tables: [Products, Categories])
class ProductsDao extends DatabaseAccessor<AppDatabase> with _$ProductsDaoMixin {
  ProductsDao(super.db);

  Stream<List<Product>> watchAll(String businessId) =>
      (select(products)
            ..where((p) => p.businessId.equals(businessId) & p.isActive.equals(true))
            ..orderBy([(p) => OrderingTerm.asc(p.name)]))
          .watch();

  Future<List<Product>> getLowStock(String businessId) =>
      (select(products)
            ..where((p) =>
                p.businessId.equals(businessId) &
                p.isActive.equals(true))
            ..orderBy([(p) => OrderingTerm.asc(p.stock)]))
          .get()
          .then((rows) => rows.where((p) => p.stock <= p.minStock).toList());

  Future<Product?> getById(String id) =>
      (select(products)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<void> upsert(ProductsCompanion product, {bool syncToCloud = true}) async {
    await into(products).insertOnConflictUpdate(product);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'prod_${product.id.value}_${DateTime.now().millisecondsSinceEpoch}',
        entity: 'products',
        entityId: product.id.value,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(product)),
      ));
    }
  }

  Future<List<Category>> getCategories(String businessId) =>
      (select(categories)..where((c) => c.businessId.equals(businessId))).get();

  Stream<List<Category>> watchCategories(String businessId) =>
      (select(categories)
            ..where((c) => c.businessId.equals(businessId))
            ..orderBy([(c) => OrderingTerm.asc(c.name)]))
          .watch();

  Future<Category?> getCategoryById(String id) =>
      (select(categories)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<void> upsertCategory(CategoriesCompanion category, {bool syncToCloud = true}) async {
    await into(categories).insertOnConflictUpdate(category);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'cat_${category.id.value}_${DateTime.now().millisecondsSinceEpoch}',
        entity: 'categories',
        entityId: category.id.value,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(category)),
      ));
    }
  }

  Future<void> deleteCategory(String id, {bool syncToCloud = true}) async {
    final existing = await getCategoryById(id);
    await (update(products)..where((p) => p.categoryId.equals(id)))
        .write(const ProductsCompanion(categoryId: Value(null)));
    await (delete(categories)..where((c) => c.id.equals(id))).go();
    if (syncToCloud && existing != null) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'cat_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'categories',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({'id': id, 'businessId': existing.businessId}),
      ));
    }
  }

  Future<void> updateStock(String productId, int newStock) async {
    final existing = await getById(productId);
    final now = DateTime.now();
    await (update(products)..where((p) => p.id.equals(productId)))
          .write(ProductsCompanion(
        stock: Value(newStock),
        updatedAt: Value(now),
      ));
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'prod_stock_${productId}_${now.millisecondsSinceEpoch}',
      entity: 'products',
      entityId: productId,
      operation: 'update',
      data: jsonEncode({
        'id': productId,
        if (existing != null) 'businessId': existing.businessId,
        'stock': newStock,
        'updatedAt': now.toIso8601String(),
      }),
    ));
  }

  /// Adjust stock by a relative delta (+ or -) and enqueue a Firestore atomic increment
  Future<int> adjustStock(
    String productId,
    int delta, {
    bool clampAtZero = true,
  }) async {
    final existing = await getById(productId);
    if (existing == null) return 0;

    final rawNext = existing.stock + delta;
    final nextStock = clampAtZero && rawNext < 0 ? 0 : rawNext;
    final actualDelta = nextStock - existing.stock;
    final now = DateTime.now();

    await (update(products)..where((p) => p.id.equals(productId))).write(
      ProductsCompanion(
        stock: Value(nextStock),
        updatedAt: Value(now),
      ),
    );

    if (actualDelta != 0) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'prod_delta_${productId}_${now.microsecondsSinceEpoch}',
        entity: 'products',
        entityId: productId,
        operation: 'stock_delta',
        data: jsonEncode({
          'id': productId,
          'businessId': existing.businessId,
          'stockDelta': actualDelta,
          'stock': nextStock,
          'updatedAt': now.toIso8601String(),
        }),
      ));
    }

    return nextStock;
  }

  Stream<List<Product>> searchProducts(String businessId, String query) =>
      (select(products)
            ..where((p) =>
                p.businessId.equals(businessId) &
                p.isActive.equals(true) &
                (p.name.like('%$query%') | p.sku.like('%$query%'))))
          .watch();
}

@DriftAccessor(tables: [Invoices, InvoiceItems, Products, InvoicePayments])
class InvoicesDao extends DatabaseAccessor<AppDatabase>
    with _$InvoicesDaoMixin {
  InvoicesDao(super.db);

  Stream<List<Invoice>> watchAll(String businessId) =>
      (select(invoices)
            ..where((i) => i.businessId.equals(businessId))
            ..orderBy([(i) => OrderingTerm.desc(i.createdAt)]))
          .watch();

  Future<List<InvoiceItem>> getItems(String invoiceId) =>
      (select(invoiceItems)..where((i) => i.invoiceId.equals(invoiceId))).get();

  Future<Invoice?> getById(String id) =>
      (select(invoices)..where((i) => i.id.equals(id))).getSingleOrNull();

  Future<String> insertInvoice(InvoicesCompanion invoice) async {
    final now = DateTime.now();
    final withDates = invoice.copyWith(
      createdAt: invoice.createdAt.present ? invoice.createdAt : Value(now),
      issuedAt: invoice.issuedAt.present ? invoice.issuedAt : Value(now),
      updatedAt: invoice.updatedAt.present ? invoice.updatedAt : Value(now),
    );
    final row = await into(invoices).insertReturning(withDates);
    final map = _mapCompanion(withDates)..['id'] = row.id;
    map['createdAt'] = row.createdAt.toIso8601String();
    map['issuedAt'] = row.issuedAt.toIso8601String();
    map['updatedAt'] = row.updatedAt.toIso8601String();

    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'inv_${row.id}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'invoices',
      entityId: row.id,
      operation: 'insert',
      data: jsonEncode(map),
    ));
    return row.id;
  }

  Future<void> upsert(InvoicesCompanion invoice) async {
    await into(invoices).insertOnConflictUpdate(invoice);
  }

  Future<void> updateInvoice(InvoicesCompanion invoice) async {
    final now = DateTime.now();
    final withUpdated = invoice.copyWith(updatedAt: Value(now));
    await (update(invoices)..where((i) => i.id.equals(invoice.id.value)))
        .write(withUpdated);

    final existing = await getById(invoice.id.value);
    if (existing != null) {
      final map = _mapCompanion(withUpdated)
        ..['id'] = existing.id
        ..['businessId'] = existing.businessId
        ..['createdAt'] = existing.createdAt.toIso8601String()
        ..['issuedAt'] = existing.issuedAt.toIso8601String()
        ..['updatedAt'] = now.toIso8601String();
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'inv_upd_${existing.id}_${now.microsecondsSinceEpoch}',
        entity: 'invoices',
        entityId: existing.id,
        operation: 'upsert',
        data: jsonEncode(map),
      ));
    }
  }

  Future<void> replaceItems(
    String invoiceId,
    List<InvoiceItemsCompanion> newItems,
  ) async {
    final existingItems = await getItems(invoiceId);
    await (delete(invoiceItems)..where((i) => i.invoiceId.equals(invoiceId))).go();
    final now = DateTime.now();
    for (final old in existingItems) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'inv_item_del_${old.id}_${now.microsecondsSinceEpoch}',
        entity: 'invoice_items',
        entityId: old.id,
        operation: 'delete',
        data: jsonEncode({'id': old.id, 'invoiceId': invoiceId}),
      ));
    }
    for (final item in newItems) {
      await insertItem(item);
    }
  }

  Stream<List<InvoicePayment>> watchPaymentsForInvoice(String invoiceId) =>
      (select(invoicePayments)
            ..where((p) => p.invoiceId.equals(invoiceId))
            ..orderBy([(p) => OrderingTerm.desc(p.paidAt)]))
          .watch();

  Stream<List<InvoicePayment>> watchAllPayments(String businessId) =>
      (select(invoicePayments)..where((p) => p.businessId.equals(businessId)))
          .watch();

  Future<void> addPayment(InvoicePaymentsCompanion payment) async {
    final now = DateTime.now();
    final withDate = payment.paidAt.present
        ? payment
        : payment.copyWith(paidAt: Value(now));
    await into(invoicePayments).insert(withDate);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'inv_pay_${withDate.id.value}_${now.microsecondsSinceEpoch}',
      entity: 'invoice_payments',
      entityId: withDate.id.value,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(withDate)),
    ));
  }

  Future<void> upsertItem(InvoiceItemsCompanion item) async {
    await into(invoiceItems).insertOnConflictUpdate(item);
  }

  Future<void> insertItem(InvoiceItemsCompanion item) async {
    await into(invoiceItems).insert(item);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'inv_item_${item.id.value}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'invoice_items',
      entityId: item.id.value,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(item)),
    ));
  }

  Future<void> updateStatus(String id, String status) async {
    await (update(invoices)..where((i) => i.id.equals(id)))
          .write(InvoicesCompanion(
        status: Value(status),
        updatedAt: Value(DateTime.now()),
      ));
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'inv_status_${id}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'invoices',
      entityId: id,
      operation: 'update',
      data: jsonEncode({'id': id, 'status': status, 'updatedAt': DateTime.now().toIso8601String()}),
    ));
  }

  Future<double> getTotalSales(String businessId,
      {DateTime? from, DateTime? to}) async {
    final query = select(invoices)
      ..where((i) =>
          i.businessId.equals(businessId) &
          i.status.equals('paid'));
    if (from != null) {
      query.where((i) => i.createdAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((i) => i.createdAt.isSmallerOrEqualValue(to));
    }
    final result = await query.get();
    double total = 0.0;
    for (final i in result) { total += i.total; }
    return total;
  }

  Future<List<Invoice>> getByStatus(String businessId, String status) =>
      (select(invoices)
            ..where((i) => i.businessId.equals(businessId) & i.status.equals(status))
            ..orderBy([(i) => OrderingTerm.desc(i.createdAt)]))
          .get();

  Future<List<Invoice>> getAll(String businessId) =>
      (select(invoices)
            ..where((i) => i.businessId.equals(businessId))
            ..orderBy([(i) => OrderingTerm.desc(i.createdAt)]))
          .get();

  Future<List<Invoice>> getByCustomer(String customerId) =>
      (select(invoices)
            ..where((i) => i.customerId.equals(customerId))
            ..orderBy([(i) => OrderingTerm.desc(i.createdAt)]))
          .get();

  Future<List<Invoice>> getByDateRange(String businessId, DateTime start, DateTime end) =>
      (select(invoices)
            ..where((i) => i.businessId.equals(businessId))
            ..where((i) => i.createdAt.isBetweenValues(start, end))
            ..orderBy([(i) => OrderingTerm.desc(i.createdAt)]))
          .get();

  Future<void> markSynced(String id) =>
      (update(invoices)..where((i) => i.id.equals(id)))
          .write(const InvoicesCompanion(synced: Value(true)));
}

@DriftAccessor(tables: [Customers])
class CustomersDao extends DatabaseAccessor<AppDatabase>
    with _$CustomersDaoMixin {
  CustomersDao(super.db);

  Stream<List<Customer>> watchAll(String businessId) =>
      (select(customers)
            ..where((c) => c.businessId.equals(businessId))
            ..orderBy([(c) => OrderingTerm.asc(c.name)]))
          .watch();

  Future<Customer?> getById(String id) =>
      (select(customers)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<void> upsert(CustomersCompanion customer, {bool syncToCloud = true}) async {
    await into(customers).insertOnConflictUpdate(customer);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'cust_${customer.id.value}_${DateTime.now().millisecondsSinceEpoch}',
        entity: 'customers',
        entityId: customer.id.value,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(customer)),
      ));
    }
  }

  Future<List<Customer>> search(String businessId, String query) =>
      (select(customers)
            ..where((c) =>
                c.businessId.equals(businessId) &
                (c.name.like('%$query%') | c.phone.like('%$query%'))))
          .get();

  Future<void> deleteCustomer(String id, {bool syncToCloud = true}) async {
    final existing = await getById(id);
    await (delete(customers)..where((c) => c.id.equals(id))).go();
    if (syncToCloud && existing != null) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'cust_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'customers',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({'id': id, 'businessId': existing.businessId}),
      ));
    }
  }
}

@DriftAccessor(tables: [SyncQueue])
class SyncDao extends DatabaseAccessor<AppDatabase> with _$SyncDaoMixin {
  SyncDao(super.db);

  Future<List<SyncQueueData>> getPending() =>
      (select(syncQueue)..where((s) => s.processed.equals(false))).get();

  Stream<int> watchPendingCount() =>
      (select(syncQueue)..where((s) => s.processed.equals(false)))
          .watch()
          .map((list) => list.length);

  Future<Set<String>> getPendingEntityIds(String entity) async {
    final rows = await (select(syncQueue)
          ..where((s) => s.entity.equals(entity) & s.processed.equals(false)))
        .get();
    return rows.map((r) => r.entityId).toSet();
  }

  Future<void> enqueue(SyncQueueCompanion entry) =>
      into(syncQueue).insert(entry);

  Future<void> markProcessed(String id) =>
      (update(syncQueue)..where((s) => s.id.equals(id)))
          .write(const SyncQueueCompanion(processed: Value(true)));

  Future<void> clearProcessed() =>
      (delete(syncQueue)..where((s) => s.processed.equals(true))).go();
}

@DriftAccessor(tables: [Businesses, AppSettings])
class BusinessDao extends DatabaseAccessor<AppDatabase> with _$BusinessDaoMixin {
  BusinessDao(super.db);

  Future<BusinessesData?> getBusiness(String id) =>
      (select(businesses)..where((b) => b.id.equals(id))).getSingleOrNull();

  Stream<BusinessesData?> watchBusiness(String id) =>
      (select(businesses)..where((b) => b.id.equals(id))).watchSingleOrNull();

  Future<List<BusinessesData>> getAllBranches() =>
      select(businesses).get();

  Future<void> upsert(BusinessesCompanion business, {bool syncToCloud = true}) async {
    await into(businesses).insertOnConflictUpdate(business);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'biz_${business.id.value}_${DateTime.now().millisecondsSinceEpoch}',
        entity: 'businesses',
        entityId: business.id.value,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(business)),
      ));
    }
  }

  Future<String?> getSetting(String key) async {
    final row = await (select(appSettings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Stream<String?> watchSetting(String key) =>
      (select(appSettings)..where((s) => s.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => row?.value);

  Future<void> setSetting(
    String key,
    String value, {
    String? businessId,
    bool syncToCloud = true,
  }) async {
    await into(appSettings)
        .insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));
    if (syncToCloud && businessId != null && businessId.isNotEmpty) {
      final now = DateTime.now();
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'setting_${key}_${now.microsecondsSinceEpoch}',
        entity: 'app_settings',
        entityId: key,
        operation: 'upsert',
        data: jsonEncode({
          'key': key,
          'value': value,
          'businessId': businessId,
          'updatedAt': now.toIso8601String(),
        }),
      ));
    }
  }
}

@DriftAccessor(tables: [Expenses])
class ExpensesDao extends DatabaseAccessor<AppDatabase> with _$ExpensesDaoMixin {
  ExpensesDao(super.db);

  Stream<List<Expense>> watchAllByBusiness(String businessId) {
    return (select(expenses)
          ..where((e) => e.businessId.equals(businessId))
          ..orderBy([(e) => OrderingTerm(expression: e.date, mode: OrderingMode.desc)]))
        .watch();
  }
  
  Future<List<Expense>> getByDateRange(String businessId, DateTime start, DateTime end) {
    return (select(expenses)
          ..where((e) => e.businessId.equals(businessId))
          ..where((e) => e.date.isBetweenValues(start, end))
          ..orderBy([(e) => OrderingTerm(expression: e.date, mode: OrderingMode.asc)]))
        .get();
  }

  Future<Expense?> getById(String id) =>
      (select(expenses)..where((e) => e.id.equals(id))).getSingleOrNull();

  Future<void> upsert(ExpensesCompanion expense) async {
    await into(expenses).insertOnConflictUpdate(expense);
    // Note: Manual enqueuing is NOT done here if we are pulling from cloud 
    // to avoid cycles. DAOs should handle local-to-cloud sync elsewhere 
    // or take a flag. For now, pullFromCloud will use this.
  }

  Future<void> insertExpense(ExpensesCompanion expense) async {
    final now = DateTime.now();
    final withUpdated = expense.updatedAt.present
        ? expense
        : expense.copyWith(updatedAt: Value(now));
    await into(expenses).insert(withUpdated);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'exp_${withUpdated.id.value}_${now.microsecondsSinceEpoch}',
      entity: 'expenses',
      entityId: withUpdated.id.value,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(withUpdated)),
    ));
  }

  Future<void> updateExpense(ExpensesCompanion expense) async {
    final now = DateTime.now();
    final withUpdated = expense.copyWith(updatedAt: Value(now));
    await (update(expenses)..where((e) => e.id.equals(expense.id.value)))
        .write(withUpdated);
    final existing = await getById(expense.id.value);
    final map = _mapCompanion(withUpdated)..['id'] = expense.id.value;
    if (existing != null) {
      map['businessId'] = existing.businessId;
    }
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'exp_upd_${expense.id.value}_${now.microsecondsSinceEpoch}',
      entity: 'expenses',
      entityId: expense.id.value,
      operation: 'upsert',
      data: jsonEncode(map),
    ));
  }

  Future<void> deleteExpense(String id, {bool syncToCloud = true}) async {
    final existing = await getById(id);
    await (delete(expenses)..where((e) => e.id.equals(id))).go();
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'exp_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'expenses',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({
          'id': id,
          if (existing != null) 'businessId': existing.businessId,
        }),
      ));
    }
  }
}
@DriftAccessor(tables: [NcfSequences])
class NcfDao extends DatabaseAccessor<AppDatabase> with _$NcfDaoMixin {
  NcfDao(super.db);

  Stream<List<NcfSequence>> watchAll(String businessId) =>
      (select(ncfSequences)..where((s) => s.businessId.equals(businessId))).watch();

  Future<NcfSequence?> getById(String id) =>
      (select(ncfSequences)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<void> upsert(NcfSequencesCompanion sequence, {bool syncToCloud = true}) async {
    await into(ncfSequences).insertOnConflictUpdate(sequence);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'ncf_${sequence.id.value}_${DateTime.now().millisecondsSinceEpoch}',
        entity: 'ncf_sequences',
        entityId: sequence.id.value,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(sequence)),
      ));
    }
  }

  Future<void> deleteSequence(String id, {bool syncToCloud = true}) async {
    final existing = await getById(id);
    await (delete(ncfSequences)..where((s) => s.id.equals(id))).go();
    if (syncToCloud && existing != null) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'ncf_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'ncf_sequences',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({'id': id, 'businessId': existing.businessId}),
      ));
    }
  }

  Future<String?> getNextNCF(String businessId, String type) async {
    final seq = await (select(ncfSequences)
          ..where((s) =>
              s.businessId.equals(businessId) &
              s.type.equals(type) &
              s.isActive.equals(true)))
        .getSingleOrNull();

    if (seq == null) return null;

    final nextVal = seq.lastUsed + 1;
    if (nextVal > seq.to) return null;

    final now = DateTime.now();

    // Update last used and updatedAt locally
    await (update(ncfSequences)..where((s) => s.id.equals(seq.id)))
        .write(NcfSequencesCompanion(
      lastUsed: Value(nextVal),
      updatedAt: Value(now),
    ));

    // Enqueue NCF sequence advance so other devices stay synchronized
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'ncf_next_${seq.id}_${now.microsecondsSinceEpoch}',
      entity: 'ncf_sequences',
      entityId: seq.id,
      operation: 'upsert',
      data: jsonEncode({
        'id': seq.id,
        'type': seq.type,
        'prefix': seq.prefix,
        'from': seq.from,
        'to': seq.to,
        'lastUsed': nextVal,
        'businessId': seq.businessId,
        'isActive': seq.isActive,
        'updatedAt': now.toIso8601String(),
      }),
    ));

    // Warning if running low (less than 10 left)
    const int lowThreshold = 10;
    final remaining = seq.to - nextVal;
    if (remaining < lowThreshold) {
      // We could return a tuple or use a separate stream, but for simplicity 
      // let's just log it or handle it in the UI by checking remaining elsewhere.
    }

    // Format B0100000001
    return '${seq.prefix}${seq.type}${nextVal.toString().padLeft(8, '0')}';
  }

  Future<int> getRemainingNCF(String businessId, String type) async {
    final seq = await (select(ncfSequences)
          ..where((s) =>
              s.businessId.equals(businessId) &
              s.type.equals(type) &
              s.isActive.equals(true)))
        .getSingleOrNull();
    if (seq == null) return 0;
    return seq.to - seq.lastUsed;
  }
}

@DriftAccessor(tables: [Quotes, QuoteItems])
class QuotesDao extends DatabaseAccessor<AppDatabase> with _$QuotesDaoMixin {
  QuotesDao(super.db);

  Stream<List<Quote>> watchAll(String businessId) =>
      (select(quotes)
            ..where((q) => q.businessId.equals(businessId))
            ..orderBy([(q) => OrderingTerm.desc(q.createdAt)]))
          .watch();

  Future<List<QuoteItem>> getItems(String quoteId) =>
      (select(quoteItems)..where((i) => i.quoteId.equals(quoteId))).get();

  Future<Quote?> getById(String id) =>
      (select(quotes)..where((q) => q.id.equals(id))).getSingleOrNull();

  Future<String> insertQuote(QuotesCompanion quote) async {
    final id = await into(quotes).insertReturning(quote).then((q) => q.id);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'quo_${id}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'quotes',
      entityId: id,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(quote)..['id'] = id),
    ));
    return id;
  }

  Future<void> upsert(QuotesCompanion quote) async {
    await into(quotes).insertOnConflictUpdate(quote);
  }

  Future<void> upsertItem(QuoteItemsCompanion item) async {
    await into(quoteItems).insertOnConflictUpdate(item);
  }

  Future<void> insertItem(QuoteItemsCompanion item) async {
    await into(quoteItems).insert(item);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'quo_item_${item.id.value}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'quote_items',
      entityId: item.id.value,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(item)),
    ));
  }

  Future<void> updateStatus(String id, String status) async {
    await (update(quotes)..where((q) => q.id.equals(id)))
          .write(QuotesCompanion(status: Value(status), updatedAt: Value(DateTime.now())));
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'quo_status_${id}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'quotes',
      entityId: id,
      operation: 'update',
      data: jsonEncode({'id': id, 'status': status, 'updatedAt': DateTime.now().toIso8601String()}),
    ));
  }

  Future<void> deleteQuote(String id, {bool syncToCloud = true}) async {
    final existing = await getById(id);
    await (delete(quoteItems)..where((i) => i.quoteId.equals(id))).go();
    await (delete(quotes)..where((q) => q.id.equals(id))).go();
    if (syncToCloud && existing != null) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'quo_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'quotes',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({'id': id, 'businessId': existing.businessId}),
      ));
    }
  }
}

@DriftAccessor(tables: [Suppliers])
class SuppliersDao extends DatabaseAccessor<AppDatabase> with _$SuppliersDaoMixin {
  SuppliersDao(super.db);

  Stream<List<Supplier>> watchAll(String businessId) =>
      (select(suppliers)
            ..where((s) => s.businessId.equals(businessId))
            ..orderBy([(s) => OrderingTerm.asc(s.name)]))
          .watch();

  Future<void> upsert(SuppliersCompanion supplier, {bool syncToCloud = true}) async {
    await into(suppliers).insertOnConflictUpdate(supplier);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'sup_${supplier.id.value}_${DateTime.now().millisecondsSinceEpoch}',
        entity: 'suppliers',
        entityId: supplier.id.value,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(supplier)),
      ));
    }
  }

  Future<Supplier?> getById(String id) =>
      (select(suppliers)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<void> deleteSupplier(String id, {bool syncToCloud = true}) async {
    final existing = await getById(id);
    await (delete(suppliers)..where((s) => s.id.equals(id))).go();
    if (syncToCloud && existing != null) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'sup_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'suppliers',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({'id': id, 'businessId': existing.businessId}),
      ));
    }
  }
}

@DriftAccessor(tables: [AppUsers])
class AuthDao extends DatabaseAccessor<AppDatabase> with _$AuthDaoMixin {
  AuthDao(super.db);

  Stream<List<AppUser>> watchByBusiness(String businessId) =>
      (select(appUsers)
            ..where((u) => u.businessId.equals(businessId))
            ..orderBy([(u) => OrderingTerm.asc(u.email)]))
          .watch();

  Future<AppUser?> getById(String id) =>
      (select(appUsers)..where((u) => u.id.equals(id))).getSingleOrNull();

  Future<AppUser?> login(String email, String password) async {
    final user = await (select(appUsers)..where((u) => u.email.equals(email)))
        .getSingleOrNull();
    if (user == null) return null;
    if (!PasswordHasher.verifyPassword(password, user.passwordHash)) {
      return null;
    }

    // Transparently upgrade legacy plaintext local passwords to PBKDF2 hash
    if (!PasswordHasher.isHashed(user.passwordHash)) {
      final upgradedHash = PasswordHasher.hashPassword(password);
      await (update(appUsers)..where((u) => u.id.equals(user.id)))
          .write(AppUsersCompanion(passwordHash: Value(upgradedHash)));
      return user.copyWith(passwordHash: upgradedHash);
    }

    return user;
  }

  Future<void> upsert(AppUsersCompanion user) async {
    await into(appUsers).insertOnConflictUpdate(user);
  }

  Future<void> register(AppUsersCompanion user) async {
    final rawSecret = user.passwordHash.present ? user.passwordHash.value : '';
    final hashedSecret = PasswordHasher.isHashed(rawSecret)
        ? rawSecret
        : PasswordHasher.hashPassword(rawSecret);
    final securedUser = user.copyWith(passwordHash: Value(hashedSecret));

    await into(appUsers).insert(securedUser);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'user_${securedUser.id.value}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'users',
      entityId: securedUser.id.value,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(securedUser)),
    ));
  }

  Future<void> updateUser({
    required String id,
    required String email,
    required String role,
    required String businessId,
    String? newPassword,
    bool syncToCloud = true,
  }) async {
    final existing = await getById(id);
    if (existing == null) return;

    final nextHash = (newPassword != null && newPassword.trim().isNotEmpty)
        ? PasswordHasher.hashPassword(newPassword.trim())
        : existing.passwordHash;

    final companion = AppUsersCompanion(
      id: Value(id),
      email: Value(email.trim()),
      passwordHash: Value(nextHash),
      role: Value(role),
      businessId: Value(businessId),
    );

    await into(appUsers).insertOnConflictUpdate(companion);
    if (syncToCloud) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'user_upd_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'users',
        entityId: id,
        operation: 'upsert',
        data: jsonEncode(_mapCompanion(companion)..['updatedAt'] = DateTime.now().toIso8601String()),
      ));
    }
  }

  Future<void> deleteUser(String id, {bool syncToCloud = true}) async {
    final existing = await getById(id);
    await (delete(appUsers)..where((u) => u.id.equals(id))).go();
    if (syncToCloud && existing != null) {
      await db.syncDao.enqueue(SyncQueueCompanion.insert(
        id: 'user_del_${id}_${DateTime.now().microsecondsSinceEpoch}',
        entity: 'users',
        entityId: id,
        operation: 'delete',
        data: jsonEncode({'id': id, 'businessId': existing.businessId}),
      ));
    }
  }
}

@DriftAccessor(tables: [CashSessions])
class CashSessionsDao extends DatabaseAccessor<AppDatabase> with _$CashSessionsDaoMixin {
  CashSessionsDao(super.db);

  Future<CashSession?> getById(String id) =>
      (select(cashSessions)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<CashSession?> getActiveSession(String businessId, String cashierId) =>
      (select(cashSessions)
            ..where((s) => 
                s.businessId.equals(businessId) & 
                s.cashierId.equals(cashierId) & 
                s.status.equals('open')))
          .getSingleOrNull();

  Stream<CashSession?> watchActiveSession(String businessId, String cashierId) =>
      (select(cashSessions)
            ..where((s) => 
                s.businessId.equals(businessId) & 
                s.cashierId.equals(cashierId) & 
                s.status.equals('open')))
          .watchSingleOrNull();

  Future<void> openSession(CashSessionsCompanion session) async {
    await into(cashSessions).insert(session);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'session_${session.id.value}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'cash_sessions',
      entityId: session.id.value,
      operation: 'insert',
      data: jsonEncode(_mapCompanion(session)),
    ));
  }

  Future<void> closeSession(CashSessionsCompanion session) async {
    await update(cashSessions).replace(session);
    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'session_${session.id.value}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'cash_sessions',
      entityId: session.id.value,
      operation: 'update',
      data: jsonEncode(_mapCompanion(session)),
    ));
  }
}

@DriftAccessor(tables: [PurchaseOrders, PurchaseOrderItems, Products])
class PurchaseOrdersDao extends DatabaseAccessor<AppDatabase> with _$PurchaseOrdersDaoMixin {
  PurchaseOrdersDao(super.db);

  Stream<List<PurchaseOrder>> watchAll(String businessId) =>
      (select(purchaseOrders)
            ..where((o) => o.businessId.equals(businessId))
            ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
          .watch();

  Future<PurchaseOrder?> getById(String id) =>
      (select(purchaseOrders)..where((o) => o.id.equals(id))).getSingleOrNull();

  Future<List<PurchaseOrderItem>> getItems(String orderId) =>
      (select(purchaseOrderItems)..where((i) => i.orderId.equals(orderId))).get();

  Future<void> updateStatus(String id, String status) async {
    await (update(purchaseOrders)..where((o) => o.id.equals(id)))
        .write(PurchaseOrdersCompanion(status: Value(status)));

    await db.syncDao.enqueue(SyncQueueCompanion.insert(
      id: 'po_status_${id}_${DateTime.now().millisecondsSinceEpoch}',
      entity: 'purchase_orders',
      entityId: id,
      operation: 'update',
      data: jsonEncode({'id': id, 'status': status, 'updatedAt': DateTime.now().toIso8601String()}),
    ));
  }

  Future<void> receiveOrder(String orderId) async {
    await transaction(() async {
      final items = await getItems(orderId);
      for (final item in items) {
        if (item.productId != null) {
          await db.productsDao.adjustStock(
            item.productId!,
            item.quantity,
            clampAtZero: false,
          );
        }
      }
      await updateStatus(orderId, 'received');
    });
  }
}
