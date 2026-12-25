import 'package:path/path.dart' as p;

/// The chapter's file name, without the encoding of Android storage URIs.
String _fileName(String path) => p.basenameWithoutExtension(
  path.startsWith('content:') ? Uri.decodeComponent(path) : path,
);

/// Prefers a number marked as a chapter, else the last one outside brackets.
String? _chapterNumber(String name) {
  final marked = RegExp(
    r'(?<![a-z])(?:chapter|chap|ch|episode|ep|c|#)[\s._-]*(\d+(?:\.\d+)?)',
    caseSensitive: false,
  ).firstMatch(name);
  if (marked != null) return marked.group(1);
  final plain = name.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
  final numbers = RegExp(r'\d+(?:\.\d+)?').allMatches(plain);
  return numbers.isEmpty ? null : numbers.last.group(0);
}

/// The label shown for the chapter stored at [path].
String chapterTitle(String path) {
  final name = _fileName(path);
  final number = _chapterNumber(name);
  if (number == null) return name;
  return 'CHAPTER ${number.replaceFirst(RegExp(r'^0+(?=\d)'), '')}';
}

/// Orders chapters by number, so that 2 comes before 10.
int compareChapterPaths(String first, String second) {
  final a = double.tryParse(_chapterNumber(_fileName(first)) ?? '');
  final b = double.tryParse(_chapterNumber(_fileName(second)) ?? '');
  if (a != null && b != null && a != b) return a.compareTo(b);
  return _fileName(first).compareTo(_fileName(second));
}
