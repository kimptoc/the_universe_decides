import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:theuniversedecides/controllers/list_picker_controller.dart';
import 'package:theuniversedecides/utils/list_item_dedup.dart';

/// A named list of options the user kept for later.
@immutable
class SavedList {
  const SavedList({
    required this.name,
    required this.items,
    required this.weights,
  });

  final String name;
  final List<String> items;

  /// Draw weight of each item, parallel to [items].
  final List<int> weights;

  bool hasName(String other) =>
      listItemComparisonKey(name) == listItemComparisonKey(other);

  bool hasContent(List<String> otherItems, List<int> otherWeights) =>
      listEquals(items, otherItems) && listEquals(weights, otherWeights);

  Map<String, Object?> toJson() => {
    'name': name,
    'items': items,
    'weights': weights,
  };

  static SavedList? tryFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final name = json['name'];
    final items = json['items'];
    final weights = json['weights'];
    if (name is! String ||
        items is! List ||
        items.any((item) => item is! String) ||
        weights is! List ||
        weights.length != items.length ||
        weights.any((weight) => weight is! int)) {
      return null;
    }
    return SavedList(
      name: name,
      items: items.cast<String>(),
      weights: [
        for (final weight in weights.cast<int>())
          weight.clamp(listMinItemWeight, listMaxItemWeight),
      ],
    );
  }
}

/// A list that was deleted, and where it stood among the saved lists.
typedef DeletedList = ({SavedList list, int index});

final savedListsProvider =
    AsyncNotifierProvider<SavedListsNotifier, List<SavedList>>(
      SavedListsNotifier.new,
      // Fail at once, so the UI can report it instead of waiting for retries.
      retry: (_, _) => null,
    );

/// The user's saved lists, most recently saved first. They are stored in the
/// app's own preferences; nothing is sent anywhere.
class SavedListsNotifier extends AsyncNotifier<List<SavedList>> {
  static const storageKey = 'saved_lists_v1';

  @override
  Future<List<SavedList>> build() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(storageKey);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [for (final entry in decoded) ?SavedList.tryFromJson(entry)];
    } on FormatException {
      return const [];
    }
  }

  /// Saves [list], replacing any list with the same name.
  ///
  /// Throws when the device refuses the write, so the UI never claims a list
  /// was kept when it was not.
  Future<void> save(SavedList list) => saveAll([list]);

  /// Saves several lists in one write, so either all are kept or none. Their
  /// names must differ.
  Future<void> saveAll(List<SavedList> added) {
    assert(
      added.map((list) => listItemComparisonKey(list.name)).toSet().length ==
          added.length,
    );
    return _update(
      (lists) => [
        ...added,
        ...lists.where(
          (saved) => !added.any((list) => saved.hasName(list.name)),
        ),
      ],
    );
  }

  /// Stores new content for a list that is already saved, in its place. Does
  /// nothing when the list was deleted meanwhile.
  Future<void> replace(SavedList list) => _update((lists) {
    final index = lists.indexWhere((saved) => saved.hasName(list.name));
    if (index < 0 || lists[index].hasContent(list.items, list.weights)) {
      return lists;
    }
    return [...lists]..[index] = list;
  });

  /// Completes once every change made so far was stored or has failed.
  Future<void> get settled => _lastUpdate;

  /// Deletes the list called [name]. Returns it with its position, for
  /// [restore], or null when there was none.
  Future<DeletedList?> delete(String name) async {
    DeletedList? deleted;
    await _update((lists) {
      final index = lists.indexWhere((saved) => saved.hasName(name));
      if (index < 0) return lists;
      deleted = (list: lists[index], index: index);
      return [...lists]..removeAt(index);
    });
    return deleted;
  }

  /// Puts back a deleted list. Returns false, and changes nothing, when a list
  /// with its name was saved meanwhile.
  Future<bool> restore(DeletedList deleted) async {
    var restored = false;
    await _update((lists) {
      if (lists.any((saved) => saved.hasName(deleted.list.name))) return lists;
      restored = true;
      return [...lists]
        ..insert(math.min(deleted.index, lists.length), deleted.list);
    });
    return restored;
  }

  Future<void> _lastUpdate = Future.value();

  /// Runs changes one after another, so none starts from a list that an
  /// unfinished one is about to replace. A [change] that returns the lists it
  /// was given writes nothing.
  Future<void> _update(List<SavedList> Function(List<SavedList>) change) {
    final update = _lastUpdate.then((_) async {
      final lists = await future;
      final changed = change(lists);
      if (!identical(changed, lists)) await _store(changed);
    });
    _lastUpdate = update.catchError((Object _) {});
    return update;
  }

  Future<void> _store(List<SavedList> lists) async {
    final preferences = await SharedPreferences.getInstance();
    final stored = await preferences.setString(
      storageKey,
      jsonEncode([for (final list in lists) list.toJson()]),
    );
    if (!stored) throw StateError('Saved lists could not be written');
    state = AsyncData(lists);
  }
}
