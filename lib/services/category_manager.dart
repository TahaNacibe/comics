import 'dart:convert';

import 'package:luna_comics/core/keys.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/services/storage_manager.dart';

class LibraryCategory {
  final String id;
  final String name;
  final List<String> entryPaths;

  const LibraryCategory({
    required this.id,
    required this.name,
    required this.entryPaths,
  });

  factory LibraryCategory.fromJson(Map<String, dynamic> json) => LibraryCategory(
    id: json['id'] as String,
    name: json['name'] as String,
    entryPaths: (json['entryPaths'] as List? ?? const []).cast<String>(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'entryPaths': entryPaths,
  };

  LibraryCategory copyWith({String? name, List<String>? entryPaths}) => LibraryCategory(
    id: id,
    name: name ?? this.name,
    entryPaths: entryPaths ?? this.entryPaths,
  );
}

Future<ResponseBlock> loadLibraryCategories() async {
  final stored = await readFromStorage(categoriesRecord);
  if (!stored.success) return stored;
  final raw = stored.paylaod as String?;
  if (raw == null || raw.isEmpty) {
    return ResponseBlock(success: true, paylaod: <LibraryCategory>[]);
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('Categories must be a list.');
    return ResponseBlock(
      success: true,
      paylaod: decoded.map((item) => LibraryCategory.fromJson(item as Map<String, dynamic>)).toList(),
    );
  } catch (error) {
    return ResponseBlock(success: false, error: 'SAVED CATEGORIES ARE INVALID.', paylaod: error);
  }
}

Future<ResponseBlock> saveLibraryCategories(List<LibraryCategory> categories) =>
    saveToStorage(categoriesRecord, jsonEncode(categories.map((item) => item.toJson()).toList()));

Future<ResponseBlock> createLibraryCategory(String name) async {
  final normalized = name.trim();
  if (normalized.isEmpty) return ResponseBlock(success: false, error: 'ENTER A CATEGORY NAME.');
  final loaded = await loadLibraryCategories();
  if (!loaded.success) return loaded;
  final categories = loaded.paylaod as List<LibraryCategory>;
  if (categories.any((item) => item.name.toLowerCase() == normalized.toLowerCase())) {
    return ResponseBlock(success: false, error: 'A CATEGORY WITH THAT NAME ALREADY EXISTS.');
  }
  final category = LibraryCategory(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    name: normalized,
    entryPaths: const [],
  );
  final saved = await saveLibraryCategories([...categories, category]);
  return saved.success ? ResponseBlock(success: true, paylaod: category) : saved;
}

Future<ResponseBlock> updateLibraryCategory(LibraryCategory updated) async {
  final loaded = await loadLibraryCategories();
  if (!loaded.success) return loaded;
  final categories = loaded.paylaod as List<LibraryCategory>;
  final index = categories.indexWhere((item) => item.id == updated.id);
  if (index < 0) return ResponseBlock(success: false, error: 'CATEGORY NOT FOUND.');
  if (categories.any((item) => item.id != updated.id && item.name.toLowerCase() == updated.name.toLowerCase())) {
    return ResponseBlock(success: false, error: 'A CATEGORY WITH THAT NAME ALREADY EXISTS.');
  }
  final next = [...categories]..[index] = updated;
  return saveLibraryCategories(next);
}

Future<ResponseBlock> deleteLibraryCategory(String id) async {
  final loaded = await loadLibraryCategories();
  if (!loaded.success) return loaded;
  final categories = loaded.paylaod as List<LibraryCategory>;
  return saveLibraryCategories(categories.where((item) => item.id != id).toList());
}

Future<ResponseBlock> setEntryCategories(String entryPath, Set<String> selectedIds) async {
  final loaded = await loadLibraryCategories();
  if (!loaded.success) return loaded;
  final categories = loaded.paylaod as List<LibraryCategory>;
  final updated = categories.map((category) {
    final paths = {...category.entryPaths};
    if (selectedIds.contains(category.id)) {
      paths.add(entryPath);
    } else {
      paths.remove(entryPath);
    }
    return category.copyWith(entryPaths: paths.toList());
  }).toList();
  return saveLibraryCategories(updated);
}
