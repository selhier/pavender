// lib/core/database/tables/tables.dart
import 'package:drift/drift.dart';

// Business configuration table
class Businesses extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get logoPath => text().nullable()();
  TextColumn get currency => text().withDefault(const Constant('USD'))();
  TextColumn get currencySymbol => text().withDefault(const Constant('\$'))();
  RealColumn get taxRate => real().withDefault(const Constant(0.0))();
  RealColumn get commissionRate => real().withDefault(const Constant(5.0))();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Product categories
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('📦'))();
  TextColumn get color => text().withDefault(const Constant('#6C63FF'))();
  TextColumn get businessId => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Products/Inventory
class Products extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  RealColumn get price => real().withDefault(const Constant(0.0))();
  RealColumn get cost => real().withDefault(const Constant(0.0))();
  IntColumn get stock => integer().withDefault(const Constant(0))();
  IntColumn get minStock => integer().withDefault(const Constant(5))();
  RealColumn get taxRate => real().withDefault(const Constant(0.18))();
  TextColumn get unit => text().withDefault(const Constant('unidad'))();
  TextColumn get categoryId => text().nullable()();
  TextColumn get brand => text().nullable()();
  TextColumn get subCategory => text().nullable()();
  TextColumn get imagePath => text().nullable()();
  TextColumn get businessId => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Customers
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get taxId => text().nullable()();
  TextColumn get businessId => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Invoices
class Invoices extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceNumber => text()();
  TextColumn get customerId => text().nullable()();
  TextColumn get customerName => text().nullable()();
  // status: draft, issued, paid, cancelled
  TextColumn get status => text().withDefault(const Constant('draft'))();
  RealColumn get subtotal => real().withDefault(const Constant(0.0))();
  RealColumn get taxAmount => real().withDefault(const Constant(0.0))();
  RealColumn get discountAmount => real().withDefault(const Constant(0.0))();
  RealColumn get total => real().withDefault(const Constant(0.0))();
  TextColumn get notes => text().nullable()();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  // DR Localization
  TextColumn get ncf => text().nullable()();
  TextColumn get ncfType => text().nullable()();
  TextColumn get customerTaxId => text().nullable()();
  
  TextColumn get currency => text().withDefault(const Constant('DOP'))();
  RealColumn get exchangeRate => real().withDefault(const Constant(1.0))();

  TextColumn get businessId => text()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get issuedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Invoice line items
class InvoiceItems extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text()();
  TextColumn get productId => text()();
  TextColumn get productName => text()();
  RealColumn get unitPrice => real()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  RealColumn get discount => real().withDefault(const Constant(0.0))();
  RealColumn get taxAmount => real().withDefault(const Constant(0.0))();
  RealColumn get subtotal => real()();

  @override
  Set<Column> get primaryKey => {id};
}

// Pending sync changes
class SyncQueue extends Table {
  TextColumn get id => text()();
  // entity: product, invoice, customer, business
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  // operation: create, update, delete
  TextColumn get operation => text()();
  TextColumn get data => text()(); // JSON
  BoolColumn get processed => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Quotes (Cotizaciones)
class Quotes extends Table {
  TextColumn get id => text()();
  TextColumn get quoteNumber => text()();
  TextColumn get customerId => text().nullable()();
  TextColumn get customerName => text().nullable()();
  // status: pending, converted, cancelled
  TextColumn get status => text().withDefault(const Constant('pending'))();
  RealColumn get subtotal => real().withDefault(const Constant(0.0))();
  RealColumn get taxAmount => real().withDefault(const Constant(0.0))();
  RealColumn get total => real().withDefault(const Constant(0.0))();
  TextColumn get currency => text().withDefault(const Constant('DOP'))();
  TextColumn get notes => text().nullable()();
  TextColumn get businessId => text()();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class QuoteItems extends Table {
  TextColumn get id => text()();
  TextColumn get quoteId => text()();
  TextColumn get productId => text()();
  TextColumn get productName => text()();
  RealColumn get unitPrice => real()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  RealColumn get taxAmount => real().withDefault(const Constant(0.0))();
  RealColumn get subtotal => real()();

  @override
  Set<Column> get primaryKey => {id};
}

// Suppliers (Proveedores)
class Suppliers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get rnc => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get businessId => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// App settings & preferences
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

// Local Users & Roles
class AppUsers extends Table {
  TextColumn get id => text()();
  TextColumn get email => text().unique()();
  TextColumn get passwordHash => text()();
  // role: admin, cashier
  TextColumn get role => text().withDefault(const Constant('cashier'))();
  TextColumn get businessId => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Expenses (Gastos/Egresos)
class Expenses extends Table {
  TextColumn get id => text()();
  RealColumn get amount => real()();
  TextColumn get description => text()();
  TextColumn get category => text()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get itemsJson => text().nullable()();
  DateTimeColumn get date => dateTime().withDefault(currentDateAndTime)();
  TextColumn get businessId => text()();
  TextColumn get status => text().withDefault(const Constant('paid'))(); // paid, pending
  BoolColumn get synced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// DR Localization - NCF Sequences
class NcfSequences extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()(); // 01, 02, etc.
  TextColumn get prefix => text().withDefault(const Constant('B'))();
  IntColumn get from => integer()();
  IntColumn get to => integer()();
  IntColumn get lastUsed => integer()();
  TextColumn get businessId => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Cash Drawer Sessions (Apertura y Cierre de turno)
class CashSessions extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text()();
  TextColumn get cashierId => text()();
  
  DateTimeColumn get openedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get closedAt => dateTime().nullable()();
  
  RealColumn get startingCash => real().withDefault(const Constant(0.0))();
  RealColumn get calculatedEndingCash => real().nullable()();
  RealColumn get actualEndingCash => real().nullable()();
  RealColumn get difference => real().nullable()();
  
  TextColumn get notes => text().nullable()();
  
  // open, closed
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Invoice Payments (Abonos parciales a facturas a crédito)
class InvoicePayments extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text()();
  TextColumn get businessId => text()();
  RealColumn get amount => real()();
  TextColumn get method => text().withDefault(const Constant('cash'))(); // cash, card, transfer
  TextColumn get notes => text().nullable()();
  DateTimeColumn get paidAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Purchase Orders (Órdenes de Compra a Proveedores)
class PurchaseOrders extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get supplierName => text()();
  TextColumn get status => text().withDefault(const Constant('draft'))(); // draft, sent, received
  RealColumn get total => real().withDefault(const Constant(0.0))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get expectedDate => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// Purchase Order Items
class PurchaseOrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text()();
  TextColumn get productId => text().nullable()();
  TextColumn get productName => text()();
  IntColumn get quantity => integer()();
  RealColumn get unitCost => real()();
  RealColumn get subtotal => real()();

  @override
  Set<Column> get primaryKey => {id};
}
