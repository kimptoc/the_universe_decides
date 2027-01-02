import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:theuniversedecides/services/random_org_service.dart';
import 'package:theuniversedecides/utils/list_item_dedup.dart';
import 'package:theuniversedecides/utils/list_text_parser.dart';
import 'package:theuniversedecides/utils/weighted_pick.dart';

const _unset = Object();

/// Allowed range for an item's draw weight. New items start at the minimum.
const int listMinItemWeight = 1;
const int listMaxItemWeight = 99;

final listPickerProvider =
    NotifierProvider<ListPickerController, ListPickerState>(
      ListPickerController.new,
    );

class ListPickerState {
  const ListPickerState({
    this.items = const [],
    this.weights = const [],
    this.isLoading = false,
    this.isScanning = false,
    this.scanIndex,
    this.selectedIndex,
    this.name,
  });

  final List<String> items;

  /// Draw weight of each item, parallel to [items]. An item with weight 2 is
  /// twice as likely to be chosen as an item with weight 1.
  final List<int> weights;
  final bool isLoading;
  final bool isScanning;
  final int? scanIndex;
  final int? selectedIndex;

  /// Name this list was saved or opened under, or null for an unsaved list.
  /// Changes to a named list are saved automatically.
  final String? name;

  ListPickerState copyWith({
    List<String>? items,
    List<int>? weights,
    bool? isLoading,
    bool? isScanning,
    Object? scanIndex = _unset,
    Object? selectedIndex = _unset,
    Object? name = _unset,
  }) {
    return ListPickerState(
      items: items ?? this.items,
      weights: weights ?? this.weights,
      isLoading: isLoading ?? this.isLoading,
      isScanning: isScanning ?? this.isScanning,
      scanIndex: identical(scanIndex, _unset)
          ? this.scanIndex
          : scanIndex as int?,
      selectedIndex: identical(selectedIndex, _unset)
          ? this.selectedIndex
          : selectedIndex as int?,
      name: identical(name, _unset) ? this.name : name as String?,
    );
  }
}

/// Outcome of a call to [ListPickerController.addItem], used by the UI to
/// decide whether (and how) to surface duplicate-item feedback.
class AddItemOutcome {
  const AddItemOutcome({
    required this.addedCount,
    required this.duplicateCount,
    required this.candidateCount,
  });

  /// How many items were actually inserted.
  final int addedCount;

  /// How many candidates were dropped because they duplicated an existing
  /// item or an earlier candidate in the same batch.
  final int duplicateCount;

  /// How many non-blank candidates were parsed from the raw input (before
  /// deduplication). One candidate means the user was adding a single item
  /// (no comma-separated or multi-line batch).
  final int candidateCount;

  bool get hasDuplicates => duplicateCount > 0;

  bool get isSingleCandidate => candidateCount == 1;
}

class ListPickerController extends Notifier<ListPickerState> {
  /// Mirrors the reveal cadence from the Claude Design prototype: quick
  /// ticks that quadratically slow down before landing on the result.
  static const int _extraScanSteps = 8;

  /// Keeps the scan of a long, pasted list from lasting tens of seconds.
  static const int _maxItemScanSteps = 24;
  static const int _minStepDelayMs = 45;
  static const int _maxExtraDelayMs = 260;

  late final RandomOrgService _randomOrgService;
  final math.Random _scanRandom = math.Random();

  @override
  ListPickerState build() {
    _randomOrgService = ref.read(randomOrgServiceProvider);
    return const ListPickerState();
  }

  /// Parses [value] into one or more items, separated by commas or by line
  /// breaks (see [parseListText]; the input is never split on spaces, so
  /// multi-word items like "Nova York" stay intact), then appends only the ones that aren't already present —
  /// comparing trimmed and case-insensitively while preserving the original
  /// casing/spacing for display and the original order of survivors.
  static const _noOpOutcome = AddItemOutcome(
    addedCount: 0,
    duplicateCount: 0,
    candidateCount: 0,
  );

  AddItemOutcome addItem(String value) {
    if (state.isLoading) {
      return _noOpOutcome;
    }

    final candidates = parseListText(value);
    if (candidates.isEmpty) {
      return _noOpOutcome;
    }

    final deduped = dedupeListItems(
      candidates: candidates,
      existingItems: state.items,
    );

    if (deduped.items.isNotEmpty) {
      state = state.copyWith(
        items: [...state.items, ...deduped.items],
        weights: [
          ...state.weights,
          for (var i = 0; i < deduped.items.length; i++) listMinItemWeight,
        ],
        selectedIndex: null,
      );
    }

    return AddItemOutcome(
      addedCount: deduped.items.length,
      duplicateCount: deduped.duplicateCount,
      candidateCount: candidates.length,
    );
  }

  /// Replaces the current options with a saved list.
  void openList({
    required String name,
    required List<String> items,
    required List<int> weights,
  }) {
    if (state.isLoading) return;
    state = ListPickerState(name: name, items: items, weights: weights);
  }

  /// Names the current list after it was saved, or unnames it with null.
  void setName(String? name) => state = state.copyWith(name: name);

  /// Unnames the current list if it is the one called [name].
  void forgetName(String name) {
    final current = state.name;
    if (current != null &&
        listItemComparisonKey(current) == listItemComparisonKey(name)) {
      setName(null);
    }
  }

  /// Starts over with an empty, unnamed list.
  void clear() {
    if (state.isLoading) return;
    state = const ListPickerState();
  }

  void removeItem(int index) {
    if (state.isLoading) {
      return;
    }
    final updatedItems = [...state.items]..removeAt(index);
    final updatedWeights = [...state.weights]..removeAt(index);
    int? selectedIndex = state.selectedIndex;

    if (selectedIndex == index) {
      selectedIndex = null;
    } else if (selectedIndex != null && selectedIndex > index) {
      selectedIndex = selectedIndex - 1;
    }

    state = state.copyWith(
      items: updatedItems,
      weights: updatedWeights,
      selectedIndex: selectedIndex,
    );
  }

  /// Puts back the options of [earlier], to undo an edit made since. The name
  /// and any result are not part of an edit, so the result is cleared.
  void restoreOptions(ListPickerState earlier) {
    if (state.isLoading) return;
    state = state.copyWith(
      items: earlier.items,
      weights: earlier.weights,
      selectedIndex: null,
    );
  }

  /// Sets the draw weight of the item at [index], clamped to
  /// [listMinItemWeight]..[listMaxItemWeight].
  void setWeight(int index, int weight) {
    if (state.isLoading || index < 0 || index >= state.weights.length) {
      return;
    }
    final updatedWeights = [...state.weights];
    updatedWeights[index] = weight.clamp(listMinItemWeight, listMaxItemWeight);
    state = state.copyWith(weights: updatedWeights);
  }

  /// Draws one weighted ticket through the randomness service and maps it
  /// to the winning item index.
  Future<int> _drawWeightedIndex() async {
    final weights = state.weights;
    final values = await _randomOrgService.fetchIntegers(
      count: 1,
      min: 0,
      max: totalWeight(weights) - 1,
    );
    return weightedIndexForTicket(weights, values.isEmpty ? 0 : values.first);
  }

  /// Fetches the real result, then reveals it through a roulette-style scan
  /// that cycles the highlighted item faster than it settles — matching the
  /// Claude Design prototype's reveal timing. Pass [reduceMotion] to skip
  /// straight to the result for users who disabled animations.
  Future<void> pickItem({bool reduceMotion = false}) async {
    if (state.items.isEmpty || state.isLoading || state.isScanning) {
      return;
    }

    final itemCount = state.items.length;
    state = state.copyWith(
      isLoading: true,
      isScanning: !reduceMotion,
      scanIndex: null,
      selectedIndex: null,
    );

    final fetchFuture = _drawWeightedIndex();

    if (!reduceMotion) {
      final totalSteps =
          math.min(itemCount * 2, _maxItemScanSteps) + _extraScanSteps;
      for (var step = 1; step <= totalSteps; step++) {
        final progress = step / totalSteps;
        final delayMs =
            _minStepDelayMs + (progress * progress * _maxExtraDelayMs).round();
        await Future.delayed(Duration(milliseconds: delayMs));
        state = state.copyWith(scanIndex: _scanRandom.nextInt(itemCount));
      }
    }

    final winner = await fetchFuture;
    state = state.copyWith(
      isLoading: false,
      isScanning: false,
      scanIndex: null,
      selectedIndex: winner,
    );
  }

  /// Fetches a winner through the exact same randomness service and weighted
  /// rule as [pickItem] (a single ticket in `[0, totalWeight)`), for the wheel mode's
  /// reveal. Unlike [pickItem], this does not drive a fake highlight scan —
  /// the wheel widget owns its own purely-visual spin animation and reads
  /// [ListPickerState.selectedIndex] once this resolves. Returns the winning
  /// index, or `null` when the spin was rejected (invalid list or already
  /// busy) so the caller never starts an animation without a result.
  Future<int?> spinWheel() async {
    if (state.items.length < 2 || state.isLoading || state.isScanning) {
      return null;
    }

    state = state.copyWith(
      isLoading: true,
      isScanning: false,
      scanIndex: null,
      selectedIndex: null,
    );

    final winner = await _drawWeightedIndex();

    state = state.copyWith(isLoading: false, selectedIndex: winner);
    return winner;
  }
}
