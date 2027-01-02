import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:theuniversedecides/services/recent_lists_service.dart';
import 'package:theuniversedecides/services/saved_lists_service.dart';
import 'package:theuniversedecides/theme/app_colors.dart';

/// One tab per recently used saved list, for switching with a single tap.
/// Takes no space until a list has been saved.
class RecentListTabs extends ConsumerStatefulWidget {
  const RecentListTabs({
    required this.currentName,
    required this.onSelected,
    super.key,
  });

  final String? currentName;

  /// Null while a draw is running.
  final ValueChanged<String>? onSelected;

  @override
  ConsumerState<RecentListTabs> createState() => _RecentListTabsState();
}

class _RecentListTabsState extends ConsumerState<RecentListTabs> {
  final _currentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _showCurrent();
  }

  @override
  void didUpdateWidget(RecentListTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentName != oldWidget.currentName) _showCurrent();
  }

  /// Scrolls the current tab into view, sideways only.
  void _showCurrent() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final tab = _currentKey.currentContext;
    if (!mounted || tab == null) return;
    Scrollable.of(tab).position.ensureVisible(
      tab.findRenderObject()!,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
    );
  });

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedListsProvider).value ?? const <SavedList>[];
    final recent = ref.watch(recentListsProvider).value ?? const <RecentList>[];
    final current = widget.currentName;
    bool isCurrent(SavedList list) => current != null && list.hasName(current);

    final lists = [
      for (final tab in recent)
        ...saved.where((list) => list.hasName(tab.name)),
    ];
    // The current list is always named here, even if its tab was not kept.
    if (!lists.any(isCurrent)) lists.insertAll(0, saved.where(isCurrent));
    if (lists.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (index, list) in lists.indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              _ListTab(
                key: isCurrent(list) ? _currentKey : ValueKey(list.name),
                name: list.name,
                selected: isCurrent(list),
                onTap: widget.onSelected == null
                    ? null
                    : () => widget.onSelected!(list.name),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ListTab extends StatelessWidget {
  const _ListTab({
    required this.name,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String name;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      child: Opacity(
        opacity: onTap == null ? 0.55 : 1,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('list-tab-$name'),
            borderRadius: radius,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48, maxWidth: 200),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: radius,
                color: selected ? null : const Color(0x0AFFFFFF),
                gradient: selected
                    ? const LinearGradient(
                        colors: [AppColors.gold1, AppColors.gold2],
                      )
                    : null,
                border: Border.all(
                  color: selected
                      ? Colors.transparent
                      : const Color(0x24FFFFFF),
                ),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.goldText : AppColors.textSoft,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
