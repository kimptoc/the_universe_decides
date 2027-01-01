import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:theuniversedecides/services/saved_lists_service.dart';
import 'package:theuniversedecides/utils/list_item_dedup.dart';

/// A tab for a saved list. The highest [used] is the latest one used.
typedef RecentList = ({String name, int used});

final recentListsProvider =
    AsyncNotifierProvider<RecentListsNotifier, List<RecentList>>(
      RecentListsNotifier.new,
      retry: (_, _) => null,
    );

/// Names of the saved lists used last, in the order of their tabs.
///
/// A tab keeps its place when its list is used again, so the row does not
/// shuffle under the user's finger.
class RecentListsNotifier extends AsyncNotifier<List<RecentList>> {
  static const storageKey = 'recent_lists_v1';
  static const maxTabs = 6;

  @override
  Future<List<RecentList>> build() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(storageKey);
    if (raw != null) {
      try {
        if (jsonDecode(raw) case final List<dynamic> entries) {
          return [
            for (final entry in entries)
              if (entry case {
                'name': final String name,
                'used': final int used,
              })
                (name: name, used: used),
          ];
        }
      } on FormatException {
        // Start again from the saved lists.
      }
    }
    // Lists saved before there were tabs get them too.
    final saved = await ref.read(savedListsProvider.future);
    return [
      for (final (index, list) in saved.take(maxTabs).indexed)
        (name: list.name, used: maxTabs - index),
    ];
  }

  /// Marks the list called [name] as the latest one used.
  Future<void> touch(String name) => _change((tabs) {
    final used = tabs.fold(0, (last, tab) => tab.used > last ? tab.used : last);
    final latest = (name: name, used: used + 1);
    if (tabs.any((tab) => _same(tab.name, name))) {
      return [for (final tab in tabs) _same(tab.name, name) ? latest : tab];
    }
    final kept = [...tabs];
    while (kept.length >= maxTabs) {
      kept.remove(kept.reduce((a, b) => a.used <= b.used ? a : b));
    }
    return [latest, ...kept];
  });

  Future<void> remove(String name) =>
      _change((tabs) => [...tabs.where((tab) => !_same(tab.name, name))]);

  /// Tabs are a convenience, so a storage failure never reaches the user.
  Future<void> _change(
    List<RecentList> Function(List<RecentList>) change,
  ) async {
    try {
      await future;
      final tabs = change(state.requireValue);
      state = AsyncData(tabs);
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        storageKey,
        jsonEncode([
          for (final tab in tabs) {'name': tab.name, 'used': tab.used},
        ]),
      );
    } catch (error) {
      debugPrint('Recent lists could not be kept: $error');
    }
  }

  static bool _same(String a, String b) =>
      listItemComparisonKey(a) == listItemComparisonKey(b);
}
