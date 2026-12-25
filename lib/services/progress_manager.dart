import 'dart:convert';

import 'package:luna_comics/core/keys.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/chapter_reading_progress.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/services/storage_manager.dart';

/// Loads and updates the saved resume point for every opened chapter.
Future<ResponseBlock> loadReadingProgress() async {
  final stored = await readFromStorage(readingProgressRecord);
  if (!stored.success) {
    return stored;
  }

  final value = stored.paylaod as String?;
  if (value == null || value.isEmpty) {
    return ResponseBlock(
      success: true,
      message: 'NO READING PROGRESS HAS BEEN SAVED.',
      paylaod: <ChapterReadingProgress>[],
    );
  }

  try {
    final decoded = jsonDecode(value);
    if (decoded is! List) {
      throw const FormatException('SAVED READING PROGRESS MUST BE A LIST.');
    }
    final records = decoded
        .map(
          (item) =>
              ChapterReadingProgress.fromJson(item as Map<String, dynamic>),
        )
        .toList(growable: false);
    return ResponseBlock(
      success: true,
      message: 'READING PROGRESS LOADED.',
      paylaod: records,
    );
  } catch (error) {
    return ResponseBlock(
      success: false,
      error: 'SAVED READING PROGRESS IS INVALID.',
      paylaod: error,
    );
  }
}

/// Records that a chapter was opened without resetting its saved page.
Future<ResponseBlock> markChapterOpened(
  LiberaryEntry entry,
  Chapter chapter,
) async {
  final recordsResult = await loadReadingProgress();
  if (!recordsResult.success) {
    return recordsResult;
  }

  final records = recordsResult.paylaod as List<ChapterReadingProgress>;
  final now = DateTime.now();
  final previous = _findProgress(records, entry.path, chapter.path);
  final updated = ChapterReadingProgress(
    entryPath: entry.path,
    chapterPath: chapter.path,
    pageIndex: previous?.pageIndex ?? 0,
    pagesCount: chapter.pagesCount,
    openedCount: (previous?.openedCount ?? 0) + 1,
    lastOpenedAt: now,
    lastReadAt: previous?.lastReadAt ?? now,
    completed: previous?.completed ?? false,
  );
  return _saveProgress(_replaceProgress(records, updated), updated);
}

/// Saves a zero-based page index so the reader can resume on the same page.
Future<ResponseBlock> saveChapterPosition(
  LiberaryEntry entry,
  Chapter chapter,
  int pageIndex,
) async {
  if (pageIndex < 0 || pageIndex >= chapter.pagesCount) {
    return ResponseBlock(
      success: false,
      error: 'THE PAGE INDEX IS OUT OF RANGE.',
    );
  }

  final recordsResult = await loadReadingProgress();
  if (!recordsResult.success) {
    return recordsResult;
  }

  final records = recordsResult.paylaod as List<ChapterReadingProgress>;
  final now = DateTime.now();
  final previous = _findProgress(records, entry.path, chapter.path);
  final updated = ChapterReadingProgress(
    entryPath: entry.path,
    chapterPath: chapter.path,
    pageIndex: pageIndex,
    pagesCount: chapter.pagesCount,
    openedCount: previous?.openedCount ?? 0,
    lastOpenedAt: previous?.lastOpenedAt ?? now,
    lastReadAt: now,
    completed: false,
  );
  return _saveProgress(_replaceProgress(records, updated), updated);
}

/// Marks a chapter complete while keeping its final page as the resume point.
Future<ResponseBlock> markChapterCompleted(
  LiberaryEntry entry,
  Chapter chapter,
) async {
  if (chapter.pagesCount <= 0) {
    return ResponseBlock(
      success: false,
      error: 'A CHAPTER WITH NO PAGES CANNOT BE COMPLETED.',
    );
  }

  final recordsResult = await loadReadingProgress();
  if (!recordsResult.success) {
    return recordsResult;
  }

  final records = recordsResult.paylaod as List<ChapterReadingProgress>;
  final now = DateTime.now();
  final previous = _findProgress(records, entry.path, chapter.path);
  final updated = ChapterReadingProgress(
    entryPath: entry.path,
    chapterPath: chapter.path,
    pageIndex: chapter.pagesCount - 1,
    pagesCount: chapter.pagesCount,
    openedCount: previous?.openedCount ?? 0,
    lastOpenedAt: previous?.lastOpenedAt ?? now,
    lastReadAt: now,
    completed: true,
  );
  return _saveProgress(_replaceProgress(records, updated), updated);
}

/// Returns the saved position for an entry/chapter pair, if one exists.
Future<ResponseBlock> getChapterProgress(
  String entryPath,
  String chapterPath,
) async {
  final result = await loadReadingProgress();
  if (!result.success) {
    return result;
  }

  final records = result.paylaod as List<ChapterReadingProgress>;
  final progress = _findProgress(records, entryPath, chapterPath);
  return ResponseBlock(
    success: true,
    message: progress == null
        ? 'NO READING POSITION IS SAVED FOR THIS CHAPTER.'
        : 'CHAPTER READING POSITION LOADED.',
    paylaod: progress,
  );
}

/// Removes resume data after its chapter or entry is deleted.
Future<ResponseBlock> removeChapterReadingProgress(
  String entryPath,
  String chapterPath,
) async {
  final result = await loadReadingProgress();
  if (!result.success) {
    return result;
  }

  final records = result.paylaod as List<ChapterReadingProgress>;
  final updated = records
      .where(
        (record) =>
            record.entryPath != entryPath || record.chapterPath != chapterPath,
      )
      .toList(growable: false);
  return _saveProgressList(updated);
}

/// Removes all resume data for an entry that is deleted from the library.
Future<ResponseBlock> removeEntryReadingProgress(String entryPath) async {
  final result = await loadReadingProgress();
  if (!result.success) {
    return result;
  }

  final records = result.paylaod as List<ChapterReadingProgress>;
  final updated = records
      .where((record) => record.entryPath != entryPath)
      .toList(growable: false);
  return _saveProgressList(updated);
}

ChapterReadingProgress? _findProgress(
  List<ChapterReadingProgress> records,
  String entryPath,
  String chapterPath,
) {
  for (final record in records) {
    if (record.entryPath == entryPath && record.chapterPath == chapterPath) {
      return record;
    }
  }
  return null;
}

List<ChapterReadingProgress> _replaceProgress(
  List<ChapterReadingProgress> records,
  ChapterReadingProgress updated,
) => [
  for (final record in records)
    if (record.entryPath != updated.entryPath ||
        record.chapterPath != updated.chapterPath)
      record,
  updated,
];

Future<ResponseBlock> _saveProgress(
  List<ChapterReadingProgress> records,
  ChapterReadingProgress updated,
) async {
  final result = await _saveProgressList(records);
  if (!result.success) {
    return result;
  }
  return ResponseBlock(
    success: true,
    message: 'CHAPTER READING PROGRESS SAVED.',
    paylaod: updated,
  );
}

Future<ResponseBlock> _saveProgressList(List<ChapterReadingProgress> records) =>
    saveToStorage(
      readingProgressRecord,
      jsonEncode(records.map((record) => record.toJson()).toList()),
    );
