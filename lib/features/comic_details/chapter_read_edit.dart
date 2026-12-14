import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/history/history_model.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/history_contract.dart';

enum ChapterReadAction {
  markRead,
  markUnread,
  markThrough,
  unreadThrough,
  unreadFrom;

  bool get read => this == markRead || this == markThrough;
  bool get single => this == markRead || this == markUnread;
}

class ChapterReadEditResult {
  const ChapterReadEditResult(this.changedCount, this.undo);

  final int changedCount;

  /// Returns false if the history changed after this edit.
  final Future<bool> Function()? undo;
}

/// Edits one chapter or an inclusive range within its group.
/// [chapter] is the one-based index in the original flattened chapter order.
Future<ChapterReadEditResult> editChapterRead({
  required HistoryManager manager,
  required HistoryMixin comic,
  required ComicChapters chapters,
  required int chapter,
  required ChapterReadAction action,
  String? id,
  ComicType? type,
}) async {
  final position = chapters.positionAt(chapter);
  final historyId = id ?? comic.id;
  final historyType = type ?? comic.historyType;
  final generation = manager.connectionGeneration;
  History? before;
  History? after;
  var changedCount = 0;
  final wrote = await manager.editChapterHistory(historyId, historyType, (
    current,
  ) {
    before = current?.copy();
    if (current == null && !action.read) return null;
    final history =
        current ??
        History.fromModel(
          model: comic,
          ep: chapters.positionAt(1).chapter,
          group: chapters.positionAt(1).group,
          page: 1,
        );
    history.id = historyId;
    history.type = historyType;
    final offset = chapter - position.chapter;
    final start = action.single || action == ChapterReadAction.unreadFrom
        ? chapter
        : offset + 1;
    final end = action == ChapterReadAction.unreadFrom
        ? offset + position.groupLength
        : chapter;
    for (var index = start; index <= end; index++) {
      final group = position.group;
      final relative = index - offset;
      final key = group == null ? '$index' : '$group-$relative';
      final legacy = index.toString();
      final wasRead =
          history.readEpisode.contains(key) ||
          (group != null && history.readEpisode.contains(legacy));
      if (!action.read) {
        if (wasRead) changedCount++;
        history.readEpisode.remove(key);
        if (group != null) history.readEpisode.remove(legacy);
      } else if (!wasRead) {
        history.readEpisode.add(key);
        changedCount++;
      }
    }
    var advance = false;
    var target = position;
    if (action == ChapterReadAction.markThrough) {
      final targetIndex = position.chapter < position.groupLength
          ? chapter + 1
          : chapter;
      target = chapters.positionAt(targetIndex);
      // A saved position in another group remains untouched. Old ungrouped
      // coordinates in a grouped list are flattened indices.
      final sameGroup =
          current == null ||
          !chapters.isGrouped ||
          current.group == position.group ||
          (current.group == null &&
              current.ep >= start &&
              current.ep <= start + position.groupLength - 1);
      // Never resolve a stale group against a changed source directory.
      // Flat directories ignore old group metadata, just like the reader.
      if (sameGroup) {
        final currentIndex =
            (current?.ep ?? 0) + (current?.group == null ? 0 : offset);
        advance = currentIndex < targetIndex;
      }
    }
    if (advance) {
      history.ep = target.chapter;
      history.group = target.group;
      history.page = 1;
      history.maxPage = null;
      history.maxChapter = target.groupLength;
      history.chapterTitle = target.group == null
          ? chapters.allChapters.values.elementAt(target.chapter - 1)
          : chapters
                .getGroupByIndex(target.group! - 1)
                .values
                .elementAt(target.chapter - 1);
      history.groupTitle = target.group == null
          ? null
          : chapters.groups.elementAt(target.group! - 1);
    }
    if (current != null && changedCount == 0 && !advance) return null;
    after = history.copy();
    return history;
  });
  if (!wrote || after == null) return const ChapterReadEditResult(0, null);
  final snapshot = after!;
  Future<bool> undo() async {
    // A restored backup may contain an identical row in a different database.
    if (manager.connectionGeneration != generation) return false;
    if (before == null) {
      return manager.deleteChapterHistoryIf(
        historyId,
        historyType,
        (current) => _sameHistory(current, snapshot),
      );
    }
    return manager.editChapterHistory(historyId, historyType, (current) {
      if (current == null || !_sameHistory(current, snapshot)) return null;
      return before!.copy();
    });
  }

  return ChapterReadEditResult(changedCount, undo);
}

bool _sameHistory(History a, History b) =>
    a.id == b.id &&
    a.type == b.type &&
    a.time.millisecondsSinceEpoch == b.time.millisecondsSinceEpoch &&
    a.title == b.title &&
    a.subtitle == b.subtitle &&
    a.cover == b.cover &&
    a.ep == b.ep &&
    a.page == b.page &&
    a.group == b.group &&
    a.chapterTitle == b.chapterTitle &&
    a.groupTitle == b.groupTitle &&
    a.maxPage == b.maxPage &&
    a.maxChapter == b.maxChapter &&
    a.readDurationMs == b.readDurationMs &&
    a.readEpisode.length == b.readEpisode.length &&
    a.readEpisode.containsAll(b.readEpisode);
