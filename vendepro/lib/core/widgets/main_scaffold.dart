// lib/core/widgets/main_scaffold.dart
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../core/database/app_database.dart';
import '../theme/app_theme.dart';
import '../providers/providers.dart';

ImageProvider? _resolveLogoImage(String? logoPath) {
  if (logoPath == null || logoPath.trim().isEmpty) return null;
  final trimmed = logoPath.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return NetworkImage(trimmed);
  }
  try {
    final cleaned = trimmed.contains('base64,') ? trimmed.split('base64,').last : trimmed;
    return MemoryImage(base64Decode(cleaned));
  } catch (_) {
    return null;
  }
}

class MainScaffold extends ConsumerWidget {
  final Widget child;
  const MainScaffold({super.key, required this.child});

  static const _primaryItems = [
    _NavItem(icon: Icons.dashboard_rounded, label: 'Inicio', path: '/dashboard'),
    _NavItem(icon: Icons.receipt_long_rounded, label: 'Ventas', path: '/invoices'),
    _NavItem(icon: Icons.inventory_2_rounded, label: 'Productos', path: '/inventory'),
    _NavItem(icon: Icons.people_rounded, label: 'Clientes', path: '/customers'),
  ];

  static const _secondaryItems = [
    _NavItem(icon: Icons.description_outlined, label: 'Cotizaciones', path: '/quotes'),
    _NavItem(icon: Icons.local_shipping_outlined, label: 'Proveedores', path: '/suppliers'),
    _NavItem(icon: Icons.account_balance_wallet_rounded, label: 'Gastos', path: '/expenses'),
    _NavItem(icon: Icons.analytics_rounded, label: 'Reportes', path: '/reports'),
    _NavItem(icon: Icons.settings_rounded, label: 'Ajustes', path: '/settings'),
  ];

  static List<_NavItem> _allNavItems(String role) {
    final all = [..._primaryItems, ..._secondaryItems];
    if (role == 'admin') return all;
    return all.where((item) => 
      item.path == '/dashboard' || 
      item.path == '/invoices' || 
      item.path == '/quotes' || 
      item.path == '/customers'
    ).toList();
  }

  int _selectedIndex(BuildContext context, List<_NavItem> items) {
    final location = GoRouterState.of(context).uri.path;
    for (var i = 0; i < items.length; i++) {
      if (location.startsWith(items[i].path)) return i;
    }
    return -1;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Start/Watch the sync service
    ref.watch(syncServiceProvider);
    
    final role = ref.watch(userRoleProvider);
    final businessInfo = ref.watch(businessProvider).valueOrNull;
    final businessLogo = _resolveLogoImage(businessInfo?.logoPath);
    final fbUser = ref.watch(authStateProvider).valueOrNull ??
        (Firebase.apps.isNotEmpty ? FirebaseAuth.instance.currentUser : null);
    final localUser = ref.watch(localUserProvider);
    final lowStock = ref.watch(lowStockProvider);
    final lowStockCount = lowStock.valueOrNull?.length ?? 0;
    final activeSession = ref.watch(activeSessionProvider).valueOrNull;
    final allItems = _allNavItems(role);
    
    // For mobile bottom bar, we only show primary items that are allowed for the role
    final bottomItems = _primaryItems.where((item) => allItems.contains(item)).toList();
    // For the drawer, we show secondary items allowed for the role
    final drawerItems = _secondaryItems.where((item) => allItems.contains(item)).toList();

    final isWide = MediaQuery.of(context).size.width >= 768;
    final selectedIdxBottom = _selectedIndex(context, bottomItems);

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            _WideSidebar(
              businessInfo: businessInfo,
              businessLogo: businessLogo,
              localUser: localUser,
              selectedIndex: _selectedIndex(context, allItems),
              items: allItems,
              onTap: (i) => context.go(allItems[i].path),
              onLogout: () => ref.read(authControllerProvider.notifier).signOut(ref),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: KeyedSubtree(
                  key: ValueKey(GoRouterState.of(context).uri.path.split('/')[1]),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(businessInfo?.name ?? 'VendePro'),
        centerTitle: true,
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu_rounded),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        actions: [
          if (lowStockCount > 0)
            Stack(
              children: [
                IconButton(
                  icon: const Icon(Icons.inventory_2_outlined),
                  onPressed: () => context.go('/inventory'),
                  tooltip: '$lowStockCount producto(s) con stock bajo',
                ),
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                        color: AppColors.error, shape: BoxShape.circle),
                    child: Text('$lowStockCount',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          _CashStatusBadge(isOpen: activeSession != null),
          _UserAvatar(user: localUser, small: true),
        ],
      ),
      drawer: NavigationDrawer(
        backgroundColor: Theme.of(context).colorScheme.surface,
        onDestinationSelected: (idx) {
          if (idx == drawerItems.length) {
            // Logout selected (last item)
            ref.read(authControllerProvider.notifier).signOut(ref);
            return;
          }
          context.go(drawerItems[idx].path);
          Navigator.pop(context);
        },
        selectedIndex: _selectedIndex(context, drawerItems) == -1 ? null : _selectedIndex(context, drawerItems),
        children: [
          DrawerHeader(
            decoration: const BoxDecoration(
              gradient: AppColors.gradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (businessLogo != null)
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: Colors.white24,
                    backgroundImage: businessLogo,
                  )
                else
                  const Icon(Icons.store_rounded, color: Colors.white, size: 40),
                const SizedBox(height: 12),
                Text(
                  businessInfo?.name ?? 'Mi Negocio',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  localUser?.email ??
                      (fbUser?.displayName?.trim().isNotEmpty == true ? fbUser!.displayName! : null) ??
                      fbUser?.email ??
                      'Administrador',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(28, 16, 16, 10),
            child: Text('Módulos', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
          ),
          ...drawerItems.map((item) => NavigationDrawerDestination(
            icon: Icon(item.icon),
            label: Text(item.label),
          )),
          const Divider(indent: 16, endIndent: 16),
          const NavigationDrawerDestination(
            icon: Icon(Icons.logout_rounded, color: AppColors.error),
            label: Text('Cerrar Sesión', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: KeyedSubtree(
          key: ValueKey(GoRouterState.of(context).uri.path.split('/')[1]),
          child: child,
        ),
      ),
      bottomNavigationBar: _BottomNav(
        selectedIndex: selectedIdxBottom,
        onTap: (i) => context.go(bottomItems[i].path),
        items: bottomItems,
      ),
    );
  }
}

class _CashStatusBadge extends StatelessWidget {
  final bool isOpen;
  const _CashStatusBadge({required this.isOpen});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: (isOpen ? AppColors.success : Colors.grey).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (isOpen ? AppColors.success : Colors.grey).withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: isOpen ? AppColors.success : Colors.grey,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            isOpen ? 'Caja Abierta' : 'Caja Cerrada',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isOpen ? AppColors.success : Colors.grey,
            ),
          ),
        ],
      ),
    );
  }
}

class _UserAvatar extends ConsumerWidget {
  final AppUser? user;
  final bool small;
  const _UserAvatar({this.user, this.small = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fbUser = ref.watch(authStateProvider).valueOrNull ??
        (Firebase.apps.isNotEmpty ? FirebaseAuth.instance.currentUser : null);
    final fbName = fbUser?.displayName?.trim();
    final fbEmailPrefix = fbUser?.email?.split('@').first.trim();
    final displayName = (user?.email.trim().isNotEmpty == true ? user!.email : null) ??
        (fbName != null && fbName.isNotEmpty ? fbName : null) ??
        (fbEmailPrefix != null && fbEmailPrefix.isNotEmpty ? fbEmailPrefix : null) ??
        'Admin';
    final photoUrl = fbUser?.photoURL;
    final isAdmin = (user?.role == 'admin') || (user == null);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: small ? 16 : 22,
            backgroundColor: isAdmin ? AppColors.primary : AppColors.accent.withValues(alpha: 0.2),
            backgroundImage: (photoUrl != null && photoUrl.isNotEmpty)
                ? NetworkImage(photoUrl)
                : null,
            child: (photoUrl == null || photoUrl.isEmpty)
                ? Icon(
                    isAdmin ? Icons.shield_rounded : Icons.person_rounded,
                    size: small ? 18 : 24,
                    color: isAdmin ? Colors.white : AppColors.accent,
                  )
                : null,
          ),
          if (!small) ...[
            const SizedBox(height: 4),
            Text(
              displayName, 
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }
}


class _WideSidebar extends StatefulWidget {
  final BusinessesData? businessInfo;
  final ImageProvider? businessLogo;
  final AppUser? localUser;
  final int selectedIndex;
  final ValueChanged<int> onTap;
  final List<_NavItem> items;
  final VoidCallback onLogout;

  const _WideSidebar({
    required this.businessInfo,
    required this.businessLogo,
    required this.localUser,
    required this.selectedIndex,
    required this.onTap,
    required this.items,
    required this.onLogout,
  });

  @override
  State<_WideSidebar> createState() => _WideSidebarState();
}

class _WideSidebarState extends State<_WideSidebar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  gradient: AppColors.gradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.storefront_rounded,
                    color: Colors.white, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'VendePro',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ],
          ),
          if (widget.businessInfo != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.18),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.primary,
                    backgroundImage: widget.businessLogo,
                    child: widget.businessLogo == null
                        ? const Icon(Icons.store_rounded,
                            color: Colors.white, size: 16)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.businessInfo!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          _UserAvatar(user: widget.localUser),
        ],
      ),
    );
  }

  Widget _buildLogout(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: _HoverMenuTile(
        selected: false,
        icon: Icons.logout_rounded,
        label: 'Cerrar Sesión',
        isError: true,
        onTap: widget.onLogout,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        width: 224,
        child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Ultra-short viewport fallback: make entire sidebar scrollable
            if (constraints.maxHeight < 320) {
              return Scrollbar(
                controller: _scrollController,
                thumbVisibility: true,
                child: ListView(
                  controller: _scrollController,
                  children: [
                    _buildHeader(context),
                    const Divider(height: 1, indent: 12, endIndent: 12),
                    const SizedBox(height: 6),
                    ...widget.items.asMap().entries.map((e) => Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 2),
                          child: _HoverMenuTile(
                            selected: e.key == widget.selectedIndex,
                            icon: e.value.icon,
                            label: e.value.label,
                            onTap: () => widget.onTap(e.key),
                          ),
                        )),
                    const Divider(height: 1, indent: 12, endIndent: 12),
                    _buildLogout(context),
                  ],
                ),
              );
            }

            return Column(
              children: [
                _buildHeader(context),
                const Divider(height: 1, indent: 12, endIndent: 12),
                Expanded(
                  child: Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: true,
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: widget.items.length,
                      itemBuilder: (context, i) {
                        final item = widget.items[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 2),
                          child: _HoverMenuTile(
                            selected: i == widget.selectedIndex,
                            icon: item.icon,
                            label: item.label,
                            onTap: () => widget.onTap(i),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const Divider(height: 1, indent: 12, endIndent: 12),
                _buildLogout(context),
              ],
            );
          },
        ),
      ),
    ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTap;
  final List<_NavItem> items;

  const _BottomNav({
    required this.selectedIndex,
    required this.onTap,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).dividerColor,
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 20,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        child: SizedBox(
          height: 64,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: items.asMap().entries.map((e) {
              final selected = e.key == selectedIndex;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onTap(e.key),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          gradient: selected ? AppColors.gradient : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          e.value.icon,
                          color: selected ? Colors.white : Colors.grey,
                          size: 22,
                        ),
                      ).animate(target: selected ? 1 : 0).scaleXY(
                            begin: 0.9,
                            end: 1.0,
                            duration: 200.ms,
                          ),
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Text(
                          e.value.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selected ? AppColors.primary : Colors.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _HoverMenuTile extends StatefulWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isError;

  const _HoverMenuTile({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isError = false,
  });

  @override
  State<_HoverMenuTile> createState() => _HoverMenuTileState();
}

class _HoverMenuTileState extends State<_HoverMenuTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.isError 
      ? AppColors.error 
      : (widget.selected ? Colors.white : Colors.grey);
      
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          gradient: widget.selected ? AppColors.gradient : null,
          color: !widget.selected && _isHovered 
            ? (widget.isError ? AppColors.error.withValues(alpha: 0.1) : Colors.grey.withValues(alpha: 0.1)) 
            : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            dense: true,
            visualDensity: const VisualDensity(vertical: -1),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            leading: Icon(widget.icon, color: color, size: 20),
            title: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                fontSize: 13.5,
              ),
            ),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            onTap: widget.onTap,
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final IconData icon;
  final String label;
  final String path;
  const _NavItem(
      {required this.icon, required this.label, required this.path});
}
