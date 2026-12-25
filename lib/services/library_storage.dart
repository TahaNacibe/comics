import 'dart:io';

import 'package:flutter/services.dart';
import 'package:luna_comics/core/models/library_storage_item.dart';
import 'package:path/path.dart' as p;

const _safChannel = MethodChannel('luna_comics/library_storage');

/// Identifies a path backed by an Android Storage Access Framework tree.
bool isSafStoragePath(String path) => Uri.tryParse(path)?.scheme == 'content';

/// Creates the default file-system root or validates an SAF-selected root.
Future<void> ensureLibraryStorageRoot(String path) async {
  if (isSafStoragePath(path)) {
    if (!await libraryStoragePathExists(path)) {
      throw FileSystemException(
        'THE SELECTED LIBRARY FOLDER IS NOT ACCESSIBLE.',
        path,
      );
    }
    return;
  }
  await Directory(path).create(recursive: true);
}

/// Checks whether a local path or SAF document is still available.
Future<bool> libraryStoragePathExists(String path) async {
  if (isSafStoragePath(path)) {
    return await _safCall<bool>('exists', {'path': path}) ?? false;
  }
  return await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.notFound;
}

/// Lists immediate children of a local directory or SAF document tree.
Future<List<LibraryStorageItem>> listLibraryStorage(String path) async {
  if (isSafStoragePath(path)) {
    final items =
        await _safCall<List<dynamic>>('list', {'path': path}) ?? const [];
    return items
        .map(
          (item) => LibraryStorageItem(
            path: item['path'] as String,
            name: item['name'] as String,
            isDirectory: item['isDirectory'] as bool,
            isFile: item['isFile'] as bool,
          ),
        )
        .toList(growable: false);
  }

  final directory = Directory(path);
  if (!await directory.exists()) return const [];
  final items = <LibraryStorageItem>[];
  await for (final entity in directory.list(followLinks: false)) {
    final type = await FileSystemEntity.type(entity.path, followLinks: false);
    items.add(
      LibraryStorageItem(
        path: entity.path,
        name: p.basename(entity.path),
        isDirectory: type == FileSystemEntityType.directory,
        isFile: type == FileSystemEntityType.file,
        isSymbolicLink: type == FileSystemEntityType.link,
      ),
    );
  }
  return items;
}

/// Retrieves metadata for a single local or SAF storage item.
Future<LibraryStorageItem?> getLibraryStorageItem(String path) async {
  if (isSafStoragePath(path)) {
    final item = await _safCall<Map<dynamic, dynamic>>('stat', {'path': path});
    if (item == null) return null;
    return LibraryStorageItem(
      path: item['path'] as String,
      name: item['name'] as String,
      isDirectory: item['isDirectory'] as bool,
      isFile: item['isFile'] as bool,
    );
  }

  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  return LibraryStorageItem(
    path: path,
    name: p.basename(path),
    isDirectory: type == FileSystemEntityType.directory,
    isFile: type == FileSystemEntityType.file,
    isSymbolicLink: type == FileSystemEntityType.link,
  );
}

/// Finds a direct child by name without constructing platform-specific paths.
Future<String?> findLibraryStorageChild(String parentPath, String name) async {
  final items = await listLibraryStorage(parentPath);
  for (final item in items) {
    if (item.name == name) return item.path;
  }
  return null;
}

/// Reads the display name for a local path or SAF document.
Future<String> libraryStorageName(String path) async {
  if (isSafStoragePath(path)) {
    final name = await _safCall<String>('name', {'path': path});
    if (name == null) {
      throw FileSystemException('COULD NOT READ STORAGE ITEM NAME.', path);
    }
    return name;
  }
  return p.basename(path);
}

/// Creates a new directory below a local or SAF parent.
Future<String> createLibraryStorageDirectory(
  String parentPath,
  String name,
) async {
  if (isSafStoragePath(parentPath)) {
    final path = await _safCall<String>('createDirectory', {
      'parentPath': parentPath,
      'name': name,
    });
    if (path == null) {
      throw FileSystemException('COULD NOT CREATE DIRECTORY.', parentPath);
    }
    return path;
  }
  final directory = Directory(p.join(parentPath, name));
  await directory.create();
  return directory.path;
}

/// Writes a new file without replacing an existing item.
Future<String> writeLibraryStorageFile(
  String parentPath,
  String name,
  Uint8List bytes,
) async {
  if (isSafStoragePath(parentPath)) {
    final path = await _safCall<String>('writeFile', {
      'parentPath': parentPath,
      'name': name,
      'bytes': bytes,
    });
    if (path == null) {
      throw FileSystemException('COULD NOT WRITE FILE.', parentPath);
    }
    return path;
  }
  final file = File(p.join(parentPath, name));
  await file.create(exclusive: true);
  try {
    await file.writeAsBytes(bytes, flush: true);
  } on Object {
    if (await file.exists()) await file.delete();
    rethrow;
  }
  return file.path;
}

/// Reads a complete file from local storage or an SAF document.
Future<Uint8List> readLibraryStorageFile(String path) async {
  if (isSafStoragePath(path)) {
    final cached = await _safCall<String>('cacheFile', {'path': path});
    if (cached == null) {
      throw FileSystemException('COULD NOT READ FILE.', path);
    }
    return File(cached).readAsBytes();
  }
  return File(path).readAsBytes();
}

/// Renames a local or SAF storage item and returns its updated path.
Future<String> renameLibraryStoragePath(String path, String newName) async {
  if (isSafStoragePath(path)) {
    final renamed = await _safCall<String>('rename', {
      'path': path,
      'name': newName,
    });
    if (renamed == null) {
      throw FileSystemException('COULD NOT RENAME PATH.', path);
    }
    return renamed;
  }
  final destination = p.join(p.dirname(path), newName);
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.directory) {
    return (await Directory(path).rename(destination)).path;
  }
  if (type == FileSystemEntityType.file) {
    return (await File(path).rename(destination)).path;
  }
  throw FileSystemException('PATH DOES NOT EXIST OR IS NOT SUPPORTED.', path);
}

/// Removes a file or directory from local storage or an SAF tree.
Future<void> deleteLibraryStoragePath(String path) async {
  if (isSafStoragePath(path)) {
    final deleted = await _safCall<bool>('delete', {'path': path});
    if (deleted != true) {
      throw FileSystemException(
        'THE SELECTED STORAGE PROVIDER COULD NOT DELETE THE ITEM.',
        path,
      );
    }
    return;
  }
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.directory) {
    await Directory(path).delete(recursive: true);
  } else if (type == FileSystemEntityType.file ||
      type == FileSystemEntityType.link) {
    await File(path).delete();
  }
}

/// Checks that a target is a strict descendant of a selected storage root.
Future<bool> isLibraryStoragePathWithin(String root, String target) async {
  if (isSafStoragePath(root)) {
    if (!isSafStoragePath(target)) return false;
    return await _safCall<bool>('isWithin', {
          'rootPath': root,
          'targetPath': target,
        }) ??
        false;
  }
  if (isSafStoragePath(target)) return false;
  final absoluteRoot = p.normalize(p.absolute(root));
  final absoluteTarget = p.normalize(p.absolute(target));
  return absoluteRoot != absoluteTarget &&
      p.isWithin(absoluteRoot, absoluteTarget);
}

Future<T?> _safCall<T>(String method, Map<String, Object?> arguments) async {
  try {
    return await _safChannel.invokeMethod<T>(method, arguments);
  } on PlatformException catch (error) {
    throw FileSystemException(
      error.message ?? error.code,
      arguments['path'] as String? ?? arguments['parentPath'] as String?,
    );
  }
}