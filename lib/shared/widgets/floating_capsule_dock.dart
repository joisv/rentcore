import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

class FloatingCapsuleDock extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback? onAddTap;
  final GlobalKey? centerAddButtonKey;
  final GlobalKey? inventoryTabKey;

  const FloatingCapsuleDock({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    this.onAddTap,
    this.centerAddButtonKey,
    this.inventoryTabKey,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        border: Border(
          top: BorderSide(color: AppColors.hairlineBorder, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildDockItem(
                index: 0,
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
              ),
              _buildDockItem(
                index: 2,
                icon: Icons.inventory_2_outlined,
                activeIcon: Icons.inventory_2_rounded,
              ),
              _buildCenterActionButton(),
              _buildDockItem(
                index: 1,
                icon: Icons.receipt_long_outlined,
                activeIcon: Icons.receipt_long_rounded,
              ),
              _buildDockItem(
                index: 3,
                icon: Icons.settings_outlined,
                activeIcon: Icons.settings_rounded,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCenterActionButton() {
    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('nav_center_add_button'),
        borderRadius: BorderRadius.circular(12),
        onTap: onAddTap,
        child: Container(
          key: const Key('nav_center_add_button_surface'),
          width: 48,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.add_rounded,
            size: 24,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );

    if (centerAddButtonKey != null) {
      return KeyedSubtree(
        key: centerAddButtonKey,
        child: button,
      );
    }
    return button;
  }

  Widget _buildDockItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
  }) {
    final isSelected = currentIndex == index;

    final item = GestureDetector(
      key: index == 2 ? const Key('nav_inventory_tab') : null,
      onTap: () => onTabSelected(index),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: AnimatedScale(
          scale: isSelected ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: Icon(
            isSelected ? activeIcon : icon,
            size: 24,
            color: isSelected ? AppColors.inkPrimary : AppColors.inkMuted,
          ),
        ),
      ),
    );

    if (index == 2 && inventoryTabKey != null) {
      return KeyedSubtree(
        key: inventoryTabKey,
        child: item,
      );
    }
    return item;
  }
}

/// Tablet left-side navigation rail (84px) mirroring [FloatingCapsuleDock] slots
/// and keys for seamless responsiveness at >= 640px.
class TabletNavigationRail extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback? onAddTap;
  final GlobalKey? centerAddButtonKey;
  final GlobalKey? inventoryTabKey;

  const TabletNavigationRail({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    this.onAddTap,
    this.centerAddButtonKey,
    this.inventoryTabKey,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('tablet_navigation_rail'),
      width: 84,
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        border: Border(
          right: BorderSide(color: AppColors.hairlineBorder, width: 1),
        ),
      ),
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
          child: Column(
            children: [
              _buildAddActionButton(),
              const SizedBox(height: 16),
              _buildRailItem(
                index: 0,
                label: 'Beranda',
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
              ),
              const SizedBox(height: 10),
              _buildRailItem(
                index: 2,
                label: 'Inventaris',
                icon: Icons.inventory_2_outlined,
                activeIcon: Icons.inventory_2_rounded,
              ),
              const SizedBox(height: 10),
              _buildRailItem(
                index: 1,
                label: 'Kasir',
                icon: Icons.receipt_long_outlined,
                activeIcon: Icons.receipt_long_rounded,
              ),
              const SizedBox(height: 10),
              _buildRailItem(
                index: 3,
                label: 'Pengaturan',
                icon: Icons.settings_outlined,
                activeIcon: Icons.settings_rounded,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddActionButton() {
    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('nav_center_add_button'),
        borderRadius: BorderRadius.circular(12),
        onTap: onAddTap,
        child: Container(
          key: const Key('nav_center_add_button_surface'),
          width: 48,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.accentBorder, width: 2),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.add_rounded,
            size: 24,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
    if (centerAddButtonKey != null) {
      return KeyedSubtree(key: centerAddButtonKey, child: button);
    }
    return button;
  }

  Widget _buildRailItem({
    required int index,
    required String label,
    required IconData icon,
    required IconData activeIcon,
  }) {
    final isSelected = currentIndex == index;
    final item = Material(
      color: Colors.transparent,
      child: InkWell(
        key: index == 2 ? const Key('nav_inventory_tab') : null,
        borderRadius: BorderRadius.circular(12),
        onTap: () => onTabSelected(index),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 22,
                color: isSelected ? AppColors.inkPrimary : AppColors.inkMuted,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? AppColors.inkPrimary : AppColors.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (index == 2 && inventoryTabKey != null) {
      return KeyedSubtree(key: inventoryTabKey, child: item);
    }
    return item;
  }
}
