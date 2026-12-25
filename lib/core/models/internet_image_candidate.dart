/// A Commons image result, including attribution data for later use.
class InternetImageCandidate {
  final String title;
  final String thumbnailUrl;
  final String originalUrl;
  final String pageUrl;
  final String mimeType;
  final String author;
  final String license;
  final String licenseUrl;

  const InternetImageCandidate({
    required this.title,
    required this.thumbnailUrl,
    required this.originalUrl,
    required this.pageUrl,
    required this.mimeType,
    required this.author,
    required this.license,
    required this.licenseUrl,
  });

  Map<String, Object?> toJson() => {
    'title': title,
    'thumbnailUrl': thumbnailUrl,
    'originalUrl': originalUrl,
    'pageUrl': pageUrl,
    'mimeType': mimeType,
    'author': author,
    'license': license,
    'licenseUrl': licenseUrl,
  };

  factory InternetImageCandidate.fromJson(Map<String, dynamic> json) =>
      InternetImageCandidate(
        title: json['title'] as String,
        thumbnailUrl: json['thumbnailUrl'] as String,
        originalUrl: json['originalUrl'] as String,
        pageUrl: json['pageUrl'] as String,
        mimeType: json['mimeType'] as String,
        author: json['author'] as String,
        license: json['license'] as String,
        licenseUrl: json['licenseUrl'] as String,
      );
}
