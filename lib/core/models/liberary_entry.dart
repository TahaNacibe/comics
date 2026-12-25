import 'chapter.dart';

class LiberaryEntry {
  final String path;
  final String coverPath;
  final String title;
  final List<Chapter> chapters;

  const LiberaryEntry({
    required this.path,
    required this.coverPath,
    required this.title,
    required this.chapters,
  });

  int get subEntriesCount => chapters.length;

  Map<String, Object?> toJson() => {
    'path': path,
    'coverPath': coverPath,
    'title': title,
    'chapters': chapters.map((chapter) => chapter.toJson()).toList(),
  };

  factory LiberaryEntry.fromJson(Map<String, dynamic> json) {
    final chapters = json['chapters'];
    if (chapters is! List) {
      throw const FormatException('Library entry chapters must be a list.');
    }

    return LiberaryEntry(
      path: json['path'] as String,
      coverPath: json['coverPath'] as String,
      title: json['title'] as String,
      chapters: chapters
          .map((chapter) => Chapter.fromJson(chapter as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}
