import 'dart:async';

import 'package:luna_comics/helpers/resposne_handler.dart';

/// One progress update emitted while importing a library entry.
class LibraryImportProgress {
  final int completedPages;
  final int totalPages;
  final String currentChapter;
  final String stage;

  const LibraryImportProgress({
    required this.completedPages,
    required this.totalPages,
    required this.currentChapter,
    required this.stage,
  });

  double get fraction => totalPages == 0
      ? (stage == 'COMPLETE' ? 1 : 0)
      : (completedPages / totalPages).clamp(0, 1).toDouble();
}

/// Exposes import progress and the final import result.
class LibraryImportOperation {
  final Stream<LibraryImportProgress> progress;
  final Future<ResponseBlock> result;

  const LibraryImportOperation({required this.progress, required this.result});
}
