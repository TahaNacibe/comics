import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:luna_comics/core/keys.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/library_import_progress.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/services/library_storage.dart';
import 'package:luna_comics/services/progress_manager.dart';
import 'package:luna_comics/services/storage_manager.dart';
import 'package:luna_comics/services/zip_manager.dart';
import 'package:path/path.dart' as p;

/// Loads the saved library index from local storage.
Future<ResponseBlock> loadLibraryEntries() async {
  final stored = await readFromStorage(entriesRecord);
  if (!stored.success) {
    return stored;
  }

  final value = stored.paylaod as String?;
  if (value == null || value.isEmpty) {
    return ResponseBlock(
      success: true,
      message: 'LIBRARY IS EMPTY.',
      paylaod: <LiberaryEntry>[],
    );
  }

  try {
    final decoded = jsonDecode(value);
    if (decoded is! List) {
      throw const FormatException('STORED LIBRARY DATA MUST BE A LIST.');
    }
    final entries = decoded
        .map((entry) => LiberaryEntry.fromJson(entry as Map<String, dynamic>))
        .toList(growable: false);
    return ResponseBlock(
      success: true,
      message: 'LIBRARY ENTRIES LOADED.',
      paylaod: entries,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: 'STORED LIBRARY DATA IS INVALID.',
      paylaod: e,
    );
  }
}

/// Starts an import and exposes its progress stream and final result.
LibraryImportOperation startLibraryImport(
  PlatformFile? file, {
  Archive? decodedArchive,
}) {
  final controller = StreamController<LibraryImportProgress>.broadcast();
  void emitProgress(
    int completedPages,
    int totalPages,
    String currentChapter,
    String stage,
  ) {
    controller.add(
      LibraryImportProgress(
        completedPages: completedPages,
        totalPages: totalPages,
        currentChapter: currentChapter,
        stage: stage,
      ),
    );
  }

  final result = Future<ResponseBlock>(() async {
    try {
      emitProgress(
        0,
        0,
        '',
        decodedArchive == null ? 'DECODING ARCHIVE' : 'PREPARING IMPORT',
      );
    final decoded = decodedArchive == null
        ? await unzipTargetItem(file)
        : ResponseBlock(success: true, paylaod: decodedArchive);
    if (!decoded.success) {
      emitProgress(0, 0, '', 'FAILED');
      return decoded;
    }
    if (file == null) {
      emitProgress(0, 0, '', 'FAILED');
      return ResponseBlock(
        success: false,
        error: 'THE SUPPLIED FILE OBJECT WAS NULL.',
      );
    }

    final archive = decoded.paylaod as Archive;
    final extracted = await addEntryToApp(
      archive,
      file.name,
      onProgress: (completedPages, totalPages, chapterName) {
        emitProgress(
          completedPages,
          totalPages,
          chapterName,
          'PROCESSING PAGES',
        );
      },
    );
    if (!extracted.success) {
      emitProgress(0, 0, '', 'FAILED');
      return extracted;
    }
    final entry = extracted.paylaod as LiberaryEntry;
    final totalPages = entry.chapters.fold<int>(
      0,
      (count, chapter) => count + chapter.pagesCount,
    );

    final current = await loadLibraryEntries();
    if (!current.success) {
      final failure = await _removeExtractedEntry(entry, current);
      emitProgress(totalPages, totalPages, '', 'FAILED');
      return failure;
    }

    emitProgress(totalPages, totalPages, '', 'SAVING INDEX');
    final entries = current.paylaod as List<LiberaryEntry>;
    final saveResult = await saveToStorage(
      entriesRecord,
      jsonEncode([...entries, entry].map((item) => item.toJson()).toList()),
    );
    if (!saveResult.success) {
      final failure = await _removeExtractedEntry(entry, saveResult);
      emitProgress(totalPages, totalPages, '', 'FAILED');
      return failure;
    }

    emitProgress(totalPages, totalPages, '', 'COMPLETE');
    return ResponseBlock(
      success: true,
      message: 'LIBRARY ENTRY IMPORTED AND SAVED.',
      paylaod: entry,
    );
    } catch (error) {
      emitProgress(0, 0, '', 'FAILED');
      return ResponseBlock(
        success: false,
        error: 'LIBRARY IMPORT FAILED.',
        paylaod: error,
      );
    }
  }).whenComplete(controller.close);

  return LibraryImportOperation(progress: controller.stream, result: result);
}

/// Imports an archive and saves the resulting entry in the library index.
Future<ResponseBlock> addNewEntryToLibrary(PlatformFile? file) =>
    startLibraryImport(file).result;

/// Deletes an entry's files and removes its library and reading indexes.
Future<ResponseBlock> deleteLibraryEntry(LiberaryEntry entry) async {
  try {
    final loaded = await loadLibraryEntries();
    if (!loaded.success) {
      return loaded;
    }

    final entries = loaded.paylaod as List<LiberaryEntry>;
    final entryIndex = entries.indexWhere(
      (stored) => _samePath(stored.path, entry.path),
    );
    if (entryIndex < 0) {
      return ResponseBlock(
        success: false,
        error: 'THE LIBRARY ENTRY IS NOT INDEXED.',
      );
    }

    final storedEntry = entries[entryIndex];
    final updatedEntries = [...entries]..removeAt(entryIndex);
    final deletion = await _deleteFilesAndSaveIndex(
      paths: [storedEntry.path],
      rootPath: await getLibraryRootPath(),
      updatedEntries: updatedEntries,
    );
    if (!deletion.success) {
      return deletion;
    }
    final progress = await removeEntryReadingProgress(storedEntry.path);
    if (!progress.success) {
      return ResponseBlock(
        success: false,
        error: 'ENTRY DELETED, BUT ITS READING PROGRESS COULD NOT BE REMOVED.',
        paylaod: progress.paylaod,
      );
    }
    return deletion;
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: 'COULD NOT DELETE THE LIBRARY ENTRY.',
      paylaod: e,
    );
  }
}

/// Deletes one chapter and updates the entry and reading indexes.
Future<ResponseBlock> deleteLibraryChapter(
  LiberaryEntry entry,
  Chapter chapter,
) async {
  try {
    final loaded = await loadLibraryEntries();
    if (!loaded.success) {
      return loaded;
    }

    final entries = loaded.paylaod as List<LiberaryEntry>;
    final entryIndex = entries.indexWhere(
      (stored) => _samePath(stored.path, entry.path),
    );
    if (entryIndex < 0) {
      return ResponseBlock(
        success: false,
        error: 'THE LIBRARY ENTRY IS NOT INDEXED.',
      );
    }

    final storedEntry = entries[entryIndex];
    final chapterIndex = storedEntry.chapters.indexWhere(
      (stored) => _samePath(stored.path, chapter.path),
    );
    if (chapterIndex < 0) {
      return ResponseBlock(
        success: false,
        error: 'THE CHAPTER IS NOT INDEXED IN THIS ENTRY.',
      );
    }

    final remainingChapters = [...storedEntry.chapters]..removeAt(chapterIndex);
    final updatedEntries = [...entries];
    late final List<String> pathsToDelete;
    if (remainingChapters.isEmpty) {
      pathsToDelete = [storedEntry.path];
      updatedEntries.removeAt(entryIndex);
    } else {
      pathsToDelete = [storedEntry.chapters[chapterIndex].path];
      updatedEntries[entryIndex] = LiberaryEntry(
        path: storedEntry.path,
        coverPath: remainingChapters.first.coverPath,
        title: storedEntry.title,
        chapters: remainingChapters,
      );
    }

    final deletion = await _deleteFilesAndSaveIndex(
      paths: pathsToDelete,
      rootPath: await getLibraryRootPath(),
      updatedEntries: updatedEntries,
    );
    if (!deletion.success) {
      return deletion;
    }
    final progress = await removeChapterReadingProgress(
      storedEntry.path,
      storedEntry.chapters[chapterIndex].path,
    );
    if (!progress.success) {
      return ResponseBlock(
        success: false,
        error:
            'CHAPTER DELETED, BUT ITS READING PROGRESS COULD NOT BE REMOVED.',
        paylaod: progress.paylaod,
      );
    }
    return deletion;
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: 'COULD NOT DELETE THE LIBRARY CHAPTER.',
      paylaod: e,
    );
  }
}

/// Rebuilds the library index by scanning stored CBZ chapter files.
Future<ResponseBlock> refreshLibrary() async {
  try {
    final rootPath = await getLibraryRootPath();
    final entries = <LiberaryEntry>[];

    if (await libraryStoragePathExists(rootPath)) {
      for (final entity in await listLibraryStorage(rootPath)) {
        if (!entity.isDirectory || entity.name.startsWith('.')) {
          continue;
        }

        final chaptersDirectory = await findLibraryStorageChild(
          entity.path,
          'chapters',
        );
        if (chaptersDirectory == null) continue;

        final chapters = <Chapter>[];
        for (final chapterFile in await listLibraryStorage(chaptersDirectory)) {
          if (!chapterFile.isFile ||
              p.extension(chapterFile.name).toLowerCase() != '.cbz') {
            continue;
          }
          final pages = await decodeChapterCbz(chapterFile.path);
          chapters.add(
            Chapter(
              path: chapterFile.path,
              coverPath: chapterFile.path,
              pagesCount: pages.length,
            ),
          );
        }

        if (chapters.isEmpty) {
          continue;
        }
        chapters.sort((first, second) => first.path.compareTo(second.path));
        entries.add(
          LiberaryEntry(
            path: entity.path,
            coverPath: chapters.first.coverPath,
            title: entity.name,
            chapters: chapters,
          ),
        );
      }
    }

    entries.sort(
      (first, second) =>
          first.title.toLowerCase().compareTo(second.title.toLowerCase()),
    );
    final saved = await _saveLibraryIndex(entries);
    if (!saved.success) {
      return saved;
    }

    return ResponseBlock(
      success: true,
      message: 'LIBRARY INDEX REFRESHED FROM STORED PAGES.',
      paylaod: entries,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: 'COULD NOT REFRESH THE LIBRARY INDEX FROM STORAGE.',
      paylaod: e,
    );
  }
}

/// Stages deleted files until the corresponding index update succeeds.
Future<ResponseBlock> _deleteFilesAndSaveIndex({
  required List<String> paths,
  required String rootPath,
  required List<LiberaryEntry> updatedEntries,
}) async {
  final stagedEntities = <(String, String)>[];
  try {
    for (var index = 0; index < paths.length; index++) {
      final path = paths[index];
      await _validateManagedDirectory(path, rootPath);
      final item = await getLibraryStorageItem(path);
      if (item == null) continue;
      if (item.isSymbolicLink || (!item.isDirectory && !item.isFile)) {
        throw const FileSystemException(
          'THE INDEXED PATH IS NOT A FILE OR DIRECTORY.',
        );
      }

      final originalName = await libraryStorageName(path);
      final stagedPath = await renameLibraryStoragePath(
        path,
        '.luna-trash-${DateTime.now().microsecondsSinceEpoch}-$index',
      );
      stagedEntities.add((originalName, stagedPath));
    }
  } catch (_) {
    await _restoreStagedEntities(stagedEntities);
    rethrow;
  }

  final saved = await _saveLibraryIndex(updatedEntries);
  if (!saved.success) {
    try {
      await _restoreStagedEntities(stagedEntities);
    } on FileSystemException catch (error) {
      return ResponseBlock(
        success: false,
        error: '${saved.error} DELETED FILES COULD NOT BE RESTORED.',
        paylaod: error,
      );
    }
    return saved;
  }

  for (final (_, stagedPath) in stagedEntities) {
    try {
      await deleteLibraryStoragePath(stagedPath);
    } on FileSystemException catch (error) {
      return ResponseBlock(
        success: false,
        error:
            'THE LIBRARY INDEX WAS UPDATED, BUT REMOVED FILES REMAIN AT $stagedPath.',
        paylaod: error,
      );
    }
  }

  return ResponseBlock(
    success: true,
    message: 'LIBRARY FILES AND INDEX UPDATED.',
    paylaod: updatedEntries,
  );
}

/// Restores staged files when persisting the updated index fails.
Future<void> _restoreStagedEntities(
  List<(String, String)> stagedEntities,
) async {
  for (final (originalName, stagedPath) in stagedEntities.reversed) {
    await renameLibraryStoragePath(stagedPath, originalName);
  }
}

/// Refuses deletion paths outside the library root or through symlinks.
Future<void> _validateManagedDirectory(
  String targetPath,
  String rootPath,
) async {
  if (isSafStoragePath(rootPath)) {
    if (!await isLibraryStoragePathWithin(rootPath, targetPath)) {
      throw const FileSystemException(
        'REFUSING TO DELETE A PATH OUTSIDE THE LIBRARY DIRECTORY.',
      );
    }
    return;
  }

  final absoluteRoot = p.normalize(p.absolute(rootPath));
  final absoluteTarget = p.normalize(p.absolute(targetPath));
  if (_pathKey(absoluteRoot) == _pathKey(absoluteTarget) ||
      !p.isWithin(absoluteRoot, absoluteTarget)) {
    throw const FileSystemException(
      'REFUSING TO DELETE A PATH OUTSIDE THE LIBRARY DIRECTORY.',
    );
  }

  final relativePath = p.relative(absoluteTarget, from: absoluteRoot);
  var currentPath = absoluteRoot;
  for (final component in p.split(relativePath)) {
    currentPath = p.join(currentPath, component);
    if (await FileSystemEntity.type(currentPath, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException(
        'REFUSING TO DELETE A SYMBOLIC LINK IN THE LIBRARY PATH.',
      );
    }
  }
}

String _pathKey(String path) => Platform.isWindows ? path.toLowerCase() : path;

bool _samePath(String first, String second) {
  if (isSafStoragePath(first) || isSafStoragePath(second)) {
    return first == second;
  }
  return _pathKey(p.normalize(p.absolute(first))) ==
      _pathKey(p.normalize(p.absolute(second)));
}

Future<ResponseBlock> _saveLibraryIndex(List<LiberaryEntry> entries) =>
    saveToStorage(
      entriesRecord,
      jsonEncode(entries.map((entry) => entry.toJson()).toList()),
    );

Future<ResponseBlock> _removeExtractedEntry(
  LiberaryEntry entry,
  ResponseBlock failure,
) async {
  try {
    await deleteLibraryStoragePath(entry.path);
    return failure;
  } on FileSystemException catch (error) {
    return ResponseBlock(
      success: false,
      error:
          '${failure.error} EXTRACTED FILES COULD NOT BE REMOVED FROM ${entry.path}.',
      paylaod: error,
    );
  }
}

//
