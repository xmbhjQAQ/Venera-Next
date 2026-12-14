import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_details/chapter_read_edit.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/history/history_model.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/history_contract.dart';

class _Comic with HistoryMixin {
  @override
  String get id => 'model';
  @override
  String get title => 'Title';
  @override
  String? get subTitle => null;
  @override
  String get cover => '';
  @override
  ComicType get historyType => ComicType.local;
}

void main() {
  const chapters = ComicChapters.grouped({
    'First': {'z': 'One', 'a': 'Two', 'x': 'Three'},
    'Second': {'b': 'Four', 'c': 'Five'},
  });
  final comic = _Comic();
  late Directory directory;
  late HistoryManager manager;
  late Object? retention;
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('chapter-read-');
    App.dataPath = directory.path;
    App.cachePath = directory.path;
    retention = appdata.settings['historyRetentionDays'];
    appdata.settings['historyRetentionDays'] = 0;
    manager = HistoryManager.create();
    await manager.init();
  });
  tearDown(() async {
    await manager.waitForAsyncWrites();
    manager.close();
    manager.dispose();
    appdata.settings['historyRetentionDays'] = retention;
    directory.deleteSync(recursive: true);
  });
  Future<ChapterReadEditResult> edit(int chapter, ChapterReadAction action) =>
      editChapterRead(
        manager: manager,
        comic: comic,
        chapters: chapters,
        chapter: chapter,
        action: action,
        id: 'actual',
      );
  History? getHistory() => manager.find('actual', ComicType.local);
  Future<void> seed({
    int ep = 2,
    int? group = 1,
    int page = 7,
    Set<String> read = const {'1', '1-2', '2-2'},
  }) async {
    await manager.addHistory(
      History.fromModel(
        model: comic,
        ep: ep,
        page: page,
        group: group,
        readChapters: Set.of(read),
      )..id = 'actual',
    );
  }

  test(
    'single unread removes both old and group keys without changing progress',
    () async {
      await seed(read: {'2', '1-2', '2-2'});
      final result = await edit(2, ChapterReadAction.markUnread);
      expect(result.changedCount, 1);
      expect(getHistory()!.readEpisode, {'2-2'});
      expect(
        (getHistory()!.group, getHistory()!.ep, getHistory()!.page),
        (1, 2, 7),
      );
      expect(await result.undo!(), isTrue);
      expect(getHistory()!.readEpisode, {'2', '1-2', '2-2'});
    },
  );
  for (final (action, remaining) in [
    (ChapterReadAction.unreadThrough, {'1-3', '2-1'}),
    (ChapterReadAction.unreadFrom, {'1', '2-1'}),
  ]) {
    test('$action includes anchor, keeps progress and supports undo', () async {
      expect((await edit(2, action)).undo, isNull);
      expect(getHistory(), isNull);
      const original = {'1', '2', '1-2', '1-3', '2-1'};
      await seed(read: original);
      final result = await edit(2, action);
      expect(result.changedCount, 2);
      final current = getHistory()!;
      expect(current.readEpisode, remaining);
      expect((current.group, current.ep, current.page), (1, 2, 7));
      expect((await edit(2, action)).changedCount, 0);
      expect(await result.undo!(), isTrue);
      expect(getHistory()!.readEpisode, original);
    });
  }
  test(
    'flat directory ignores obsolete group and advances 113 to 114',
    () async {
      await seed(ep: 3, group: 8, read: {'3', '125'});
      final result = await editChapterRead(
        manager: manager,
        comic: comic,
        id: 'actual',
        chapters: ComicChapters({
          for (var i = 1; i <= 130; i++) '$i': 'Chapter $i',
        }),
        chapter: 113,
        action: ChapterReadAction.markThrough,
      );
      final updated = getHistory()!;
      expect(result.changedCount, 112);
      expect(updated.readEpisode, {for (var i = 1; i <= 113; i++) '$i', '125'});
      expect((updated.group, updated.ep, updated.page), (null, 114, 1));
      expect(await result.undo!(), isTrue);
      expect(getHistory()!.readEpisode, {'3', '125'});
    },
  );

  test(
    'missing previous group cannot block edits in the current group',
    () async {
      await seed(group: 8, read: {'8-2'});
      final result = await edit(2, ChapterReadAction.markThrough);
      expect(result.changedCount, 2);
      expect(getHistory()!.readEpisode, {'1-1', '1-2', '8-2'});
      expect(getHistory()!.group, 8);
    },
  );

  test('through marks current group in insertion order and advances', () async {
    await seed(ep: 1, page: 5);
    final result = await edit(2, ChapterReadAction.markThrough);
    expect(
      result.changedCount,
      0,
    ); // legacy 1 and grouped 1-2 were already read
    expect(
      (getHistory()!.group, getHistory()!.ep, getHistory()!.page),
      (1, 3, 1),
    );
    expect(getHistory()!.readEpisode, {'1', '1-2', '2-2'});
    expect(await result.undo!(), isTrue);
    expect((getHistory()!.ep, getHistory()!.page), (1, 5));
  });
  test('through preserves other groups and later read keys', () async {
    await seed(ep: 2, group: 2);
    final result = await edit(2, ChapterReadAction.markThrough);
    expect(result.changedCount, 0);
    expect(
      (getHistory()!.group, getHistory()!.ep, getHistory()!.page),
      (2, 2, 7),
    );
    expect(getHistory()!.readEpisode, contains('2-2'));
  });
  test(
    'new history through last chapter remains at last and undo deletes it',
    () async {
      final result = await edit(5, ChapterReadAction.markThrough);
      expect(result.changedCount, 2);
      expect(getHistory()!.readEpisode, {'2-1', '2-2'});
      expect(
        (getHistory()!.group, getHistory()!.ep, getHistory()!.page),
        (2, 2, 1),
      );
      expect(await result.undo!(), isTrue);
      expect(getHistory(), isNull);
    },
  );
  test(
    'undo cannot delete an identical record after reopening storage',
    () async {
      final result = await edit(1, ChapterReadAction.markRead);
      manager.close();
      await manager.init();
      expect(await result.undo!(), isFalse);
      expect(getHistory()!.readEpisode, {'1-1'});
    },
  );

  test('undo cannot overwrite later staged reading', () async {
    final result = await edit(1, ChapterReadAction.markRead);
    final reader = manager.openReaderHistory(getHistory()!);
    reader.item.page = 3;
    final save = reader.stageProgress();
    expect(await result.undo!(), isFalse);
    await save();
    expect(getHistory()!.page, 3);
  });

  test('single read starts a new history at the first chapter', () async {
    final result = await edit(5, ChapterReadAction.markRead);
    expect(result.changedCount, 1);
    expect(getHistory()!.readEpisode, {'2-2'});
    expect(
      (getHistory()!.group, getHistory()!.ep, getHistory()!.page),
      (1, 1, 1),
    );
    expect(await result.undo!(), isTrue);
    expect(getHistory(), isNull);
  });

  test('through retains the page at an equal or later position', () async {
    await seed(ep: 3, page: 9, read: {'1-3'});
    final result = await edit(2, ChapterReadAction.markThrough);
    expect(result.changedCount, 2);
    expect(getHistory()!.readEpisode, {'1-1', '1-2', '1-3'});
    expect((getHistory()!.ep, getHistory()!.page), (3, 9));
  });

  test(
    'through interprets an old global progress position in its group',
    () async {
      await seed(ep: 4, group: null, page: 9, read: {'4'});
      final result = await edit(4, ChapterReadAction.markThrough);
      expect(result.changedCount, 0);
      expect(
        (getHistory()!.group, getHistory()!.ep, getHistory()!.page),
        (2, 2, 1),
      );
    },
  );
}
