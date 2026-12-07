// lib/features/expenses/expenses_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/shared_widgets.dart';

class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  int _itemCount(Expense expense) {
    final raw = expense.itemsJson;
    if (raw == null || raw.isEmpty) return 0;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.length;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, Expense expense) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar gasto?'),
        content: Text(
          'Se eliminará "${expense.description}". Si tenía artículos vinculados al inventario, se revertirá el stock sumado.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar',
                style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final db = ref.read(databaseProvider);
    if (expense.itemsJson != null && expense.itemsJson!.isNotEmpty) {
      try {
        final items = jsonDecode(expense.itemsJson!) as List<dynamic>;
        for (final rawItem in items) {
          final map = rawItem as Map<String, dynamic>;
          final productId = map['productId']?.toString();
          final qty = (map['quantity'] as num?)?.toInt() ?? 0;
          if (productId != null && productId.isNotEmpty && qty > 0) {
            await db.productsDao.adjustStock(productId, -qty);
          }
        }
      } catch (_) {}
    }
    await db.expensesDao.deleteExpense(expense.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expensesAsync = ref.watch(expensesStreamProvider);
    final currencyFmt = ref.watch(currencyFormatterProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gastos y Compras'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            onPressed: () => context.push('/expenses/new'),
            tooltip: 'Nuevo Gasto',
          ),
        ],
      ),
      body: expensesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Text('Error: $err',
              style: const TextStyle(color: AppColors.error)),
        ),
        data: (expenses) {
          if (expenses.isEmpty) {
            return Center(
              child: IllustrationEmptyState(
                primaryIcon: Icons.account_balance_wallet_outlined,
                secondaryIcon: Icons.money_off_rounded,
                title: 'No hay gastos registrados',
                subtitle:
                    'Registra tus compras de suministros y egresos para mantener un control financiero.',
                actionLabel: 'Crear Gasto',
                onAction: () => context.push('/expenses/new'),
              ),
            );
          }

          final total = expenses.fold(0.0, (s, e) => s + e.amount);

          return Column(
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardTheme.color,
                  border: Border(
                      bottom: BorderSide(color: Theme.of(context).dividerColor)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Total Gastos:',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(
                      '-${currencyFmt.format(total)}',
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.error),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: expenses.length,
                  itemBuilder: (context, index) {
                    final expense = expenses[index];
                    final itemCount = _itemCount(expense);
                    final isPending = expense.status == 'pending';

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.money_off_rounded,
                              color: AppColors.error, size: 20),
                        ),
                        title: Text(expense.description,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${expense.category} • ${DateFormat('dd MMM yyyy, HH:mm').format(expense.date)}'
                          '${itemCount > 0 ? ' • $itemCount artículo(s)' : ''}'
                          '${isPending ? ' • Pendiente' : ''}',
                          style:
                              TextStyle(color: Colors.grey[600], fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '-${currencyFmt.format(expense.amount)}',
                              style: const TextStyle(
                                  color: AppColors.error,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15),
                            ),
                            IconButton(
                              tooltip: 'Editar gasto',
                              icon: const Icon(Icons.edit_rounded, size: 18),
                              onPressed: () =>
                                  context.push('/expenses/edit/${expense.id}'),
                            ),
                            IconButton(
                              tooltip: 'Eliminar gasto',
                              icon: const Icon(Icons.delete_outline_rounded,
                                  color: AppColors.error, size: 18),
                              onPressed: () =>
                                  _confirmDelete(context, ref, expense),
                            ),
                          ],
                        ),
                        onTap: () =>
                            context.push('/expenses/edit/${expense.id}'),
                      ),
                    )
                        .animate(delay: (index * 40).ms)
                        .fadeIn()
                        .slideX(begin: 0.05);
                  },
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/expenses/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nuevo Gasto'),
      ),
    );
  }
}
