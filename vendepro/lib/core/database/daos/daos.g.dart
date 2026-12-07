// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'daos.dart';

// ignore_for_file: type=lint
mixin _$ProductsDaoMixin on DatabaseAccessor<AppDatabase> {
  $ProductsTable get products => attachedDatabase.products;
  $CategoriesTable get categories => attachedDatabase.categories;
}
mixin _$InvoicesDaoMixin on DatabaseAccessor<AppDatabase> {
  $InvoicesTable get invoices => attachedDatabase.invoices;
  $InvoiceItemsTable get invoiceItems => attachedDatabase.invoiceItems;
  $ProductsTable get products => attachedDatabase.products;
  $InvoicePaymentsTable get invoicePayments => attachedDatabase.invoicePayments;
}
mixin _$CustomersDaoMixin on DatabaseAccessor<AppDatabase> {
  $CustomersTable get customers => attachedDatabase.customers;
}
mixin _$SyncDaoMixin on DatabaseAccessor<AppDatabase> {
  $SyncQueueTable get syncQueue => attachedDatabase.syncQueue;
}
mixin _$BusinessDaoMixin on DatabaseAccessor<AppDatabase> {
  $BusinessesTable get businesses => attachedDatabase.businesses;
  $AppSettingsTable get appSettings => attachedDatabase.appSettings;
}
mixin _$ExpensesDaoMixin on DatabaseAccessor<AppDatabase> {
  $ExpensesTable get expenses => attachedDatabase.expenses;
}
mixin _$NcfDaoMixin on DatabaseAccessor<AppDatabase> {
  $NcfSequencesTable get ncfSequences => attachedDatabase.ncfSequences;
}
mixin _$QuotesDaoMixin on DatabaseAccessor<AppDatabase> {
  $QuotesTable get quotes => attachedDatabase.quotes;
  $QuoteItemsTable get quoteItems => attachedDatabase.quoteItems;
}
mixin _$SuppliersDaoMixin on DatabaseAccessor<AppDatabase> {
  $SuppliersTable get suppliers => attachedDatabase.suppliers;
}
mixin _$AuthDaoMixin on DatabaseAccessor<AppDatabase> {
  $AppUsersTable get appUsers => attachedDatabase.appUsers;
}
mixin _$CashSessionsDaoMixin on DatabaseAccessor<AppDatabase> {
  $CashSessionsTable get cashSessions => attachedDatabase.cashSessions;
}
mixin _$PurchaseOrdersDaoMixin on DatabaseAccessor<AppDatabase> {
  $PurchaseOrdersTable get purchaseOrders => attachedDatabase.purchaseOrders;
  $PurchaseOrderItemsTable get purchaseOrderItems =>
      attachedDatabase.purchaseOrderItems;
  $ProductsTable get products => attachedDatabase.products;
}
