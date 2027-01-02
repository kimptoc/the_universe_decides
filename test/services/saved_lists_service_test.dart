import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theuniversedecides/services/saved_lists_service.dart';

const _dinner = SavedList(
  name: 'Dinner',
  items: ['Pizza', 'Sushi'],
  weights: [1, 3],
);
const _films = SavedList(name: 'Films', items: ['Alien'], weights: [1]);

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('several lists survive a restart, weights included', () async {
    final notifier = _container().read(savedListsProvider.notifier);
    await notifier.save(_dinner);
    await notifier.save(_films);

    final lists = await _container().read(savedListsProvider.future);
    expect(lists.map((list) => list.name), ['Films', 'Dinner']);
    expect(lists.last.hasContent(['Pizza', 'Sushi'], [1, 3]), isTrue);
  });

  test('saving under the same name replaces that list only', () async {
    final container = _container();
    final notifier = container.read(savedListsProvider.notifier);
    await notifier.save(_dinner);
    await notifier.save(_films);
    await notifier.save(
      const SavedList(name: ' dinner ', items: ['Tacos'], weights: [1]),
    );

    final lists = await container.read(savedListsProvider.future);
    expect(lists, hasLength(2));
    expect(lists.first.items, ['Tacos']);
  });

  test('saves made at the same time are all kept', () async {
    final container = _container();
    final notifier = container.read(savedListsProvider.notifier);
    await Future.wait([notifier.save(_dinner), notifier.save(_films)]);
    expect(await container.read(savedListsProvider.future), hasLength(2));
  });

  test('delete removes the named list', () async {
    final notifier = _container().read(savedListsProvider.notifier);
    await notifier.save(_dinner);
    await notifier.save(_films);
    await notifier.delete('Dinner');

    final lists = await _container().read(savedListsProvider.future);
    expect(lists.single.name, 'Films');
  });

  test('restore puts a list back, but never over a newer one', () async {
    final container = _container();
    final notifier = container.read(savedListsProvider.notifier);
    await notifier.save(_films);
    await notifier.save(_dinner);
    final deleted = await notifier.delete('Films');
    expect(await notifier.delete('Films'), isNull);

    expect(await notifier.restore(deleted!), isTrue);
    expect(await notifier.restore(deleted), isFalse);
    final lists = await container.read(savedListsProvider.future);
    expect([for (final list in lists) list.name], ['Dinner', 'Films']);
  });

  test('damaged entries are skipped', () async {
    SharedPreferences.setMockInitialValues({
      SavedListsNotifier.storageKey:
          '[{"name":"Bad","items":["a"],"weights":[]},'
          '{"name":"Good","items":["a"],"weights":[500]}]',
    });
    final lists = await _container().read(savedListsProvider.future);
    expect(lists.single.name, 'Good');
    expect(lists.single.weights, [99]);
  });
}
