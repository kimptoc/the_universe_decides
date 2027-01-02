import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:theuniversedecides/controllers/list_picker_controller.dart';
import 'package:theuniversedecides/layout/ritual_breakpoint.dart';
import 'package:theuniversedecides/layout/ritual_screen_frame.dart';
import 'package:theuniversedecides/screens/list_picker_wheel_view.dart';
import 'package:theuniversedecides/services/recent_lists_service.dart';
import 'package:theuniversedecides/services/results_history_service.dart';
import 'package:theuniversedecides/services/saved_lists_service.dart';
import 'package:theuniversedecides/services/sound_effects_service.dart';
import 'package:theuniversedecides/l10n/generated/app_localizations.dart';
import 'package:theuniversedecides/theme/app_colors.dart';
import 'package:theuniversedecides/widgets/recent_list_tabs.dart';
import 'package:theuniversedecides/widgets/ritual_button.dart';
import 'package:theuniversedecides/widgets/ritual_header.dart';
import 'package:theuniversedecides/utils/list_ai_prompt.dart';
import 'package:theuniversedecides/utils/list_item_dedup.dart';
import 'package:theuniversedecides/utils/list_text_parser.dart';
import 'package:theuniversedecides/widgets/saved_lists_dialogs.dart';
import 'package:theuniversedecides/widgets/snack_bar_custom.dart';

/// Which reveal mode List Draw is currently showing. Both modes share the
/// same item list and state ([listPickerProvider]) — this only toggles the
/// widget used to draw and reveal the winner.
enum _ListPickerMode { classic, wheel }

class ListPickerScreen extends ConsumerStatefulWidget {
  const ListPickerScreen({super.key});

  @override
  ConsumerState<ListPickerScreen> createState() => _ListPickerScreenState();
}

class _ListPickerScreenState extends ConsumerState<ListPickerScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  _ListPickerMode _mode = _ListPickerMode.classic;
  bool _creatingLists = false;

  /// Undoes the last edit of the options, while that is on offer.
  VoidCallback? _undoEdit;

  @override
  void dispose() {
    _withdrawUndo();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _addItem() {
    if (ref.read(listPickerProvider).isLoading) {
      return;
    }
    final text = _controller.text;
    final titled = splitTitledLists(text);
    _focusNode.requestFocus();

    if (titled.isNotEmpty) {
      unawaited(_addTitledLists(text, titled));
      return;
    }
    _controller.clear();
    if (text.trim().isNotEmpty) _addOptions(text);
  }

  /// Empties the field only once its lists are saved, so cancelling or a
  /// failure does not lose the text.
  Future<void> _addTitledLists(String text, List<TitledList> titled) async {
    final created = await _createLists(titled);
    if (created && mounted && _controller.text == text) _controller.clear();
  }

  void _showMessage(String message) =>
      SnackBarCustom.buildErrorMessage(message, context: context);

  void _showConfirmation(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  /// Adds the options in [text], says what happened and offers to undo it.
  void _addOptions(String text) {
    final before = ref.read(listPickerProvider);
    final outcome = ref.read(listPickerProvider.notifier).addItem(text);
    final l10n = AppLocalizations.of(context)!;
    if (outcome.candidateCount == 0) {
      _showMessage(l10n.listPasteEmpty);
      return;
    }
    final message = !outcome.hasDuplicates
        ? l10n.listItemsAdded(outcome.addedCount)
        : outcome.isSingleCandidate
        ? l10n.listDuplicateItem
        : l10n.listDuplicateItemsDiscarded(outcome.duplicateCount);
    if (outcome.addedCount == 0) {
      _showMessage(message);
    } else {
      _offerUndo(before, message, Icons.check_rounded);
    }
  }

  void _removeItem(int index) {
    final before = ref.read(listPickerProvider);
    ref.read(listPickerProvider.notifier).removeItem(index);
    _offerUndo(
      before,
      AppLocalizations.of(context)!.listRemoved(before.items[index]),
      Icons.delete_outline,
    );
  }

  /// Shows [message] with a button that puts back the options of [before].
  void _offerUndo(ListPickerState before, String message, IconData icon) {
    void undo() {
      _undoEdit = null;
      ref.read(listPickerProvider.notifier).restoreOptions(before);
    }

    _undoEdit = undo;
    SnackBarCustom.buildErrorMessage(
      message,
      context: context,
      icon: icon,
      actionLabel: AppLocalizations.of(context)!.listUndo,
      onAction: undo,
    );
  }

  /// Withdraws an undo that would also drop what was changed after the edit.
  void _withdrawUndo() {
    final undo = _undoEdit;
    if (undo == null) return;
    _undoEdit = null;
    SnackBarCustom.hideAction(undo);
  }

  Future<void> _pasteItems() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // A browser may refuse clipboard access; treat it as nothing to paste.
    }
    if (!mounted || ref.read(listPickerProvider).isLoading) return;
    final titled = splitTitledLists(text ?? '');
    if (titled.isNotEmpty) {
      await _createLists(titled);
      return;
    }
    _addOptions(text ?? '');
  }

  /// Saves pasted lists as new ones and opens the first. Lists saved earlier
  /// are left alone, even those with the same name. Returns whether the lists
  /// were saved.
  Future<bool> _createLists(List<TitledList> titled) async {
    // A second tap while the first is being saved would save them twice.
    if (_creatingLists) return false;
    _creatingLists = true;
    try {
      return await _saveNewLists(titled);
    } finally {
      _creatingLists = false;
    }
  }

  Future<bool> _saveNewLists(List<TitledList> titled) async {
    final savedLists = await _savedLists();
    if (!mounted) return false;
    final l10n = AppLocalizations.of(context)!;
    if (savedLists == null) {
      _showMessage(l10n.listSaveFailed);
      return false;
    }
    if (!await _mayDiscardOptions() || !mounted) return false;

    final created = <SavedList>[];
    var duplicates = 0;
    for (final (:title, :options) in titled) {
      final deduped = dedupeListItems(
        candidates: parseListText(options),
        existingItems: const [],
      );
      duplicates += deduped.duplicateCount;
      var name = title;
      for (
        var i = 2;
        [...savedLists, ...created].any((list) => list.hasName(name));
        i++
      ) {
        name = '$title ($i)';
      }
      created.add(
        SavedList(
          name: name,
          items: deduped.items,
          weights: [for (final _ in deduped.items) listMinItemWeight],
        ),
      );
    }
    try {
      await ref.read(savedListsProvider.notifier).saveAll(created);
    } catch (_) {
      if (mounted) _showMessage(l10n.listSaveFailed);
      return false;
    }
    if (!mounted) return true;
    // New tabs go to the front, so the last is added first to keep the order.
    final recent = ref.read(recentListsProvider.notifier);
    for (final list
        in created.take(RecentListsNotifier.maxTabs).toList().reversed) {
      unawaited(recent.touch(list.name));
    }
    // Replacing the options on screen was agreed to above.
    _open(created.first.name);
    if (duplicates > 0) {
      _showMessage(l10n.listDuplicateItemsDiscarded(duplicates));
    } else {
      _showConfirmation(
        created.length > 1
            ? l10n.listListsSaved(created.length)
            : l10n.listItemsAdded(created.single.items.length),
      );
    }
    return true;
  }

  Future<void> _copyAiPrompt() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await Clipboard.setData(const ClipboardData(text: listAiPrompt));
      if (mounted) _showConfirmation(l10n.listPromptCopied);
    } catch (_) {
      if (mounted) _showConfirmation(l10n.listActionFailed);
    }
  }

  Future<void> _copyItems() async {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.read(listPickerProvider);
    final text = switch (state.name) {
      final name? => formatTitledLists([(title: name, options: state.items)]),
      null => formatListText(state.items),
    };
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) _showConfirmation(l10n.listCopied);
    } catch (_) {
      if (mounted) _showConfirmation(l10n.listActionFailed);
    }
  }

  /// The saved lists, or null when the device's storage cannot be read.
  /// Each call after a failure tries again.
  Future<List<SavedList>?> _savedLists() async {
    if (ref.read(savedListsProvider).hasError) {
      ref.invalidate(savedListsProvider);
      ref.invalidate(recentListsProvider);
    }
    try {
      return await ref.read(savedListsProvider.future);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveList() async {
    final savedLists = await _savedLists();
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    if (savedLists == null) {
      _showMessage(l10n.listSaveFailed);
      return;
    }
    final current = ref.read(listPickerProvider);
    final name = await showSaveListDialog(
      context,
      savedLists: savedLists,
      currentName: current.name,
    );
    if (name == null || !mounted) return;
    final saved = SavedList(
      name: name,
      items: current.items,
      weights: current.weights,
    );
    try {
      await ref.read(savedListsProvider.notifier).save(saved);
      if (!mounted) return;
      unawaited(ref.read(recentListsProvider.notifier).touch(name));
      // The options may have changed during the write; only name what was saved.
      final latest = ref.read(listPickerProvider);
      if (saved.hasContent(latest.items, latest.weights)) {
        ref.read(listPickerProvider.notifier).setName(name);
      }
    } catch (_) {
      if (mounted) _showMessage(l10n.listSaveFailed);
    }
  }

  /// Keeps a named list in step with the options on screen.
  Future<void> _storeChanges(ListPickerState state) async {
    try {
      await ref
          .read(savedListsProvider.notifier)
          .replace(
            SavedList(
              name: state.name!,
              items: state.items,
              weights: state.weights,
            ),
          );
    } catch (_) {
      if (mounted) _showMessage(AppLocalizations.of(context)!.listSaveFailed);
    }
  }

  /// Whether the options on screen may be replaced: they are empty, saved
  /// already, or the user agreed to lose them.
  Future<bool> _mayDiscardOptions() async {
    await ref.read(savedListsProvider.notifier).settled;
    if (!mounted) return false;
    final savedLists = await _savedLists() ?? const [];
    if (!mounted) return false;
    final state = ref.read(listPickerProvider);
    if (state.items.isEmpty ||
        savedLists.any((list) => list.hasContent(state.items, state.weights))) {
      return true;
    }
    return confirmDiscardOptions(context);
  }

  Future<void> _openSavedList() async {
    // Loaded first, so the sheet never claims there are no lists meanwhile.
    final savedLists = await _savedLists();
    if (!mounted) return;
    if (savedLists == null) {
      _showMessage(AppLocalizations.of(context)!.listActionFailed);
      return;
    }
    final list = await showSavedListsSheet(context);
    if (list == null || !mounted) return;
    await _switchTo(list.name);
  }

  /// Opens the saved list called [name], unless it is on screen already.
  Future<void> _switchTo(String name) async {
    if (!await _mayDiscardOptions() || !mounted) return;
    _open(name);
  }

  void _open(String name) {
    bool isCurrent(SavedList list) {
      final state = ref.read(listPickerProvider);
      return state.name != null &&
          list.hasName(state.name!) &&
          list.hasContent(state.items, state.weights);
    }

    // Looked up only now, so changes stored meanwhile are included.
    final list = ref
        .read(savedListsProvider)
        .value
        ?.where((list) => list.hasName(name))
        .firstOrNull;
    if (list == null || ref.read(listPickerProvider).isLoading) return;
    if (!isCurrent(list)) {
      ref
          .read(listPickerProvider.notifier)
          .openList(name: list.name, items: list.items, weights: list.weights);
    }
    unawaited(ref.read(recentListsProvider.notifier).touch(list.name));
  }

  Future<void> _newList() async {
    if (!await _mayDiscardOptions() || !mounted) return;
    ref.read(listPickerProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(listPickerProvider);
    final controller = ref.read(listPickerProvider.notifier);
    final canPick = state.items.length >= 2 && !state.isLoading;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    ref.listen<ListPickerState>(listPickerProvider, (previous, next) {
      if (next.isLoading ||
          next.name != previous?.name ||
          !identical(next.items, previous?.items) ||
          !identical(next.weights, previous?.weights)) {
        _withdrawUndo();
      }
      if (next.name != null &&
          next.name == previous?.name &&
          (!identical(next.items, previous?.items) ||
              !identical(next.weights, previous?.weights))) {
        unawaited(_storeChanges(next));
      }
      // The wheel mode plays its own haptic/sound once its spin animation
      // visually settles (see ListPickerWheelView), since its result arrives
      // from the service well before the animation finishes.
      if (_mode == _ListPickerMode.classic &&
          next.selectedIndex != null &&
          next.selectedIndex != previous?.selectedIndex) {
        HapticFeedback.mediumImpact();
        ref.read(soundEffectsProvider.notifier).playDecision();
        unawaited(
          ref
              .read(resultsHistoryProvider.notifier)
              .addEntry(
                modality: HistoryModality.list,
                resultLabel: next.items[next.selectedIndex!],
              ),
        );
      }
    });

    // Everything that precedes the ritual object — the field, the toggle,
    // and (classic only) the pick button that triggers the reveal — lives in
    // `header`, exactly as the dice screen's controls precede its arena.
    // Classic's own trailing gap (20 after the button; 16 after the toggle
    // for wheel, which has no button of its own) is folded into `header` too,
    // so `stageSpacing` stays 0 for both modes and never doubles it up.
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RitualHeader(
          eyebrow: l10n.listEyebrow,
          title: l10n.listTitle,
          subtitle: l10n.listSubtitle,
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  // A single-line field would strip the line breaks of a
                  // pasted list and fuse its options together. Here a line
                  // break, pasted or from a hardware Enter key, adds them.
                  minLines: 1,
                  maxLines: 3,
                  keyboardType: TextInputType.text,
                  onChanged: (text) {
                    if (text.contains('\n')) _addItem();
                  },
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addItem(),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: l10n.listAddOptionHint,
                    hintStyle: const TextStyle(color: AppColors.textDim),
                    filled: true,
                    fillColor: const Color(0x0DFFFFFF),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0x24FFFFFF)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0x24FFFFFF)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            _AddButton(onTap: state.isLoading ? null : _addItem),
          ],
        ),
        const SizedBox(height: 8),
        _ListActions(
          onPaste: state.isLoading ? null : _pasteItems,
          onCopy: state.items.isEmpty ? null : _copyItems,
          onSave: state.items.isEmpty ? null : _saveList,
          onOpenSaved: state.isLoading ? null : _openSavedList,
          onNew: (state.items.isEmpty && state.name == null) || state.isLoading
              ? null
              : _newList,
        ),
        RecentListTabs(
          currentName: state.name,
          onSelected: state.isLoading ? null : _switchTo,
        ),
        const SizedBox(height: 12),
        _ModeToggle(
          mode: _mode,
          onChanged: (mode) => setState(() => _mode = mode),
        ),
        const SizedBox(height: 16),
        if (_mode == _ListPickerMode.classic) ...[
          RitualButton(
            label: l10n.listChooseButton,
            onPressed: canPick
                ? () => controller.pickItem(reduceMotion: reduceMotion)
                : null,
            maxWidth: double.infinity,
          ),
          const SizedBox(height: 20),
        ],
      ],
    );

    // Whether the loading indicator is standing in for the reveal right now
    // (classic mode only; the wheel owns its own spin animation and never
    // hides the item list beneath it).
    final showsLoadingStage =
        _mode == _ListPickerMode.classic &&
        state.isLoading &&
        !state.isScanning;
    final showsSelectedBanner =
        _mode == _ListPickerMode.classic &&
        !showsLoadingStage &&
        state.items.isNotEmpty &&
        state.selectedIndex != null;
    // Only `expanded` has a reveal pane to fill; compact and medium share the
    // stacked layout the original screen always used, where this in-between
    // state (items added, nothing drawn yet) rendered nothing at all.
    final isExpandedBand = ritualBandOf(context).isExpanded;

    final stage = _buildStage(
      l10n,
      state,
      showsLoadingStage,
      showsSelectedBanner,
      isExpandedBand,
    );

    return RitualScreenFrame(
      header: header,
      // Both modes already fold their own leading gap into `header` above,
      // so the frame must not add a second one in front of the stage.
      stageSpacing: 0,
      // Wheel's gap before its item list only exists when there is a list to
      // show; classic's gap before its item list only exists when the banner
      // that precedes them is showing. Neither is the frame's default 24.
      stageSpacingAfter: _mode == _ListPickerMode.wheel
          ? 22
          : (showsSelectedBanner ? 16 : 0),
      // Unlike dice's arena, every classic-mode stage widget here already
      // reports the same width the frame would center it in (the spinner's
      // own `Center` fills the available width before deciding where to put
      // the indicator; the empty-state and banner cards are explicitly
      // `width: double.infinity`) — confirmed against the pre-refactor
      // screen, whose spinner sat at the identical x-offset. So the default
      // `stageAlignment` (center) already reproduces the original exactly
      // and needs no override.
      stage: isExpandedBand
          // The pane does not scroll by itself, and large text or a short
          // window can make its content taller than it.
          ? SingleChildScrollView(child: stage)
          : stage,
      body: _mode == _ListPickerMode.classic
          ? _buildClassicItems(state, controller, showsLoadingStage)
          : _buildWheelItems(state, controller),
    );
  }

  /// The ritual object for the current mode.
  ///
  /// Wheel mode has a real visual object (the wheel, which already carries
  /// its own spin button and hint/result banner). Classic mode has none in
  /// the original screen — the loading spinner, the "add two options" empty
  /// state, and the drawn-result banner are the only candidates. The
  /// remaining case — items already added but nothing picked yet — has no
  /// original widget to reuse either, but review established it is not a
  /// transient gap to leave blank: it is a normal steady state a user sits
  /// in while building their list, and the wheel's own hint container
  /// (`list_picker_wheel_view.dart`) already sets the app's convention for
  /// it — show a "ready to draw" hint rather than nothing. That hint only
  /// belongs in `expanded`, which is the only band with a reveal pane to
  /// fill; compact and medium keep rendering nothing here, exactly as the
  /// original always did (it had no concept of a reveal pane at all).
  Widget _buildStage(
    AppLocalizations l10n,
    ListPickerState state,
    bool showsLoadingStage,
    bool showsSelectedBanner,
    bool isExpandedBand,
  ) {
    if (_mode == _ListPickerMode.wheel) {
      return const ListPickerWheelView();
    }

    final selectedIndex = state.selectedIndex;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: showsLoadingStage
          ? const Padding(
              key: ValueKey('loading'),
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator()),
            )
          : state.items.isEmpty
          ? _EmptyState(
              key: const ValueKey('empty'),
              text: l10n.listEmptyState,
              help: _pasteHelp(),
            )
          : showsSelectedBanner
          ? _SelectedBanner(
              key: ValueKey('banner-$selectedIndex'),
              label: l10n.listChosenByUniverse,
              value: state.items[selectedIndex!],
            )
          : isExpandedBand
          ? _EmptyState(key: const ValueKey('ready'), text: l10n.listReadyHint)
          : const SizedBox.shrink(key: ValueKey('none')),
    );
  }

  Widget _pasteHelp() =>
      _PasteHelp(onPaste: _pasteItems, onCopyPrompt: _copyAiPrompt);

  /// Classic mode's item rows, moved out of the switcher above them so the
  /// reveal banner can live in the stage pane on its own in `expanded`. The
  /// original hid the whole item list — not just the banner — while the
  /// spinner stood in for it, so this stays hidden under the same guard.
  ///
  /// The original crossfaded the banner *and* the item rows as one unit on
  /// every add, remove and pick — keyed on
  /// `'${items.length}-${selectedIndex}'`. Splitting the banner into `stage`
  /// makes a single shared switcher impossible (the two now live in
  /// different frame slots), but wrapping this Column in its own
  /// `AnimatedSwitcher` with the identical key formula restores a crossfade
  /// for list changes — independent of the banner's fade rather than
  /// combined with it, but present instead of silently lost.
  Widget _buildClassicItems(
    ListPickerState state,
    ListPickerController controller,
    bool showsLoadingStage,
  ) {
    if (showsLoadingStage) {
      return const SizedBox.shrink();
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Column(
        key: ValueKey('${state.items.length}-${state.selectedIndex ?? -1}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < state.items.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            _ItemRow(
              index: i,
              label: state.items[i],
              weight: state.weights[i],
              selected: state.selectedIndex == i,
              scanning: state.isScanning && state.scanIndex == i,
              onWeightChanged: state.isLoading
                  ? null
                  : (weight) => controller.setWeight(i, weight),
              onRemove: state.isLoading ? null : () => _removeItem(i),
            ),
          ],
        ],
      ),
    );
  }

  /// Wheel mode's item rows: full, untruncated labels always stay available
  /// here — the wheel itself may need to shorten long labels to fit a slice.
  Widget _buildWheelItems(
    ListPickerState state,
    ListPickerController controller,
  ) {
    // The wheel's own message already asks for options.
    if (state.items.isEmpty) return _EmptyState(help: _pasteHelp());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < state.items.length; i++) ...[
          if (i > 0) const SizedBox(height: 9),
          _ItemRow(
            index: i,
            label: state.items[i],
            weight: state.weights[i],
            selected: false,
            scanning: false,
            onWeightChanged: state.isLoading
                ? null
                : (weight) => controller.setWeight(i, weight),
            onRemove: state.isLoading ? null : () => _removeItem(i),
          ),
        ],
      ],
    );
  }
}

class _ListActions extends StatelessWidget {
  const _ListActions({
    required this.onPaste,
    required this.onCopy,
    required this.onSave,
    required this.onOpenSaved,
    required this.onNew,
  });

  final VoidCallback? onPaste;
  final VoidCallback? onCopy;
  final VoidCallback? onSave;
  final VoidCallback? onOpenSaved;
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      children: [
        for (final (key, icon, label, onTap) in [
          ('paste', Icons.content_paste, l10n.listPaste, onPaste),
          ('copy', Icons.copy, l10n.listCopy, onCopy),
          ('save', Icons.bookmark_add_outlined, l10n.listSave, onSave),
          ('open', Icons.bookmarks_outlined, l10n.listOpenSaved, onOpenSaved),
          ('new', Icons.add, l10n.listNew, onNew),
        ])
          Expanded(
            child: TextButton(
              key: Key('list-action-$key'),
              onPressed: onTap,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.gold1,
                disabledForegroundColor: AppColors.textDim,
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                minimumSize: const Size(0, 48),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(height: 3),
                  // A long label shrinks without moving its icon.
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final _ListPickerMode mode;
  final ValueChanged<_ListPickerMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: const Color(0x0AFFFFFF),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeToggleButton(
              label: l10n.listModeClassic,
              selected: mode == _ListPickerMode.classic,
              onTap: () => onChanged(_ListPickerMode.classic),
            ),
          ),
          Expanded(
            child: _ModeToggleButton(
              label: l10n.listModeWheel,
              selected: mode == _ListPickerMode.wheel,
              onTap: () => onChanged(_ListPickerMode.wheel),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeToggleButton extends StatelessWidget {
  const _ModeToggleButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            gradient: selected
                ? const LinearGradient(
                    colors: [AppColors.gold1, AppColors.gold2],
                  )
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.goldText : AppColors.textSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                colors: [AppColors.gold1, AppColors.gold2],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Text(
              '+',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.goldText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({super.key, this.text, this.help});

  final String? text;
  final Widget? help;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: const Color(0x0AFFFFFF),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Column(
        children: [
          if (text case final text?)
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, color: AppColors.textDim),
            ),
          if (text != null && help != null) const SizedBox(height: 16),
          ?help,
        ],
      ),
    );
  }
}

/// Explains that whole lists can be pasted, which the Paste button alone does
/// not show.
class _PasteHelp extends StatelessWidget {
  const _PasteHelp({required this.onPaste, required this.onCopyPrompt});

  final VoidCallback onPaste;
  final VoidCallback onCopyPrompt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = OutlinedButton.styleFrom(
      foregroundColor: AppColors.gold1,
      side: const BorderSide(color: Color(0x40FFFFFF)),
      minimumSize: const Size(0, 48),
    );
    return Column(
      children: [
        Text(
          l10n.listPasteHint,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13.5, color: AppColors.textSoft),
        ),
        const SizedBox(height: 10),
        Text(
          l10n.listPasteExample,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('list-help-paste'),
              onPressed: onPaste,
              style: style,
              child: Text(l10n.listPaste),
            ),
            OutlinedButton(
              key: const Key('list-help-prompt'),
              onPressed: onCopyPrompt,
              style: style,
              child: Text(l10n.listCopyPrompt, textAlign: TextAlign.center),
            ),
          ],
        ),
      ],
    );
  }
}

class _SelectedBanner extends StatelessWidget {
  const _SelectedBanner({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [
            AppColors.listResultGradientStart,
            AppColors.listResultGradientEnd,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.whiteMuted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.index,
    required this.label,
    required this.weight,
    required this.selected,
    required this.scanning,
    required this.onWeightChanged,
    required this.onRemove,
  });

  final int index;
  final String label;
  final int weight;
  final bool selected;
  final bool scanning;
  final ValueChanged<int>? onWeightChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: selected
            ? const LinearGradient(
                colors: [
                  AppColors.listResultGradientStart,
                  AppColors.listResultGradientEnd,
                ],
              )
            : null,
        color: selected
            ? null
            : (scanning ? AppColors.runeAmberFaint : const Color(0x0AFFFFFF)),
        border: Border.all(
          color: selected
              ? AppColors.runePurple
              : (scanning
                    ? AppColors.gold2.withValues(alpha: 0.5)
                    : const Color(0x14FFFFFF)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected
                  ? const Color(0x38FFFFFF)
                  : const Color(0x14FFFFFF),
            ),
            child: Text(
              '${index + 1}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _WeightStepper(weight: weight, onChanged: onWeightChanged),
          const SizedBox(width: 4),
          InkWell(
            onTap: onRemove,
            borderRadius: BorderRadius.circular(13),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(
                Icons.close,
                size: 18,
                color: onRemove == null
                    ? AppColors.textDim.withValues(alpha: 0.4)
                    : AppColors.textDim,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact `− ×N +` control that sets how often an option is drawn
/// relative to the others (an option with ×2 is twice as likely as ×1).
class _WeightStepper extends StatelessWidget {
  const _WeightStepper({required this.weight, required this.onChanged});

  final int weight;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final onChanged = this.onChanged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WeightButton(
          icon: Icons.remove,
          tooltip: l10n.listWeightDecrease,
          onPressed: onChanged == null || weight <= listMinItemWeight
              ? null
              : () => onChanged(weight - 1),
        ),
        Semantics(
          label: l10n.listWeightValue(weight),
          excludeSemantics: true,
          child: SizedBox(
            width: 30,
            child: Text(
              '×$weight',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textSoft,
              ),
            ),
          ),
        ),
        _WeightButton(
          icon: Icons.add,
          tooltip: l10n.listWeightIncrease,
          onPressed: onChanged == null || weight >= listMaxItemWeight
              ? null
              : () => onChanged(weight + 1),
        ),
      ],
    );
  }
}

class _WeightButton extends StatelessWidget {
  const _WeightButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon),
      iconSize: 16,
      tooltip: tooltip,
      onPressed: onPressed,
      color: AppColors.textDim,
      disabledColor: AppColors.textDim.withValues(alpha: 0.3),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
    );
  }
}
