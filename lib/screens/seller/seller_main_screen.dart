import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:meet_my_app_seller/providers/seller_chat_provider.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';
import 'package:meet_my_app_seller/screens/feed_sceen.dart';
import 'package:meet_my_app_seller/screens/messages_screen.dart';
import 'package:meet_my_app_seller/screens/seller/profile/seller_store_page.dart';
import 'package:meet_my_app_seller/screens/seller/seller_dashboard_tab.dart';
import 'package:meet_my_app_seller/screens/seller/seller_inventory_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_orders_screen.dart';

class SellerMainScreen extends StatefulWidget {
  const SellerMainScreen({super.key});

  @override
  State<SellerMainScreen> createState() => _SellerMainScreenState();
}

class _SellerMainScreenState extends State<SellerMainScreen> {
  int _selectedIndex = 0;
  static const int _ordersIndex = 3;

  /// Orders sub-tab to open next time (set from the Dashboard).
  OrderTab _ordersTab = OrderTab.all;

  void _openOrders(OrderTab tab) => setState(() {
    _ordersTab = tab;
    _selectedIndex = _ordersIndex;
  });

  List<Widget> get _screens => [
    SellerDashboardTab(
      onNavigateTab: (index) => setState(() => _selectedIndex = index),
      onOpenOrders: _openOrders,
    ),
    const SellerInventoryScreen(),
    const FeedScreen(),
    SellerOrdersScreen(key: ValueKey(_ordersTab), initialTab: _ordersTab),
    const MessagesScreen(),
    const SellerProfileTab(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: _screens[_selectedIndex],
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(
          top: BorderSide(color: Color(0xFFE7E5E4), width: 1),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Expanded(
                child: _NavItem(
                  index: 0,
                  selectedIndex: _selectedIndex,
                  icon: Icons.space_dashboard_outlined,
                  activeIcon: Icons.space_dashboard,
                  label: 'Dashboard',
                  onTap: (i) => setState(() => _selectedIndex = i),
                ),
              ),
              Expanded(
                child: _NavItem(
                  index: 1,
                  selectedIndex: _selectedIndex,
                  icon: Icons.inventory_2_outlined,
                  activeIcon: Icons.inventory_2,
                  label: 'Products',
                  onTap: (i) => setState(() => _selectedIndex = i),
                ),
              ),
              Expanded(
                child: _NavItem(
                  index: 2,
                  selectedIndex: _selectedIndex,
                  icon: Icons.explore_outlined,
                  activeIcon: Icons.explore,
                  label: 'Discover',
                  onTap: (i) => setState(() => _selectedIndex = i),
                ),
              ),
              Expanded(
                child: _NavItem(
                  index: _ordersIndex,
                  selectedIndex: _selectedIndex,
                  icon: Icons.shopping_cart_outlined,
                  activeIcon: Icons.shopping_cart,
                  label: 'Orders',
                  onTap: (_) => _openOrders(OrderTab.all),
                ),
              ),
              Expanded(
                child: _NavItem(
                  index: 4,
                  selectedIndex: _selectedIndex,
                  icon: Icons.message_outlined,
                  activeIcon: Icons.message,
                  label: 'Messages',
                  badge: context.select<SellerChatProvider, int>(
                    (c) => c.unreadCount,
                  ),
                  onTap: (i) => setState(() => _selectedIndex = i),
                ),
              ),
              Expanded(
                child: _NavItem(
                  index: 5,
                  selectedIndex: _selectedIndex,
                  icon: Icons.person_outline_rounded,
                  activeIcon: Icons.person_rounded,
                  label: 'Profile',
                  onTap: (i) => setState(() => _selectedIndex = i),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Nav Item widget
// ─────────────────────────────────────────────────────────────────────────────
class _NavItem extends StatelessWidget {
  final int index;
  final int selectedIndex;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final ValueChanged<int> onTap;

  /// Shown as a count on the icon when above 0.
  final int badge;

  const _NavItem({
    required this.index,
    required this.selectedIndex,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final bool isSelected = index == selectedIndex;
    final color = isSelected
        ? const Color(0xFF1C1917)
        : const Color(0xFF78716C);

    return Semantics(
      button: true,
      selected: isSelected,
      label: badge > 0 ? '$label, $badge unread' : label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => onTap(index),
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 52,
                height: 30,
                // Centre the icon so the badge sits on the icon, not the pill's corner.
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFFFADB2A)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Badge(
                  isLabelVisible: badge > 0,
                  backgroundColor: const Color(0xFFC0392B),
                  label: Text(badge > 99 ? '99+' : '$badge'),
                  child: Icon(
                    isSelected ? activeIcon : icon,
                    color: color,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  letterSpacing: -0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
