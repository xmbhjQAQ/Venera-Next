import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_details/chapters.dart';
import 'package:venera_next/features/comic_details/chapter_read_edit.dart';
import 'package:venera_next/features/comic_source/models.dart';
import 'package:venera_next/features/history/history_model.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';

void main() {
  for (final reverse in [false, true]) {
    testWidgets(
      'normal chapter read marks follow original indices; reverse=$reverse',
      (tester) async {
        final previous = appdata.settings['reverseChapterOrder'];
        appdata.settings['reverseChapterOrder'] = reverse;
        addTearDown(() => appdata.settings['reverseChapterOrder'] = previous);
        final history = History(
          type: const ComicType(17),
          time: DateTime(2026),
          title: 'Book',
          subtitle: '',
          cover: '',
          ep: 2,
          page: 1,
          id: 'book',
          readEpisode: {'2'},
          maxPage: null,
          readDurationMs: 0,
        );
        final selected = <int>[];
        final theme = ThemeData();
        Future<void> show(History? value) => tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  ComicChaptersView(
                    chapters: const ComicChapters({
                      'first-id': 'First chapter',
                      'other-id': 'Second chapter',
                    }),
                    history: value,
                    readChapter: selected.add,
                  ),
                ],
              ),
            ),
          ),
        );
        Color? color(String label) =>
            tester.widget<Text>(find.text(label)).style?.color;
        await show(history);
        expect(color('First chapter'), isNull);
        expect(color('Second chapter'), theme.colorScheme.outline);
        await tester.tap(find.text('Second chapter'));
        expect(selected, [2]);
        await show(null);
        expect(color('Second chapter'), isNull);
        await show(history.copy()..readEpisode = {'1'});
        expect(color('First chapter'), theme.colorScheme.outline);
        expect(color('Second chapter'), isNull);
      },
    );
  }

  for (final reverse in [false, true]) {
    for (final grouped in [false, true]) {
      testWidgets(
        'chapter menu uses global indices; reverse=$reverse grouped=$grouped',
        (tester) async {
          final previous = appdata.settings['reverseChapterOrder'];
          appdata.settings['reverseChapterOrder'] = reverse;
          addTearDown(() => appdata.settings['reverseChapterOrder'] = previous);
          final marks = <(int, ChapterReadAction)>[];
          final reads = <int>[];
          final history = History(
            type: const ComicType(17),
            time: DateTime(2026),
            title: 'Book',
            subtitle: '',
            cover: '',
            ep: 2,
            page: 1,
            id: 'book',
            readEpisode: grouped ? {'2-1'} : {'2'},
            maxPage: null,
            readDurationMs: 0,
            group: grouped ? 2 : 1,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    ComicChaptersView(
                      chapters: grouped
                          ? const ComicChapters.grouped({
                              'Group A': {'a': 'First chapter'},
                              'Group B': {
                                'b': 'Second chapter',
                                'c': 'Third chapter',
                              },
                            })
                          : const ComicChapters({
                              'a': 'First chapter',
                              'b': 'Second chapter',
                              'c': 'Third chapter',
                            }),
                      history: history,
                      readChapter: reads.add,
                      onMarkChapter: (chapter, action) =>
                          marks.add((chapter, action)),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.tap(find.text('Second chapter'));
          expect(reads, [2]);
          await tester.longPress(find.text('Second chapter'));
          await tester.pumpAndSettle();
          expect(find.text('Mark chapter as unread'), findsOneWidget);
          expect(find.text('Mark as read up to this chapter'), findsOneWidget);
          await tester.tap(find.text('Mark chapter as unread'));
          await tester.pumpAndSettle();
          expect(marks, [(2, ChapterReadAction.markUnread)]);

          final gesture = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
          await gesture.addPointer(
            location: tester.getCenter(find.text('Third chapter')),
          );
          await gesture.down(tester.getCenter(find.text('Third chapter')));
          await gesture.up();
          await tester.pumpAndSettle();
          expect(find.text('Mark chapter as read'), findsOneWidget);
          await tester.tap(find.text('Mark as read up to this chapter'));
          await tester.pumpAndSettle();
          expect(marks.last, (3, ChapterReadAction.markThrough));
          for (final (label, action) in [
            (
              'Mark as unread up to this chapter',
              ChapterReadAction.unreadThrough,
            ),
            ('Mark as unread from this chapter', ChapterReadAction.unreadFrom),
          ]) {
            await tester.longPress(find.text('Second chapter'));
            await tester.pumpAndSettle();
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(marks.last, (2, action));
          }
          expect(reads, [2]);
        },
      );
    }
  }

  testWidgets('chapter menu is disabled without a callback', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              ComicChaptersView(
                chapters: const ComicChapters({'a': 'First chapter'}),
                readChapter: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.longPress(find.text('First chapter'));
    await tester.pumpAndSettle();
    expect(find.text('Mark chapter as read'), findsNothing);
  });
}
