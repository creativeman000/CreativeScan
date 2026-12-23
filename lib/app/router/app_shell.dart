import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';

/// Responsive application shell supporting phone (bottom navigation bar with
/// prominent primary Scan action) and tablet (adaptive navigation rail).
class AppShell extends StatelessWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static const int _scanBranchIndex = 2;

  void _onDestinationSelected(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isTablet = width >= AppSpacing.tabletBreakpoint;
    final isExtended = width >= AppSpacing.extendedRailBreakpoint;
    final isIos = Theme.of(context).platform == TargetPlatform.iOS;

    if (isTablet) {
      return Scaffold(
        body: Row(
          children: [
            _TabletNavigationRail(
              selectedIndex: navigationShell.currentIndex,
              extended: isExtended,
              isIos: isIos,
              onDestinationSelected: _onDestinationSelected,
            ),
            const VerticalDivider(width: 1),
            Expanded(child: navigationShell),
          ],
        ),
      );
    }

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: _PhoneBottomNavigationBar(
        selectedIndex: navigationShell.currentIndex,
        isIos: isIos,
        onDestinationSelected: _onDestinationSelected,
      ),
    );
  }
}

class _PhoneBottomNavigationBar extends StatelessWidget {
  const _PhoneBottomNavigationBar({
    required this.selectedIndex,
    required this.isIos,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final bool isIos;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        backgroundColor: Colors.transparent,
        destinations: [
          NavigationDestination(
            icon: Icon(isIos ? CupertinoIcons.house : Icons.home_outlined),
            selectedIcon: Icon(
              isIos ? CupertinoIcons.house_fill : Icons.home_rounded,
            ),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(isIos ? CupertinoIcons.folder : Icons.folder_outlined),
            selectedIcon: Icon(
              isIos ? CupertinoIcons.folder_fill : Icons.folder_rounded,
            ),
            label: 'Documents',
          ),
          NavigationDestination(
            icon: _PrimaryScanNavIcon(
              isSelected: selectedIndex == AppShell._scanBranchIndex,
              isIos: isIos,
            ),
            selectedIcon: _PrimaryScanNavIcon(isSelected: true, isIos: isIos),
            label: 'Scan',
          ),
          NavigationDestination(
            icon: Icon(
              isIos ? CupertinoIcons.square_grid_2x2 : Icons.grid_view_outlined,
            ),
            selectedIcon: Icon(
              isIos
                  ? CupertinoIcons.square_grid_2x2_fill
                  : Icons.grid_view_rounded,
            ),
            label: 'Tools',
          ),
          NavigationDestination(
            icon: Icon(
              isIos ? CupertinoIcons.settings : Icons.settings_outlined,
            ),
            selectedIcon: Icon(
              isIos ? CupertinoIcons.settings_solid : Icons.settings_rounded,
            ),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

class _PrimaryScanNavIcon extends StatelessWidget {
  const _PrimaryScanNavIcon({required this.isSelected, required this.isIos});

  final bool isSelected;
  final bool isIos;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 44,
      height: 36,
      decoration: BoxDecoration(
        color: isSelected
            ? colorScheme.primary
            : colorScheme.primary.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(12),
        boxShadow: isSelected
            ? [
                BoxShadow(
                  color: colorScheme.primary.withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Icon(
        isIos
            ? CupertinoIcons.doc_text_viewfinder
            : Icons.document_scanner_rounded,
        color: colorScheme.onPrimary,
        size: 20,
      ),
    );
  }
}

class _TabletNavigationRail extends StatelessWidget {
  const _TabletNavigationRail({
    required this.selectedIndex,
    required this.extended,
    required this.isIos,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final bool extended;
  final bool isIos;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return NavigationRail(
      selectedIndex: selectedIndex,
      onDestinationSelected: onDestinationSelected,
      extended: extended,
      labelType: extended
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      leading: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: extended
            ? FilledButton.icon(
                onPressed: () =>
                    onDestinationSelected(AppShell._scanBranchIndex),
                icon: Icon(
                  isIos
                      ? CupertinoIcons.doc_text_viewfinder
                      : Icons.document_scanner_rounded,
                ),
                label: const Text('New Scan'),
              )
            : FloatingActionButton(
                elevation: 0,
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                tooltip: 'Scan Document',
                onPressed: () =>
                    onDestinationSelected(AppShell._scanBranchIndex),
                child: Icon(
                  isIos
                      ? CupertinoIcons.doc_text_viewfinder
                      : Icons.document_scanner_rounded,
                ),
              ),
      ),
      destinations: [
        NavigationRailDestination(
          icon: Icon(isIos ? CupertinoIcons.house : Icons.home_outlined),
          selectedIcon: Icon(
            isIos ? CupertinoIcons.house_fill : Icons.home_rounded,
          ),
          label: const Text('Home'),
        ),
        NavigationRailDestination(
          icon: Icon(isIos ? CupertinoIcons.folder : Icons.folder_outlined),
          selectedIcon: Icon(
            isIos ? CupertinoIcons.folder_fill : Icons.folder_rounded,
          ),
          label: const Text('Documents'),
        ),
        NavigationRailDestination(
          icon: Icon(
            isIos
                ? CupertinoIcons.doc_text_viewfinder
                : Icons.document_scanner_outlined,
          ),
          selectedIcon: Icon(
            isIos
                ? CupertinoIcons.doc_text_viewfinder
                : Icons.document_scanner_rounded,
          ),
          label: const Text('Scan'),
        ),
        NavigationRailDestination(
          icon: Icon(
            isIos ? CupertinoIcons.square_grid_2x2 : Icons.grid_view_outlined,
          ),
          selectedIcon: Icon(
            isIos
                ? CupertinoIcons.square_grid_2x2_fill
                : Icons.grid_view_rounded,
          ),
          label: const Text('Tools'),
        ),
        NavigationRailDestination(
          icon: Icon(isIos ? CupertinoIcons.settings : Icons.settings_outlined),
          selectedIcon: Icon(
            isIos ? CupertinoIcons.settings_solid : Icons.settings_rounded,
          ),
          label: const Text('Settings'),
        ),
      ],
    );
  }
}
