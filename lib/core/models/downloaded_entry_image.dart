import 'internet_image_candidate.dart';

/// A saved image candidate and its local file path.
class DownloadedEntryImage {
  final String filePath;
  final InternetImageCandidate candidate;
  final DateTime downloadedAt;

  const DownloadedEntryImage({
    required this.filePath,
    required this.candidate,
    required this.downloadedAt,
  });

  Map<String, Object?> toJson() => {
    'filePath': filePath,
    'candidate': candidate.toJson(),
    'downloadedAt': downloadedAt.toIso8601String(),
  };

  factory DownloadedEntryImage.fromJson(Map<String, dynamic> json) =>
      DownloadedEntryImage(
        filePath: json['filePath'] as String,
        candidate: InternetImageCandidate.fromJson(
          json['candidate'] as Map<String, dynamic>,
        ),
        downloadedAt: DateTime.parse(json['downloadedAt'] as String),
      );
}
