import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:theuniversedecides/controllers/list_picker_controller.dart';
import 'package:theuniversedecides/l10n/generated/app_localizations.dart';
import 'package:theuniversedecides/services/recent_lists_service.dart';
import 'package:theuniversedecides/services/saved_lists_service.dart';
import 'package:theuniversedecides/theme/app_colors.dart';
import 'package:theuniversedecides/utils/list_text_parser.dart';
import 'package:theuniversedecides/widgets/snack_bar_custom.dart';

const _dangerColor = Color(0xFFFFC9C9);

/// Asks for the name to save a list under. Returns null when cancelled.
Future<String?> showSaveListDialog(
  BuildContext context, {
  required List<SavedList> savedLists,
  String? currentName,
}) => showDialog<String>(
  context: context,
  builder: (_) =>
      _SaveListDialog(savedLists: savedLists, currentName: currentName),
);

/// Lets the user open or delete a saved list. Returns the list to open.
Future<SavedList?> showSavedListsSheet(BuildContext context) =>
    showModalBottomSheet<SavedList>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.panelBackground,
      showDragHandle: true,
      builder: (_) => _SavedListsSheet(screenContext: context),
    );

/// Asks whether to lose the unsaved options on screen.
Future<bool> confirmDiscardOptions(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  return _confirm(
    context,
    title: l10n.listReplaceTitle,
    message: l10n.listReplaceMessage,
    action: l10n.listReplaceConfirm,
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.panelBackground,
      title: Text(title, style: const TextStyle(color: Colors.white)),
      content: Text(message, style: const TextStyle(color: AppColors.textSoft)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(
            AppLocalizations.of(dialogContext)!.historyClearDialogCancel,
          ),
        ),
        TextButton(
          key: const Key('list-confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(action, style: const TextStyle(color: _dangerColor)),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

class _SaveListDialog extends StatefulWidget {
  const _SaveListDialog({required this.savedLists, this.currentName});

  final List<SavedList> savedLists;
  final String? currentName;

  @override
  State<_SaveListDialog> createState() => _SaveListDialogState();
}

class _SaveListDialogState extends State<_SaveListDialog> {
  late final _controller = TextEditingController(text: widget.currentName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = _controller.text.trim();
    final replaces = widget.savedLists.any((list) => list.hasName(name));
    return AlertDialog(
      backgroundColor: AppColors.panelBackground,
      title: Text(
        l10n.listSaveTitle,
        style: const TextStyle(color: Colors.white),
      ),
      content: TextField(
        key: const Key('list-name-field'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: l10n.listNameHint,
          hintStyle: const TextStyle(color: AppColors.textDim),
          helperText: replaces ? l10n.listNameExists : null,
          helperStyle: const TextStyle(color: AppColors.gold1),
          helperMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.historyClearDialogCancel),
        ),
        TextButton(
          key: const Key('list-save-confirm'),
          onPressed: name.isEmpty ? null : _submit,
          child: Text(l10n.listSave),
        ),
      ],
    );
  }
}

class _SavedListsSheet extends ConsumerWidget {
  const _SavedListsSheet({required this.screenContext});

  /// Outlives the sheet, so an undo can still report a failure.
  final BuildContext screenContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final lists = ref.watch(savedListsProvider).value ?? const <SavedList>[];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
              child: Text(
                l10n.listOpenSaved,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            if (lists.any((list) => list.items.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextButton.icon(
                  key: const Key('list-copy-all'),
                  onPressed: () => _copyAll(context, l10n, lists),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.gold1,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: const Icon(Icons.copy, size: 20),
                  label: Text(l10n.listCopyAll),
                ),
              ),
            if (lists.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
                child: Text(
                  l10n.listSavedEmpty,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSoft),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: lists.length,
                  itemBuilder: (context, index) {
                    final list = lists[index];
                    return Material(
                      color: Colors.transparent,
                      child: ListTile(
                        contentPadding: const EdgeInsets.only(
                          left: 22,
                          right: 10,
                        ),
                        title: Text(
                          list.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          '${l10n.listItemCount(list.items.length)} · '
                          '${list.items.join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.textDim),
                        ),
                        onTap: () => Navigator.of(context).pop(list),
                        trailing: IconButton(
                          tooltip: l10n.listDeleteConfirm,
                          icon: const Icon(
                            Icons.delete_outline,
                            color: AppColors.textSoft,
                          ),
                          onPressed: () => _delete(context, ref, l10n, list),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Copies every list with options, ready to be pasted back or shared.
  Future<void> _copyAll(
    BuildContext context,
    AppLocalizations l10n,
    List<SavedList> lists,
  ) async {
    final filled = [...lists.where((list) => list.items.isNotEmpty)];
    final text = formatTitledLists([
      for (final list in filled) (title: list.name, options: list.items),
    ]);
    String message;
    var icon = Icons.check_rounded;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      message = l10n.listAllCopied(filled.length);
    } catch (_) {
      message = l10n.listActionFailed;
      icon = Icons.error_outline_rounded;
    }
    if (!context.mounted) return;
    // A snack bar would be hidden behind the sheet.
    SnackBarCustom.buildErrorMessage(message, context: context, icon: icon);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    SavedList list,
  ) async {
    final notifier = ref.read(savedListsProvider.notifier);
    final recent = ref.read(recentListsProvider.notifier);
    final picker = ref.read(listPickerProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await _confirm(
      context,
      title: l10n.listDeleteTitle,
      message: l10n.listDeleteMessage(list.name),
      action: l10n.listDeleteConfirm,
    );
    if (!confirmed) return;
    try {
      final hadTab =
          container
              .read(recentListsProvider)
              .value
              ?.any((tab) => list.hasName(tab.name)) ??
          false;
      final openName = container.read(listPickerProvider).name;
      final wasOpen = openName != null && list.hasName(openName);
      final deleted = await notifier.delete(list.name);
      // Options still on screen become an unsaved list.
      picker.forgetName(list.name);
      await recent.remove(list.name);
      if (deleted == null || !screenContext.mounted) return;
      SnackBarCustom.buildErrorMessage(
        l10n.listRemoved(list.name),
        context: screenContext,
        icon: Icons.delete_outline,
        actionLabel: l10n.listUndo,
        onAction: () async {
          try {
            if (!await notifier.restore(deleted)) return;
            if (hadTab) await recent.touch(list.name);
            // Link the options on screen to the list again, unless they were
            // changed or replaced meanwhile.
            final current = container.read(listPickerProvider);
            if (wasOpen &&
                current.name == null &&
                deleted.list.hasContent(current.items, current.weights)) {
              picker.setName(deleted.list.name);
            }
          } catch (_) {
            if (!screenContext.mounted) return;
            SnackBarCustom.buildErrorMessage(
              l10n.listActionFailed,
              context: screenContext,
            );
          }
        },
      );
    } catch (_) {
      if (!context.mounted) return;
      // A snack bar would be hidden behind the sheet.
      SnackBarCustom.buildErrorMessage(l10n.listActionFailed, context: context);
    }
  }
}
