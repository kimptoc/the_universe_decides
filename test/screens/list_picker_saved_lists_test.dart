import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theuniversedecides/controllers/list_picker_controller.dart';
import 'package:theuniversedecides/l10n/generated/app_localizations.dart';
import 'package:theuniversedecides/screens/list_picker_screen.dart';
import 'package:theuniversedecides/services/recent_lists_service.dart';
import 'package:theuniversedecides/services/saved_lists_service.dart';
import 'package:theuniversedecides/utils/list_ai_prompt.dart';
import 'package:theuniversedecides/widgets/snack_bar_custom.dart';

late ProviderContainer _container;
String? _clipboard;

List<String> get _items => _container.read(listPickerProvider).items;

/// Holds every save until [written] completes.
class _SlowSavedLists extends SavedListsNotifier {
  final written = Completer<void>();

  @override
  Future<void> save(SavedList list) => written.future;
}

/// Counts the saves of new lists and holds them until [written] completes.
class _SlowNewLists extends SavedListsNotifier {
  final written = Completer<void>();
  var saves = 0;

  @override
  Future<void> saveAll(List<SavedList> added) async {
    saves++;
    await written.future;
    await super.saveAll(added);
  }
}

/// Refuses to store changes to a saved list.
class _ReadOnlySavedLists extends SavedListsNotifier {
  @override
  Future<void> replace(SavedList list) async {
    final lists = await future;
    if (!lists.any((saved) => saved.hasContent(list.items, list.weights))) {
      throw StateError('read only');
    }
  }
}

Future<void> _pump(
  WidgetTester tester, {
  Map<String, Object> stored = const {},
  SavedListsNotifier? notifier,
}) async {
  SharedPreferences.setMockInitialValues(stored);
  _container = ProviderContainer(
    overrides: [
      if (notifier != null) savedListsProvider.overrideWith(() => notifier),
    ],
  );
  addTearDown(_container.dispose);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        _clipboard = (call.arguments as Map)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        return _clipboard == null ? null : {'text': _clipboard};
      }
      return null;
    },
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 900);
  addTearDown(tester.view.reset);
  // The scope sits above the navigator, as in the app, so sheets see it.
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _container,
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ListPickerScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> _saveAs(WidgetTester tester, String name) async {
  await _tap(tester, 'list-action-save');
  await tester.enterText(find.byKey(const Key('list-name-field')), name);
  await tester.pump();
  await _tap(tester, 'list-save-confirm');
}

void main() {
  setUp(() => _clipboard = null);
  tearDown(SnackBarCustom.hideCurrentSnackBar);

  testWidgets('paste adds one option per line and copy returns them', (
    tester,
  ) async {
    await _pump(tester);
    _clipboard = '1. Pizza, large\n2. Sushi';
    await _tap(tester, 'list-action-paste');
    expect(_items, ['Pizza, large', 'Sushi']);
    expect(find.text('2 options added.'), findsOneWidget);

    await _tap(tester, 'list-action-copy');
    expect(_clipboard, 'Pizza, large\nSushi');
  });

  testWidgets('pasting an empty clipboard says so', (tester) async {
    await _pump(tester);
    await _tap(tester, 'list-action-paste');
    expect(find.text('There is no text to paste.'), findsOneWidget);
  });

  testWidgets('line breaks pasted into the field keep options apart', (
    tester,
  ) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField), 'Pizza\nSushi');
    await tester.pumpAndSettle();
    expect(_items, ['Pizza', 'Sushi']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('saves two lists and switches between them', (tester) async {
    await _pump(tester);
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    _container.read(listPickerProvider.notifier).setWeight(1, 4);
    await tester.pumpAndSettle();
    await _saveAs(tester, 'What is for dinner?');
    expect(find.text('What is for dinner?'), findsOneWidget);

    // Saved already, so clearing asks nothing.
    await _tap(tester, 'list-action-new');
    expect(_items, isEmpty);

    _container.read(listPickerProvider.notifier).addItem('Alien, Heat');
    await tester.pumpAndSettle();
    await _saveAs(tester, 'Films');

    await _tap(tester, 'list-action-open');
    await tester.tap(find.widgetWithText(ListTile, 'What is for dinner?'));
    await tester.pumpAndSettle();
    expect(_items, ['Pizza', 'Sushi']);
    expect(_container.read(listPickerProvider).weights, [1, 4]);
  });

  testWidgets('unsaved options are only dropped after confirmation', (
    tester,
  ) async {
    await _pump(tester);
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    await tester.pumpAndSettle();

    await _tap(tester, 'list-action-new');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_items, hasLength(2));

    await _tap(tester, 'list-action-new');
    await _tap(tester, 'list-confirm');
    expect(_items, isEmpty);
  });

  testWidgets('unreadable storage is reported, not shown as no lists', (
    tester,
  ) async {
    const empty = 'No saved lists yet. Add some options, then tap Save.';
    await _pump(tester, stored: {SavedListsNotifier.storageKey: 42});
    await _tap(tester, 'list-action-open');
    expect(find.text("That didn't work. Please try again."), findsOneWidget);
    expect(find.text(empty), findsNothing);

    // Trying again reads the storage again.
    SharedPreferences.setMockInitialValues({});
    await _tap(tester, 'list-action-open');
    expect(find.text(empty), findsOneWidget);
  });

  testWidgets('a list changed during the save does not take its name', (
    tester,
  ) async {
    final notifier = _SlowSavedLists();
    await _pump(tester, notifier: notifier);
    final picker = _container.read(listPickerProvider.notifier);
    picker.addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    await _saveAs(tester, 'Dinner');

    picker.clear();
    picker.addItem('Alien, Heat');
    notifier.written.complete();
    await tester.pumpAndSettle();
    expect(_container.read(listPickerProvider).name, isNull);
  });

  testWidgets('a tab switches lists with one tap and keeps changes', (
    tester,
  ) async {
    await _pump(
      tester,
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Dinner","items":["Pizza","Sushi"],"weights":[1,1]},'
            '{"name":"Films","items":["Alien"],"weights":[1]}]',
      },
    );
    await _tap(tester, 'list-tab-Dinner');
    expect(_items, ['Pizza', 'Sushi']);

    final picker = _container.read(listPickerProvider.notifier);
    picker.addItem('Tacos');
    picker.setWeight(0, 5);
    // Nothing is asked, even right after a change.
    await _tap(tester, 'list-tab-Films');
    expect(_items, ['Alien']);
    picker.addItem('Heat');
    await _tap(tester, 'list-tab-Dinner');
    expect(_items, ['Pizza', 'Sushi', 'Tacos']);
    expect(_container.read(listPickerProvider).weights, [5, 1, 1]);

    // The saved order is left alone.
    final saved = await _container.read(savedListsProvider.future);
    expect(saved.map((list) => list.name), ['Dinner', 'Films']);
  });

  testWidgets('a named list emptied by hand keeps its name', (tester) async {
    await _pump(tester);
    final picker = _container.read(listPickerProvider.notifier);
    picker.addItem('Pizza');
    await tester.pumpAndSettle();
    await _saveAs(tester, 'Dinner');
    picker.removeItem(0);
    await tester.pumpAndSettle();
    picker.addItem('Tacos');
    await tester.pumpAndSettle();
    final saved = await _container.read(savedListsProvider.future);
    expect(saved.single.name, 'Dinner');
    expect(saved.single.items, ['Tacos']);
  });

  testWidgets('switching from an unsaved list still asks', (tester) async {
    await _pump(
      tester,
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Films","items":["Alien"],"weights":[1]}]',
      },
    );
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    await _tap(tester, 'list-tab-Films');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_items, ['Pizza', 'Sushi']);
  });

  testWidgets('changes that cannot be saved are not dropped silently', (
    tester,
  ) async {
    await _pump(
      tester,
      notifier: _ReadOnlySavedLists(),
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Dinner","items":["Pizza"],"weights":[1]},'
            '{"name":"Films","items":["Alien"],"weights":[1]}]',
      },
    );
    await _tap(tester, 'list-tab-Dinner');
    _container.read(listPickerProvider.notifier).addItem('Tacos');
    await tester.pumpAndSettle();
    expect(find.text('The list could not be saved.'), findsOneWidget);

    await _tap(tester, 'list-tab-Films');
    expect(find.text('Discard current options?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Tapping the list's own tab goes back to what was saved.
    await _tap(tester, 'list-tab-Dinner');
    await _tap(tester, 'list-confirm');
    expect(_items, ['Pizza']);
  });

  testWidgets('a pasted title starts a new saved list', (tester) async {
    await _pump(
      tester,
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Dinner?","items":["Alien"],"weights":[1]}]',
      },
    );
    await _tap(tester, 'list-tab-Dinner?');
    _clipboard = 'Dinner?\nPizza, large\nSushi\nsushi';
    await _tap(tester, 'list-action-paste');

    expect(_items, ['Pizza, large', 'Sushi']);
    expect(_container.read(listPickerProvider).name, 'Dinner? (2)');
    expect(find.byKey(const Key('list-tab-Dinner? (2)')), findsOneWidget);
    final saved = await _container.read(savedListsProvider.future);
    expect(saved.map((list) => list.name), ['Dinner? (2)', 'Dinner?']);
    expect(saved.last.items, ['Alien']);
  });

  testWidgets('several lists can be pasted at once', (tester) async {
    await _pump(tester);
    _clipboard =
        'Dinner?\nPizza\nSushi\n\nFilm?\nAlien\nHeat\n\n'
        'Dinner?\nTacos\nSoup';
    await _tap(tester, 'list-action-paste');

    expect(find.text('3 lists saved.'), findsOneWidget);
    expect(_items, ['Pizza', 'Sushi']);
    final tabs = await _container.read(recentListsProvider.future);
    expect(tabs.map((tab) => tab.name), ['Dinner?', 'Film?', 'Dinner? (2)']);
    await _tap(tester, 'list-tab-Film?');
    expect(_items, ['Alien', 'Heat']);
  });

  testWidgets('a title pasted into the field works too', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField), '# Films\nAlien\nHeat');
    await tester.pumpAndSettle();
    expect(_items, ['Alien', 'Heat']);
    expect(_container.read(listPickerProvider).name, 'Films');
  });

  testWidgets('a pasted title asks before replacing unsaved options', (
    tester,
  ) async {
    await _pump(tester);
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    _clipboard = 'Films:\nAlien\nHeat';
    await _tap(tester, 'list-action-paste');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_items, ['Pizza', 'Sushi']);
    expect(await _container.read(savedListsProvider.future), isEmpty);

    // Agreeing once is enough.
    await _tap(tester, 'list-action-paste');
    await _tap(tester, 'list-confirm');
    expect(find.text('Discard current options?'), findsNothing);
    expect(_items, ['Alien', 'Heat']);
  });

  testWidgets('adding pasted lists twice in a row saves them once', (
    tester,
  ) async {
    final notifier = _SlowNewLists();
    await _pump(tester, notifier: notifier);
    await tester.enterText(find.byType(TextField), '# Films\nAlien\nHeat');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(notifier.saves, 1);

    notifier.written.complete();
    await tester.pumpAndSettle();
    expect(_items, ['Alien', 'Heat']);
    expect(await _container.read(savedListsProvider.future), hasLength(1));

    // Later lists are not blocked.
    await tester.enterText(find.byType(TextField), '# Food\nPizza\nSushi');
    await tester.pumpAndSettle();
    expect(_items, ['Pizza', 'Sushi']);
  });

  testWidgets('cancelling keeps lists pasted into the field', (tester) async {
    await _pump(tester);
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    const text = '# Films\nAlien\nHeat';
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, text);
  });

  testWidgets('copies one list with its title, or all of them', (tester) async {
    await _pump(
      tester,
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Dinner?","items":["Pizza","Sushi"],"weights":[1,4]},'
            '{"name":"Emptied","items":[],"weights":[]},'
            '{"name":"Films","items":["Alien"],"weights":[1]}]',
      },
    );
    await _tap(tester, 'list-tab-Dinner?');
    await _tap(tester, 'list-action-copy');
    expect(_clipboard, '# Dinner?\nPizza\nSushi');

    await _tap(tester, 'list-action-open');
    await _tap(tester, 'list-copy-all');
    expect(_clipboard, '# Dinner?\nPizza\nSushi\n\n# Films\nAlien');
    expect(find.text('2 lists copied.'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_rounded), findsNothing);
  });

  testWidgets('an empty list explains pasting, in both modes', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    await tester.ensureVisible(find.byKey(const Key('list-help-prompt')));
    await _tap(tester, 'list-help-prompt');
    expect(_clipboard, listAiPrompt);
    // Let the confirmation leave the bottom of the screen.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Wheel'));
    await tester.tap(find.text('Wheel'));
    await tester.pumpAndSettle();
    _clipboard = 'Dinner?\nPizza\nSushi';
    await tester.ensureVisible(find.byKey(const Key('list-help-paste')));
    await tester.pumpAndSettle();
    await _tap(tester, 'list-help-paste');
    expect(_items, ['Pizza', 'Sushi']);
    expect(find.byKey(const Key('list-help-paste')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('New leaves the open list saved', (tester) async {
    await _pump(tester);
    final picker = _container.read(listPickerProvider.notifier);
    picker.addItem('Pizza');
    await tester.pumpAndSettle();
    await _saveAs(tester, 'Dinner');
    picker.removeItem(0);
    await tester.pumpAndSettle();
    // Even an emptied list can be left for a new one.
    await _tap(tester, 'list-action-new');
    expect(_container.read(listPickerProvider).name, isNull);
    expect(find.byKey(const Key('list-tab-Dinner')), findsOneWidget);
  });

  testWidgets('deleting the open list removes its tab and its name', (
    tester,
  ) async {
    await _pump(tester);
    final picker = _container.read(listPickerProvider.notifier);
    picker.addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    await _saveAs(tester, 'Dinner');
    await _tap(tester, 'list-action-open');
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await _tap(tester, 'list-confirm');

    expect(find.byKey(const Key('list-tab-Dinner')), findsNothing);
    expect(await _container.read(recentListsProvider.future), isEmpty);
    expect(_container.read(listPickerProvider).name, isNull);
    picker.addItem('Tacos');
    await tester.pumpAndSettle();
    expect(await _container.read(savedListsProvider.future), isEmpty);
  });

  testWidgets('saving with unreadable storage fails before asking a name', (
    tester,
  ) async {
    await _pump(tester, stored: {SavedListsNotifier.storageKey: 42});
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    await _tap(tester, 'list-action-save');
    expect(find.text('The list could not be saved.'), findsOneWidget);
    expect(find.byKey(const Key('list-name-field')), findsNothing);
  });

  testWidgets('deleting a saved list asks first', (tester) async {
    await _pump(tester);
    _container.read(listPickerProvider.notifier).addItem('Pizza, Sushi');
    await tester.pumpAndSettle();
    await _saveAs(tester, 'Dinner');

    await _tap(tester, 'list-action-open');
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await _tap(tester, 'list-confirm');
    expect(
      find.text('No saved lists yet. Add some options, then tap Save.'),
      findsOneWidget,
    );
  });

  testWidgets('a removed option can be put back with its weight', (
    tester,
  ) async {
    await _pump(
      tester,
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Dinner","items":["Pizza","Sushi"],"weights":[3,1]}]',
      },
    );
    await _tap(tester, 'list-tab-Dinner');
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    expect(_items, ['Sushi']);
    expect(find.text('“Pizza” removed.'), findsOneWidget);

    await _tap(tester, 'snack-bar-action');
    expect(_items, ['Pizza', 'Sushi']);
    expect(find.text('“Pizza” removed.'), findsNothing);
    // The saved list follows.
    final saved = await _container.read(savedListsProvider.future);
    expect(saved.single.items, ['Pizza', 'Sushi']);
    expect(saved.single.weights, [3, 1]);
  });

  testWidgets('pasted options can be taken out again', (tester) async {
    await _pump(tester);
    _container.read(listPickerProvider.notifier).addItem('Pizza');
    _clipboard = 'Pizza\nSushi\nTacos';
    await _tap(tester, 'list-action-paste');
    expect(_items, ['Pizza', 'Sushi', 'Tacos']);
    await _tap(tester, 'snack-bar-action');
    expect(_items, ['Pizza']);
  });

  testWidgets('undo covers only the last edit', (tester) async {
    await _pump(tester);
    _clipboard = 'Pizza\nSushi';
    await _tap(tester, 'list-action-paste');
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    await _tap(tester, 'snack-bar-action');
    expect(_items, ['Pizza', 'Sushi']);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    _container.read(listPickerProvider.notifier).setWeight(0, 5);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('snack-bar-action')), findsNothing);
  });

  testWidgets('a deleted list can be put back in its place', (tester) async {
    await _pump(
      tester,
      stored: {
        SavedListsNotifier.storageKey:
            '[{"name":"Dinner","items":["Pizza"],"weights":[2]},'
            '{"name":"Films","items":["Alien"],"weights":[1]}]',
      },
    );
    await _tap(tester, 'list-tab-Dinner');
    await _tap(tester, 'list-action-open');
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await _tap(tester, 'list-confirm');
    expect(_container.read(listPickerProvider).name, isNull);

    // Still on offer after the sheet is closed.
    await tester.tapAt(const Offset(180, 200));
    await tester.pumpAndSettle();
    await _tap(tester, 'snack-bar-action');
    final saved = await _container.read(savedListsProvider.future);
    expect([for (final list in saved) list.name], ['Dinner', 'Films']);
    expect(saved.first.weights, [2]);
    expect(_container.read(listPickerProvider).name, 'Dinner');
    expect(find.byKey(const Key('list-tab-Dinner')), findsOneWidget);
  });
}
