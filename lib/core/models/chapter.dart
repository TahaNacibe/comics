class Chapter {
  final String path;
  final String coverPath;
  final int pagesCount;

  const Chapter({
    required this.path,
    required this.coverPath,
    required this.pagesCount,
  });

  Map<String, Object?> toJson() => {
    'path': path,
    'coverPath': coverPath,
    'pagesCount': pagesCount,
  };

  factory Chapter.fromJson(Map<String, dynamic> json) => Chapter(
    path: json['path'] as String,
    coverPath: json['coverPath'] as String,
    pagesCount: json['pagesCount'] as int,
  );
}
