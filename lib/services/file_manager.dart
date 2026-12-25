import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:luna_comics/core/keys.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/services/library_storage.dart';
import 'package:luna_comics/services/storage_manager.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Reports page processing totals and the chapter currently being imported.
typedef ArchiveImportProgressCallback =
    void Function(int completedPages, int totalPages, String chapterName);

// Extensions treated as readable comic pages inside imported archives.
const _pageImageExtensions = {
  'avif',
  'bmp',
  'gif',
  'jpeg',
  'jpg',
  'png',
  'webp',
};

/// Opens the platform picker for a supported comic archive.
Future<ResponseBlock> selectCompressedFile() async {
  try {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip', 'rar', 'tar', 'cbz'],
    );

    if (file == null) {
      return ResponseBlock(
        success: false,
        error:
            "NO FILE WAS SELCTED - 'file' RETURNED WITH NULL AS VALUE IN 'lib/srvices/file_manager.dart'",
      );
    }

    return ResponseBlock(
      success: true,
      message: 'FILE PICKED AND RESPECTED THE SELECTION RULES',
      paylaod: file,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: "UNKOWEN ERROR ACCURED AND CAN'T RECOVER",
      paylaod: e,
    );
  }
}

/// Lets the user choose and persist a library storage directory.
Future<ResponseBlock> userSelectDirectory() async {
  try {
    final directoryUri = await FilePicker.pickDirectory(
      androidOptions: const FilePickerAndroidOptions(
        safOptions: AndroidSAFOptions(
          grant: AndroidSAFGrant.lifetime,
          accessMode: AndroidSAFAccessMode.readWrite,
        ),
      ),
    );
    if (directoryUri == null) {
      return ResponseBlock(
        success: false,
        message: 'USER CANCELED OPERATION OR PATH RETURNED NULL',
      );
    }

    if (directoryUri.scheme != 'file' && directoryUri.scheme != 'content') {
      return ResponseBlock(
        success: false,
        error: 'THE SELECTED DIRECTORY IS NOT AVAILABLE FOR LIBRARY STORAGE.',
      );
    }

    final selectedPath = directoryUri.scheme == 'file'
        ? directoryUri.toFilePath()
        : directoryUri.toString();
    final saveResult = await saveToStorage(storagePath, selectedPath);
    if (!saveResult.success) {
      return saveResult;
    }

    return ResponseBlock(
      success: true,
      message: 'PATH SELECTION COMPLETE',
      paylaod: selectedPath,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: "UNKOWEN ERROR ACCURED AND CAN'T RECOVER 'userSelectDirectory'",
      paylaod: e,
    );
  }
}

/// Removes platform-invalid characters from a directory or chapter name.
String _safeTitle(String title) {
  final withoutExtension = title.replaceFirst(RegExp(r'\.[^.]+$'), '');
  return _safeSegment(withoutExtension);
}

/// Produces a filesystem-safe single path segment.
String _safeSegment(String value) {
  final safeTitle = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .trim();
  return safeTitle.isEmpty ? 'Untitled' : safeTitle;
}

/// Checks whether an archive entry uses a supported page-image extension.
bool _isPageImage(String name) => _pageImageExtensions.contains(
  p.extension(name).toLowerCase().replaceFirst('.', ''),
);

/// Normalizes an archive path and rejects absolute or parent-traversal paths.
String _archiveEntryPath(String name) {
  final normalized = name.replaceAll('\\', '/');
  if (normalized.startsWith('/') ||
      RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
    throw const FormatException('ARCHIVE CONTAINS AN ABSOLUTE ENTRY PATH.');
  }

  final components = normalized.split('/');
  if (components.any((component) => component == '..')) {
    throw const FormatException('ARCHIVE CONTAINS A PATH OUTSIDE ITS ROOT.');
  }
  final safeComponents = components
      .where((component) => component.isNotEmpty && component != '.')
      .toList();
  if (safeComponents.isEmpty) {
    throw const FormatException('ARCHIVE CONTAINS AN EMPTY ENTRY PATH.');
  }
  return p.joinAll(safeComponents);
}

/// Returns the configured library root or the app's private documents folder.
Future<String> getLibraryRootPath() async {
  final storage = await readFromStorage(storagePath);
  if (!storage.success) {
    throw StateError(storage.error);
  }

  final configuredPath = storage.paylaod as String?;
  if (configuredPath != null && configuredPath.trim().isNotEmpty) {
    return configuredPath;
  }

  final appDirectory = await getApplicationDocumentsDirectory();
  return p.join(appDirectory.path, 'library');
}

/// Groups page images by their containing folder and writes one CBZ per chapter.
Future<LiberaryEntry> extractArchiveToLibrary(
  Archive archive,
  String rootPath,
  String title, {
  ArchiveImportProgressCallback? onProgress,
}) async {
  await ensureLibraryStorageRoot(rootPath);
  final safeTitle = _safeTitle(title);
  var entryName = safeTitle;
  var duplicate = 2;
  while (await findLibraryStorageChild(rootPath, entryName) != null) {
    entryName = '$safeTitle ($duplicate)';
    duplicate++;
  }
  final entryPath = await createLibraryStorageDirectory(rootPath, entryName);

  try {
    final groupedPages = <String, List<ArchiveFile>>{};
    for (final item in archive) {
      if (item.isSymbolicLink) {
        throw const FormatException(
          'SYMBOLIC LINKS ARE NOT ALLOWED IN ARCHIVES.',
        );
      }

      final relativePath = _archiveEntryPath(item.name);
      if (!item.isFile || !_isPageImage(relativePath)) {
        continue;
      }
      final chapterFolder = p.dirname(relativePath);
      groupedPages.putIfAbsent(chapterFolder, () => []).add(item);
    }

    if (groupedPages.isEmpty) {
      throw const FormatException(
        'THE ARCHIVE CONTAINS NO SUPPORTED PAGE IMAGES.',
      );
    }

    final chaptersDirectory = await createLibraryStorageDirectory(
      entryPath,
      'chapters',
    );
    final chapterFolders = groupedPages.keys.toList()..sort();
    final totalPages = groupedPages.values.fold<int>(
      0,
      (count, pages) => count + pages.length,
    );
    final chapters = <Chapter>[];
    final usedChapterNames = <String>{};
    var completedPages = 0;
    onProgress?.call(0, totalPages, '');

    for (final chapterFolder in chapterFolders) {
      final sourcePages = groupedPages[chapterFolder]!
        ..sort((first, second) => first.name.compareTo(second.name));
      final folderName = chapterFolder == '.'
          ? safeTitle
          : p.basename(chapterFolder);
      final baseName = _safeSegment(folderName);
      var chapterName = baseName;
      var suffix = 2;
      while (!usedChapterNames.add(chapterName.toLowerCase())) {
        chapterName = '$baseName ($suffix)';
        suffix++;
      }

      final chapterArchive = Archive();
      for (final page in sourcePages) {
        chapterArchive.add(
          ArchiveFile.bytes(p.basename(page.name), page.content),
        );
        completedPages++;
        onProgress?.call(completedPages, totalPages, chapterName);
        await Future<void>.delayed(Duration.zero);
      }

      final cbzBytes = ZipEncoder().encode(chapterArchive);
      final cbzPath = await writeLibraryStorageFile(
        chaptersDirectory,
        '$chapterName.cbz',
        Uint8List.fromList(cbzBytes),
      );
      chapters.add(
        Chapter(
          path: cbzPath,
          coverPath: cbzPath,
          pagesCount: sourcePages.length,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }

    chapters.sort((first, second) => first.path.compareTo(second.path));
    return LiberaryEntry(
      path: entryPath,
      coverPath: chapters.first.coverPath,
      title: safeTitle,
      chapters: chapters,
    );
  } catch (_) {
    await deleteLibraryStoragePath(entryPath);
    rethrow;
  }
}

/// Decodes a chapter CBZ and returns its supported image pages in reading order.
Future<List<ArchiveFile>> decodeChapterCbz(String cbzPath) async {
  final archive = ZipDecoder().decodeBytes(
    await readLibraryStorageFile(cbzPath),
  );
  final pages =
      archive.files
          .where((file) => file.isFile && _isPageImage(file.name))
          .toList()
        ..sort((first, second) => first.name.compareTo(second.name));
  if (pages.isEmpty) {
    throw const FormatException('THE CHAPTER CBZ CONTAINS NO PAGE IMAGES.');
  }
  return pages;
}

Future<Object?> _pageQueue = Future<Object?>.value();

/// Reads one zero-based page from a chapter CBZ.
///
/// Reads run one at a time, because each one loads the whole chapter file.
Future<ResponseBlock> readChapterPageBytes(Chapter chapter, int pageIndex) {
  final result = _pageQueue.then((_) => _readChapterPage(chapter, pageIndex));
  _pageQueue = result;
  return result;
}

Future<ResponseBlock> _readChapterPage(Chapter chapter, int pageIndex) async {
  try {
    final pages = await decodeChapterCbz(chapter.path);
    if (pageIndex < 0 || pageIndex >= pages.length) {
      return ResponseBlock(
        success: false,
        error: 'THE REQUESTED PAGE INDEX IS OUT OF RANGE.',
      );
    }
    return ResponseBlock(
      success: true,
      message: 'CHAPTER PAGE READ FROM CBZ.',
      // A copy, so the page does not keep the whole chapter in memory.
      paylaod: Uint8List.fromList(pages[pageIndex].content),
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: 'COULD NOT READ THE CHAPTER CBZ.',
      paylaod: e,
    );
  }
}

/// Extracts archive chapters into library storage and returns their index data.
Future<ResponseBlock> addEntryToApp(
  Archive archive,
  String title, {
  ArchiveImportProgressCallback? onProgress,
}) async {
  try {
    final storage = await readFromStorage(storagePath);
    if (!storage.success) {
      return storage;
    }

    final targetPath = await getLibraryRootPath();
    final entry = await extractArchiveToLibrary(
      archive,
      targetPath,
      title,
      onProgress: onProgress,
    );
    return ResponseBlock(
      success: true,
      message: 'COMPLETED THE EXTRACTION TASK AT DIRECTORY $targetPath',
      paylaod: entry,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: "UNKOWEN ERROR ACCURED AND CAN'T RECOVER 'writeEntryToAppStorage'",
      paylaod: e,
    );
  }
}