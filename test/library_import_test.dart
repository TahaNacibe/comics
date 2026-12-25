import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_comics/core/keys.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/chapter_reading_progress.dart';
import 'package:luna_comics/core/models/downloaded_entry_image.dart';
import 'package:luna_comics/core/models/internet_image_candidate.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/image_searcher.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/services/progress_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

base class _MemoryPlatformFile extends PlatformFile {
  _MemoryPlatformFile(this.name, this._bytes);

  @override
  final String name;

  final Uint8List _bytes;

  @override
  Uri get uri => Uri.dataFromBytes(_bytes);

  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<int?> length() async => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

List<int> _encodeCbz(Map<String, List<int>> pages) {
  final archive = Archive();
  for (final page in pages.entries) {
    archive.add(ArchiveFile.bytes(page.key, page.value));
  }
  return ZipEncoder().encode(archive);
}

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('luna-library-');
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('compresses image folders into named CBZ chapters', () async {
    final archive = Archive()
      ..add(ArchiveFile.bytes('folder1/folder2/Chapter 7/001.PNG', [1, 2, 3]))
      ..add(ArchiveFile.bytes('folder1/folder2/Chapter 7/002.jpg', [4, 5, 6]))
      ..add(ArchiveFile.bytes('folder1/folder2/Chapter 8/001.png', [7, 8, 9]));

    final entry = await extractArchiveToLibrary(
      archive,
      temporaryDirectory.path,
      'My Comic.cbz',
    );

    expect(entry.title, 'My Comic');
    expect(entry.chapters, hasLength(2));
    final chapterSeven = entry.chapters.singleWhere(
      (chapter) => chapter.path.endsWith('Chapter 7.cbz'),
    );
    expect(chapterSeven.pagesCount, 2);
    expect(chapterSeven.coverPath, chapterSeven.path);
    expect(await File(chapterSeven.path).exists(), isTrue);
    expect(
      await File('${entry.path}${Platform.pathSeparator}001.PNG').exists(),
      isFalse,
    );

    final firstPage = await readChapterPageBytes(chapterSeven, 0);
    expect(firstPage.success, isTrue);
    expect(firstPage.paylaod, [1, 2, 3]);

    final restored = LiberaryEntry.fromJson(entry.toJson());
    expect(
      restored.chapters
          .singleWhere((chapter) => chapter.path == chapterSeven.path)
          .pagesCount,
      2,
    );
  });

  test('uses the entry title for pages stored at the archive root', () async {
    final archive = Archive()..add(ArchiveFile.bytes('001.png', [1]));

    final entry = await extractArchiveToLibrary(
      archive,
      temporaryDirectory.path,
      'Root Comic.zip',
    );

    expect(entry.chapters.single.path, endsWith('Root Comic.cbz'));
  });

  test('rejects paths that escape the extracted library folder', () async {
    final archive = Archive()
      ..add(ArchiveFile.bytes('../outside.png', [1, 2, 3]));

    await expectLater(
      extractArchiveToLibrary(archive, temporaryDirectory.path, 'Unsafe entry'),
      throwsA(isA<FormatException>()),
    );

    expect(temporaryDirectory.listSync(), isEmpty);
  });

  test('uses a unique folder when an entry title already exists', () async {
    final archive = Archive()..add(ArchiveFile.bytes('001.png', [1]));

    final first = await extractArchiveToLibrary(
      archive,
      temporaryDirectory.path,
      'Same title.zip',
    );
    final second = await extractArchiveToLibrary(
      archive,
      temporaryDirectory.path,
      'Same title.zip',
    );

    expect(first.path, isNot(second.path));
    expect(second.path, endsWith('Same title (2)'));
  });

  test('emits streamed page progress and saves the imported index', () async {
    SharedPreferences.setMockInitialValues({
      storagePath: temporaryDirectory.path,
    });
    final zipBytes = ZipEncoder().encode(
      Archive()
        ..add(ArchiveFile.bytes('Chapter 1/001.png', [1]))
        ..add(ArchiveFile.bytes('Chapter 1/002.png', [2]))
        ..add(ArchiveFile.bytes('Chapter 2/001.jpg', [3])),
    );
    final operation = startLibraryImport(
      _MemoryPlatformFile('Streamed.zip', Uint8List.fromList(zipBytes)),
    );
    final progressFuture = operation.progress.toList();

    final result = await operation.result;
    final progress = await progressFuture;

    expect(result.success, isTrue);
    expect(progress.first.stage, 'DECODING ARCHIVE');
    expect(progress.any((event) => event.stage == 'PROCESSING PAGES'), isTrue);
    expect(progress.last.stage, 'COMPLETE');
    expect(progress.last.completedPages, 3);
    expect(progress.last.totalPages, 3);
    expect(progress.last.fraction, 1);
    expect((await loadLibraryEntries()).success, isTrue);
  });

  test(
    'refresh rebuilds and persists indexes from CBZ chapter files only',
    () async {
      final entryDirectory = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}Comic',
      );
      final chaptersDirectory = Directory(
        '${entryDirectory.path}${Platform.pathSeparator}chapters',
      );
      await chaptersDirectory.create(recursive: true);
      final firstCbz = File(
        '${chaptersDirectory.path}${Platform.pathSeparator}Chapter 1.cbz',
      );
      final secondCbz = File(
        '${chaptersDirectory.path}${Platform.pathSeparator}Chapter 2.cbz',
      );
      await firstCbz.writeAsBytes(
        _encodeCbz({
          '001.png': [1],
          '002.png': [2],
        }),
      );
      await secondCbz.writeAsBytes(
        _encodeCbz({
          '001.jpg': [3],
        }),
      );
      await File(
        '${entryDirectory.path}${Platform.pathSeparator}ignored.luc',
      ).writeAsBytes([4]);

      SharedPreferences.setMockInitialValues({
        storagePath: temporaryDirectory.path,
      });
      final result = await refreshLibrary();

      expect(result.success, isTrue);
      final entries = result.paylaod as List<LiberaryEntry>;
      expect(entries, hasLength(1));
      expect(entries.single.title, 'Comic');
      expect(entries.single.chapters, hasLength(2));
      expect(entries.single.chapters.first.pagesCount, 2);

      final stored = await loadLibraryEntries();
      expect(stored.success, isTrue);
      expect(
        (stored.paylaod as List<LiberaryEntry>).single.chapters,
        hasLength(2),
      );
    },
  );

  test('deleting an entry removes its CBZ files and stored index', () async {
    final entryDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}Comic',
    );
    final chaptersDirectory = Directory(
      '${entryDirectory.path}${Platform.pathSeparator}chapters',
    );
    await chaptersDirectory.create(recursive: true);
    final cbzFile = File(
      '${chaptersDirectory.path}${Platform.pathSeparator}Chapter.cbz',
    );
    await cbzFile.writeAsBytes(
      _encodeCbz({
        '001.png': [1],
      }),
    );
    final entry = LiberaryEntry(
      path: entryDirectory.path,
      coverPath: cbzFile.path,
      title: 'Comic',
      chapters: [
        Chapter(path: cbzFile.path, coverPath: cbzFile.path, pagesCount: 1),
      ],
    );
    SharedPreferences.setMockInitialValues({
      storagePath: temporaryDirectory.path,
      entriesRecord: jsonEncode([entry.toJson()]),
    });
    await markChapterOpened(entry, entry.chapters.single);

    final result = await deleteLibraryEntry(entry);

    expect(result.success, isTrue);
    expect(await entryDirectory.exists(), isFalse);
    expect((await loadLibraryEntries()).paylaod, isEmpty);
    expect((await loadReadingProgress()).paylaod, isEmpty);
  });

  test(
    'deleting a chapter removes only its CBZ and updates the index',
    () async {
      final entryDirectory = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}Comic',
      );
      final chaptersDirectory = Directory(
        '${entryDirectory.path}${Platform.pathSeparator}chapters',
      );
      await chaptersDirectory.create(recursive: true);
      final firstCbz = File(
        '${chaptersDirectory.path}${Platform.pathSeparator}Chapter 1.cbz',
      );
      final secondCbz = File(
        '${chaptersDirectory.path}${Platform.pathSeparator}Chapter 2.cbz',
      );
      await firstCbz.writeAsBytes(
        _encodeCbz({
          '001.png': [1],
        }),
      );
      await secondCbz.writeAsBytes(
        _encodeCbz({
          '001.png': [2],
        }),
      );
      final firstChapter = Chapter(
        path: firstCbz.path,
        coverPath: firstCbz.path,
        pagesCount: 1,
      );
      final secondChapter = Chapter(
        path: secondCbz.path,
        coverPath: secondCbz.path,
        pagesCount: 1,
      );
      final entry = LiberaryEntry(
        path: entryDirectory.path,
        coverPath: firstCbz.path,
        title: 'Comic',
        chapters: [firstChapter, secondChapter],
      );
      SharedPreferences.setMockInitialValues({
        storagePath: temporaryDirectory.path,
        entriesRecord: jsonEncode([entry.toJson()]),
      });
      await markChapterOpened(entry, firstChapter);
      await markChapterOpened(entry, secondChapter);

      final result = await deleteLibraryChapter(entry, firstChapter);

      expect(result.success, isTrue);
      expect(await firstCbz.exists(), isFalse);
      expect(await secondCbz.exists(), isTrue);
      final updated =
          (await loadLibraryEntries()).paylaod as List<LiberaryEntry>;
      expect(updated.single.chapters.single.path, secondCbz.path);
      expect(updated.single.coverPath, secondCbz.path);
      expect(
        (await getChapterProgress(entry.path, firstChapter.path)).paylaod,
        isNull,
      );
      expect(
        (await getChapterProgress(entry.path, secondChapter.path)).paylaod,
        isA<ChapterReadingProgress>(),
      );
    },
  );

  test('saves and restores the most recently read chapter page', () async {
    SharedPreferences.setMockInitialValues({});
    final chapter = Chapter(
      path: 'library/Comic/chapters/Chapter 1.cbz',
      coverPath: 'library/Comic/chapters/Chapter 1.cbz',
      pagesCount: 8,
    );
    final entry = LiberaryEntry(
      path: 'library/Comic',
      coverPath: chapter.coverPath,
      title: 'Comic',
      chapters: [chapter],
    );

    expect((await markChapterOpened(entry, chapter)).success, isTrue);
    expect((await saveChapterPosition(entry, chapter, 5)).success, isTrue);
    final restored = await getChapterProgress(entry.path, chapter.path);
    expect(restored.success, isTrue);
    final progress = restored.paylaod as ChapterReadingProgress;
    expect(progress.pageIndex, 5);
    expect(progress.pagesCount, 8);
    expect(progress.openedCount, 1);
    expect(progress.completed, isFalse);

    await markChapterOpened(entry, chapter);
    final reopened =
        (await getChapterProgress(entry.path, chapter.path)).paylaod
            as ChapterReadingProgress;
    expect(reopened.pageIndex, 5);
    expect(reopened.openedCount, 2);

    await markChapterCompleted(entry, chapter);
    final completed =
        (await getChapterProgress(entry.path, chapter.path)).paylaod
            as ChapterReadingProgress;
    expect(completed.pageIndex, 7);
    expect(completed.completed, isTrue);
  });

  test('rejects invalid reading positions without saving them', () async {
    SharedPreferences.setMockInitialValues({});
    final chapter = Chapter(
      path: 'chapter.cbz',
      coverPath: 'chapter.cbz',
      pagesCount: 2,
    );
    final entry = LiberaryEntry(
      path: 'entry',
      coverPath: chapter.coverPath,
      title: 'Comic',
      chapters: [chapter],
    );

    final result = await saveChapterPosition(entry, chapter, 2);

    expect(result.success, isFalse);
    expect((await loadReadingProgress()).paylaod, isEmpty);
  });

  test('rejects an empty Commons query without making a request', () async {
    final result = await searchImagesForEntry('   ');

    expect(result.success, isFalse);
    expect(result.error, 'AN ENTRY TITLE IS REQUIRED TO SEARCH FOR IMAGES.');
  });

  test(
    'lists downloaded entry images with their saved attribution data',
    () async {
      SharedPreferences.setMockInitialValues({
        storagePath: temporaryDirectory.path,
      });
      final entryDirectory = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}Comic',
      );
      final imageDirectory = Directory(
        '${entryDirectory.path}${Platform.pathSeparator}images',
      );
      await imageDirectory.create(recursive: true);
      final imageFile = File(
        '${imageDirectory.path}${Platform.pathSeparator}commons-result.jpg',
      );
      await imageFile.writeAsBytes([1, 2, 3]);
      final candidate = InternetImageCandidate(
        title: 'File:Cover.jpg',
        thumbnailUrl: 'https://upload.wikimedia.org/example-thumb.jpg',
        originalUrl: 'https://upload.wikimedia.org/example.jpg',
        pageUrl: 'https://commons.wikimedia.org/wiki/File:Cover.jpg',
        mimeType: 'image/jpeg',
        author: 'Artist',
        license: 'CC BY-SA',
        licenseUrl: 'https://creativecommons.org/licenses/by-sa/4.0/',
      );
      final downloaded = DownloadedEntryImage(
        filePath: imageFile.path,
        candidate: candidate,
        downloadedAt: DateTime.utc(2026, 12, 25),
      );
      await File(
        '${imageFile.path}.json',
      ).writeAsString(jsonEncode(downloaded.toJson()));
      final entry = LiberaryEntry(
        path: entryDirectory.path,
        coverPath: '',
        title: 'Comic',
        chapters: const [],
      );

      final result = await listDownloadedEntryImages(entry);

      expect(result.success, isTrue);
      final images = result.paylaod as List<DownloadedEntryImage>;
      expect(images, hasLength(1));
      expect(images.single.filePath, imageFile.path);
      expect(images.single.candidate.license, 'CC BY-SA');
    },
  );
}
