// lib/features/settings/user_management_screen.dart
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/password_hasher.dart';
import '../../core/widgets/shared_widgets.dart';

class UserManagementScreen extends ConsumerWidget {
  const UserManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(usersStreamProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Gestión de Usuarios')),
      body: usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (users) {
          if (users.isEmpty) {
            return IllustrationEmptyState(
              primaryIcon: Icons.people_rounded,
              secondaryIcon: Icons.add_moderator_rounded,
              title: 'Sin empleados',
              subtitle:
                  'Crea cuentas para tus empleados y asigna roles como Cajero o Administrador.',
              actionLabel: 'Agregar Usuario',
              onAction: () => _showUserDialog(context, ref),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: users.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final user = users[i];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        user.role == 'admin' ? AppColors.primary : AppColors.accent,
                    child: Icon(
                      user.role == 'admin'
                          ? Icons.admin_panel_settings_rounded
                          : Icons.person_rounded,
                      color: Colors.white,
                    ),
                  ),
                  title: Text(user.email,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle:
                      Text(user.role == 'admin' ? 'Administrador' : 'Cajero'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Editar empleado',
                        icon: const Icon(Icons.edit_rounded, size: 20),
                        onPressed: () =>
                            _showUserDialog(context, ref, existingUser: user),
                      ),
                      IconButton(
                        tooltip: 'Eliminar empleado',
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: AppColors.error, size: 20),
                        onPressed: () => _confirmDelete(context, ref, user),
                      ),
                    ],
                  ),
                  onTap: () => _showUserDialog(context, ref, existingUser: user),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showUserDialog(context, ref),
        icon: const Icon(Icons.person_add_rounded),
        label: const Text('Nuevo Usuario'),
      ),
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, AppUser user) async {
    final currentLocal = ref.read(localUserProvider);
    if (currentLocal != null && currentLocal.id == user.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No puedes eliminar el usuario con el que iniciaste sesión'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar empleado?'),
        content: Text('Se eliminará el acceso de ${user.email}.'),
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

    if (confirm == true) {
      await ref.read(databaseProvider).authDao.deleteUser(user.id);
    }
  }

  void _showUserDialog(BuildContext context, WidgetRef ref,
      {AppUser? existingUser}) {
    final isEdit = existingUser != null;
    final userCtrl = TextEditingController(text: existingUser?.email ?? '');
    final passCtrl = TextEditingController();
    String role = existingUser?.role ?? 'cashier';

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Editar Empleado' : 'Agregar Usuario'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: userCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration:
                      const InputDecoration(labelText: 'Correo electrónico / Usuario'),
                  autofocus: true,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passCtrl,
                  decoration: InputDecoration(
                    labelText: isEdit
                        ? 'Nueva contraseña / PIN (opcional)'
                        : 'Contraseña / PIN',
                    hintText: isEdit ? 'Dejar vacío para mantener la actual' : null,
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Rol'),
                  items: const [
                    DropdownMenuItem(value: 'admin', child: Text('Administrador')),
                    DropdownMenuItem(value: 'cashier', child: Text('Cajero')),
                  ],
                  onChanged: (v) => setDialogState(() => role = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                final email = userCtrl.text.trim();
                final password = passCtrl.text;
                if (email.isEmpty) return;
                if (!isEdit && password.isEmpty) return;

                final db = ref.read(databaseProvider);
                final bId = ref.read(currentBusinessIdProvider);

                if (isEdit) {
                  await db.authDao.updateUser(
                    id: existingUser.id,
                    email: email,
                    role: role,
                    businessId: bId,
                    newPassword: password.isEmpty ? null : password,
                  );
                } else {
                  final newId = const Uuid().v4();
                  final hashedPassword = PasswordHasher.hashPassword(password);
                  await db.authDao.register(AppUsersCompanion(
                    id: drift.Value(newId),
                    email: drift.Value(email),
                    passwordHash: drift.Value(hashedPassword),
                    role: drift.Value(role),
                    businessId: drift.Value(bId),
                  ));
                }

                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
              },
              child: Text(isEdit ? 'Guardar' : 'Crear'),
            ),
          ],
        ),
      ),
    );
  }
}
