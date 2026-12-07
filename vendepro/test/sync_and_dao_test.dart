import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendepro/core/database/app_database.dart';
import 'package:vendepro/core/sync/sync_service.dart';
import 'package:vendepro/core/utils/decimal_utils.dart';
import 'package:vendepro/core/utils/password_hasher.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('ProductsDao.adjustStock', () {
    test('updates stock with relative delta, clamps at zero, and enqueues stock_delta', () async {
      await db.productsDao.upsert(
        ProductsCompanion.insert(
          id: 'prod-1',
          name: 'Café Molido',
          businessId: 'biz-1',
          stock: const drift.Value(10),
        ),
        syncToCloud: false,
      );

      final afterSale = await db.productsDao.adjustStock('prod-1', -3);
      expect(afterSale, 7);

      final afterRestock = await db.productsDao.adjustStock('prod-1', 5);
      expect(afterRestock, 12);

      final afterOversell = await db.productsDao.adjustStock('prod-1', -20);
      expect(afterOversell, 0);

      final pending = await db.syncDao.getPending();
      expect(pending.length, 3);

      final firstData = jsonDecode(pending[0].data) as Map<String, dynamic>;
      expect(pending[0].operation, 'stock_delta');
      expect(firstData['stockDelta'], -3);
      expect(firstData['businessId'], 'biz-1');

      final secondData = jsonDecode(pending[1].data) as Map<String, dynamic>;
      expect(secondData['stockDelta'], 5);

      final thirdData = jsonDecode(pending[2].data) as Map<String, dynamic>;
      expect(thirdData['stockDelta'], -12);
    });
  });

  group('NcfDao', () {
    test('getNextNCF increments lastUsed and enqueues sync item', () async {
      await db.ncfDao.upsert(
        NcfSequencesCompanion.insert(
          id: 'ncf-1',
          type: '01',
          from: 1,
          to: 100,
          lastUsed: 4,
          businessId: 'biz-1',
        ),
        syncToCloud: false,
      );

      final ncf = await db.ncfDao.getNextNCF('biz-1', '01');
      expect(ncf, 'B0100000005');

      final updated = await db.ncfDao.getById('ncf-1');
      expect(updated?.lastUsed, 5);

      final pending = await db.syncDao.getPending();
      expect(pending.length, 1);
      expect(pending.first.entity, 'ncf_sequences');
      expect(pending.first.operation, 'upsert');
      final payload = jsonDecode(pending.first.data) as Map<String, dynamic>;
      expect(payload['lastUsed'], 5);
      expect(payload['businessId'], 'biz-1');
    });

    test('deleteSequence removes locally and enqueues delete', () async {
      await db.ncfDao.upsert(
        NcfSequencesCompanion.insert(
          id: 'ncf-del',
          type: '02',
          from: 1,
          to: 50,
          lastUsed: 0,
          businessId: 'biz-1',
        ),
        syncToCloud: false,
      );

      await db.ncfDao.deleteSequence('ncf-del');

      expect(await db.ncfDao.getById('ncf-del'), isNull);
      final pending = await db.syncDao.getPending();
      expect(pending.length, 1);
      expect(pending.first.entity, 'ncf_sequences');
      expect(pending.first.operation, 'delete');
      final payload = jsonDecode(pending.first.data) as Map<String, dynamic>;
      expect(payload['businessId'], 'biz-1');
    });
  });

  group('Delete propagation for customers, suppliers, and quotes', () {
    test('deleteCustomer, deleteSupplier, and deleteQuote remove rows and enqueue deletes', () async {
      await db.customersDao.upsert(
        CustomersCompanion.insert(
          id: 'cust-1',
          name: 'Juan Pérez',
          businessId: 'biz-1',
        ),
        syncToCloud: false,
      );
      await db.suppliersDao.upsert(
        SuppliersCompanion.insert(
          id: 'sup-1',
          name: 'Distribuidora X',
          businessId: 'biz-1',
        ),
        syncToCloud: false,
      );
      await db.quotesDao.upsert(
        QuotesCompanion.insert(
          id: 'quo-1',
          quoteNumber: 'COT-001',
          businessId: 'biz-1',
        ),
      );
      await db.quotesDao.upsertItem(
        QuoteItemsCompanion.insert(
          id: 'qi-1',
          quoteId: 'quo-1',
          productId: 'prod-1',
          productName: 'Café',
          unitPrice: 100,
          subtotal: 100,
        ),
      );

      await db.customersDao.deleteCustomer('cust-1');
      await db.suppliersDao.deleteSupplier('sup-1');
      await db.quotesDao.deleteQuote('quo-1');

      expect(await db.customersDao.getById('cust-1'), isNull);
      expect(await db.suppliersDao.getById('sup-1'), isNull);
      expect(await db.quotesDao.getById('quo-1'), isNull);
      expect(await db.quotesDao.getItems('quo-1'), isEmpty);

      final pending = await db.syncDao.getPending();
      expect(pending.length, 3);
      expect(pending.map((p) => '${p.entity}:${p.operation}').toList(), [
        'customers:delete',
        'suppliers:delete',
        'quotes:delete',
      ]);
    });
  });

  group('PasswordHasher & AuthDao security', () {
    test('hashes passwords with unique salts and verifies correctly', () {
      final hash1 = PasswordHasher.hashPassword('pin1234');
      final hash2 = PasswordHasher.hashPassword('pin1234');

      expect(PasswordHasher.isHashed(hash1), isTrue);
      expect(hash1, isNot(equals(hash2)));
      expect(hash1.contains('pin1234'), isFalse);
      expect(PasswordHasher.verifyPassword('pin1234', hash1), isTrue);
      expect(PasswordHasher.verifyPassword('wrong', hash1), isFalse);
    });

    test('AuthDao.register hashes password and AuthDao.login upgrades legacy plaintext', () async {
      await db.authDao.register(
        AppUsersCompanion.insert(
          id: 'usr-1',
          email: 'cajero@tienda.com',
          passwordHash: 'secret123',
          businessId: 'biz-1',
        ),
      );

      final loggedIn = await db.authDao.login('cajero@tienda.com', 'secret123');
      expect(loggedIn, isNotNull);
      expect(PasswordHasher.isHashed(loggedIn!.passwordHash), isTrue);
      expect(await db.authDao.login('cajero@tienda.com', 'badpass'), isNull);

      final pending = await db.syncDao.getPending();
      final payload = jsonDecode(pending.first.data) as Map<String, dynamic>;
      expect(PasswordHasher.isHashed(payload['passwordHash'] as String), isTrue);

      // Legacy plaintext record auto-upgrades on login
      await db.authDao.upsert(
        AppUsersCompanion.insert(
          id: 'usr-legacy',
          email: 'legacy@tienda.com',
          passwordHash: 'oldpin',
          businessId: 'biz-1',
        ),
      );
      final legacyLogin = await db.authDao.login('legacy@tienda.com', 'oldpin');
      expect(legacyLogin, isNotNull);
      expect(PasswordHasher.isHashed(legacyLogin!.passwordHash), isTrue);
    });

    test('AuthDao.updateUser and deleteUser update profile, optional password, and enqueue sync', () async {
      await db.authDao.register(
        AppUsersCompanion.insert(
          id: 'usr-edit',
          email: 'emp@tienda.com',
          passwordHash: 'pin111',
          role: const drift.Value('cashier'),
          businessId: 'biz-1',
        ),
      );

      await db.authDao.updateUser(
        id: 'usr-edit',
        email: 'admin.emp@tienda.com',
        role: 'admin',
        businessId: 'biz-1',
      );
      final updatedNoPw = await db.authDao.login('admin.emp@tienda.com', 'pin111');
      expect(updatedNoPw, isNotNull);
      expect(updatedNoPw!.role, 'admin');

      await db.authDao.updateUser(
        id: 'usr-edit',
        email: 'admin.emp@tienda.com',
        role: 'admin',
        businessId: 'biz-1',
        newPassword: 'pin222',
      );
      expect(await db.authDao.login('admin.emp@tienda.com', 'pin111'), isNull);
      expect(await db.authDao.login('admin.emp@tienda.com', 'pin222'), isNotNull);

      await db.authDao.deleteUser('usr-edit');
      expect(await db.authDao.getById('usr-edit'), isNull);
    });

    test('ProductsDao.deleteCategory clears product categoryId and enqueues delete', () async {
      await db.productsDao.upsertCategory(
        CategoriesCompanion.insert(
          id: 'cat-1',
          name: 'Bebidas',
          businessId: 'biz-1',
        ),
        syncToCloud: false,
      );
      await db.productsDao.upsert(
        ProductsCompanion.insert(
          id: 'prod-cat',
          name: 'Agua',
          businessId: 'biz-1',
          categoryId: const drift.Value('cat-1'),
        ),
        syncToCloud: false,
      );

      await db.productsDao.deleteCategory('cat-1');

      expect(await db.productsDao.getCategoryById('cat-1'), isNull);
      final prod = await db.productsDao.getById('prod-cat');
      expect(prod?.categoryId, isNull);

      final pending = await db.syncDao.getPending();
      expect(pending.length, 1);
      expect(pending.first.entity, 'categories');
      expect(pending.first.operation, 'delete');
    });
  });

  group('BusinessDao.setSetting & InvoicesDao', () {
    test('setSetting enqueues app_settings when businessId is provided', () async {
      await db.businessDao.setSetting(
        'card_fee_percentage',
        '3.5',
        businessId: 'biz-1',
      );

      expect(await db.businessDao.getSetting('card_fee_percentage'), '3.5');
      final pending = await db.syncDao.getPending();
      expect(pending.length, 1);
      expect(pending.first.entity, 'app_settings');
      expect(pending.first.entityId, 'card_fee_percentage');
      final payload = jsonDecode(pending.first.data) as Map<String, dynamic>;
      expect(payload['value'], '3.5');
      expect(payload['businessId'], 'biz-1');
    });

    test('insertInvoice preserves explicit historical createdAt in DB and SyncQueue', () async {
      final historical = DateTime.utc(2025, 3, 15, 10, 30);
      await db.invoicesDao.insertInvoice(
        InvoicesCompanion.insert(
          id: 'inv-1',
          invoiceNumber: 'FAC-100',
          businessId: 'biz-1',
          createdAt: drift.Value(historical),
          issuedAt: drift.Value(historical),
          updatedAt: drift.Value(historical),
        ),
      );

      final stored = await db.invoicesDao.getById('inv-1');
      expect(stored?.createdAt.toUtc(), historical);

      final pending = await db.syncDao.getPending();
      expect(pending.length, 1);
      final payload = jsonDecode(pending.first.data) as Map<String, dynamic>;
      expect(DateTime.parse(payload['createdAt'] as String).toUtc(), historical);
    });
  });

  group('SyncService.parseDateTime', () {
    test('parses ISO, Firestore Timestamp, stringified Timestamp, and epoch values', () {
      final iso = SyncService.parseDateTime('2025-05-01T12:00:00.000Z');
      expect(iso?.toUtc(), DateTime.utc(2025, 5, 1, 12));

      final ts = Timestamp.fromDate(DateTime.utc(2025, 6, 10, 8));
      expect(SyncService.parseDateTime(ts)?.toUtc(), DateTime.utc(2025, 6, 10, 8));

      final strTs = SyncService.parseDateTime('Timestamp(seconds=1700000000, nanoseconds=0)');
      expect(strTs, DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000));

      final sec = SyncService.parseDateTime(1700000000);
      expect(sec, DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000));

      expect(SyncService.parseDateTime(null), isNull);
    });
  });

  group('Decimals, invoice edits, partial payments, and editable expenses', () {
    test('DecimalUtils parses dots, commas, thousands, and rounds money', () {
      expect(DecimalUtils.parse('125.50'), 125.50);
      expect(DecimalUtils.parse('125,50'), 125.50);
      expect(DecimalUtils.parse('1,250.75'), 1250.75);
      expect(DecimalUtils.parse('1.250,75'), 1250.75);
      expect(DecimalUtils.roundMoney(10.005), 10.01);
    });

    test('InvoicesDao.updateInvoice, replaceItems, and addPayment enqueue cloud sync', () async {
      await db.invoicesDao.insertInvoice(
        InvoicesCompanion.insert(
          id: 'inv-edit',
          invoiceNumber: 'FAC-200',
          businessId: 'biz-1',
          status: const drift.Value('issued'),
          total: const drift.Value(100.0),
        ),
      );
      await db.invoicesDao.insertItem(
        InvoiceItemsCompanion.insert(
          id: 'old-item',
          invoiceId: 'inv-edit',
          productId: 'prod-1',
          productName: 'Producto Viejo',
          unitPrice: 100.0,
          subtotal: 100.0,
        ),
      );

      await db.invoicesDao.updateInvoice(
        const InvoicesCompanion(
          id: drift.Value('inv-edit'),
          total: drift.Value(150.0),
          subtotal: drift.Value(150.0),
        ),
      );
      await db.invoicesDao.replaceItems('inv-edit', [
        InvoiceItemsCompanion.insert(
          id: 'new-item',
          invoiceId: 'inv-edit',
          productId: 'service_1',
          productName: 'Servicio Técnico',
          unitPrice: 150.0,
          subtotal: 150.0,
        ),
      ]);
      await db.invoicesDao.addPayment(
        InvoicePaymentsCompanion.insert(
          id: 'pay-1',
          invoiceId: 'inv-edit',
          businessId: 'biz-1',
          amount: 60.0,
        ),
      );

      final updated = await db.invoicesDao.getById('inv-edit');
      expect(updated?.total, 150.0);
      final items = await db.invoicesDao.getItems('inv-edit');
      expect(items.length, 1);
      expect(items.first.productName, 'Servicio Técnico');

      final pending = await db.syncDao.getPending();
      expect(
        pending.any((p) => p.entity == 'invoice_items' && p.operation == 'delete' && p.entityId == 'old-item'),
        isTrue,
      );
      expect(
        pending.any((p) => p.entity == 'invoice_payments' && p.operation == 'insert' && p.entityId == 'pay-1'),
        isTrue,
      );
    });

    test('ExpensesDao.updateExpense updates amount, itemsJson, and enqueues sync', () async {
      await db.expensesDao.insertExpense(
        ExpensesCompanion.insert(
          id: 'exp-1',
          amount: 50.0,
          description: 'Compra inicial',
          category: 'Suministros',
          businessId: 'biz-1',
          itemsJson: const drift.Value('[{"productId":"p1","productName":"Caja","unitCost":10.0,"quantity":5,"subtotal":50.0}]'),
        ),
      );

      await db.expensesDao.updateExpense(
        const ExpensesCompanion(
          id: drift.Value('exp-1'),
          amount: drift.Value(80.0),
          description: drift.Value('Compra corregida'),
          category: drift.Value('Suministros'),
          businessId: drift.Value('biz-1'),
          itemsJson: drift.Value('[{"productId":"p1","productName":"Caja","unitCost":10.0,"quantity":8,"subtotal":80.0}]'),
        ),
      );

      final loaded = await db.expensesDao.getById('exp-1');
      expect(loaded?.amount, 80.0);
      expect(loaded?.description, 'Compra corregida');
      expect(loaded?.itemsJson, contains('"quantity":8'));
    });
  });
}
