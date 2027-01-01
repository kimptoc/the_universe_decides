import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theuniversedecides/services/recent_lists_service.dart';
import 'package:theuniversedecides/services/saved_lists_service.dart';

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

Future<List<String>> _names(ProviderContainer container) async => [
  for (final tab in await container.read(recentListsProvider.future)) tab.name,
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('tabs keep their place and the least recently used gives way', () async {
    final container = _container();
    final notifier = container.read(recentListsProvider.notifier);
    for (final name in ['A', 'B', 'C', 'D', 'E', 'F']) {
      await notifier.touch(name);
    }
    expect(await _names(container), ['F', 'E', 'D', 'C', 'B', 'A']);

    await notifier.touch('a');
    await notifier.touch('c');
    expect(await _names(container), ['F', 'E', 'D', 'c', 'B', 'a']);

    await notifier.touch('G');
    expect(await _names(container), ['G', 'F', 'E', 'D', 'c', 'a']);
    // The order survives a restart.
    expect(await _names(_container()), ['G', 'F', 'E', 'D', 'c', 'a']);
  });

  test('a removed list loses its tab', () async {
    final container = _container();
    final notifier = container.read(recentListsProvider.notifier);
    await Future.wait([notifier.touch('A'), notifier.touch('B')]);
    await notifier.remove('A');
    expect(await _names(_container()), ['B']);
  });

  test('lists saved before there were tabs get them', () async {
    SharedPreferences.setMockInitialValues({
      SavedListsNotifier.storageKey:
          '[{"name":"Dinner","items":["a"],"weights":[1]},'
          '{"name":"Films","items":["b"],"weights":[1]}]',
    });
    expect(await _names(_container()), ['Dinner', 'Films']);
  });
}
