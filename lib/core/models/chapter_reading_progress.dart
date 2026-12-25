/// A saved reading position for one chapter.
class ChapterReadingProgress {
  final String entryPath;
  final String chapterPath;
  final int pageIndex;
  final int pagesCount;
  final int openedCount;
  final DateTime lastOpenedAt;
  final DateTime lastReadAt;
  final bool completed;

  const ChapterReadingProgress({
    required this.entryPath,
    required this.chapterPath,
    required this.pageIndex,
    required this.pagesCount,
    required this.openedCount,
    required this.lastOpenedAt,
    required this.lastReadAt,
    required this.completed,
  });

  Map<String, Object?> toJson() => {
    'entryPath': entryPath,
    'chapterPath': chapterPath,
    'pageIndex': pageIndex,
    'pagesCount': pagesCount,
    'openedCount': openedCount,
    'lastOpenedAt': lastOpenedAt.toIso8601String(),
    'lastReadAt': lastReadAt.toIso8601String(),
    'completed': completed,
  };

  factory ChapterReadingProgress.fromJson(Map<String, dynamic> json) =>
      ChapterReadingProgress(
        entryPath: json['entryPath'] as String,
        chapterPath: json['chapterPath'] as String,
        pageIndex: json['pageIndex'] as int,
        pagesCount: json['pagesCount'] as int,
        openedCount: json['openedCount'] as int,
        lastOpenedAt: DateTime.parse(json['lastOpenedAt'] as String),
        lastReadAt: DateTime.parse(json['lastReadAt'] as String),
        completed: json['completed'] as bool,
      );
}
