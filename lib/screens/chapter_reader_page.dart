import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/chapter_reading_progress.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/chapter_title.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/services/progress_manager.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

/// Reads CBZ pages and persists the current page as the user advances.
class ChapterReaderPage extends StatefulWidget {
  final LiberaryEntry entry;
  final Chapter chapter;

  const ChapterReaderPage({
    super.key,
    required this.entry,
    required this.chapter,
  });

  @override
  State<ChapterReaderPage> createState() => _ChapterReaderPageState();
}

class _ChapterReaderPageState extends State<ChapterReaderPage> {
  late final Future<void> _initialization;
  PageController? _pageController;
  int _currentPage = 0;
  Future<void> _pendingSave = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _initialization = _initializeReader();
  }

  @override
  void dispose() {
    _pageController?.dispose();
    super.dispose();
  }

  Future<void> _initializeReader() async {
    try {
      final opened = await markChapterOpened(widget.entry, widget.chapter);
      if (!opened.success) {
        throw StateError(
          opened.error.isNotEmpty
              ? opened.error
              : 'COULD NOT UPDATE CHAPTER READING PROGRESS.',
        );
      }

      final saved = await getChapterProgress(
        widget.entry.path,
        widget.chapter.path,
      );
      if (!saved.success) {
        throw StateError(
          saved.error.isNotEmpty
              ? saved.error
              : 'COULD NOT LOAD CHAPTER READING PROGRESS.',
        );
      }
      final progress = saved.paylaod as ChapterReadingProgress?;
      final pageIndex = widget.chapter.pagesCount == 0
          ? 0
          : (progress?.pageIndex ?? 0)
                .clamp(0, widget.chapter.pagesCount - 1)
                .toInt();
      _currentPage = pageIndex;
      _pageController = PageController(initialPage: pageIndex);
    } catch (error) {
      if (mounted) {
        await showAppErrorSheet(
          context,
          'COULD NOT OPEN CHAPTER.',
          details: error,
        );
      }
      rethrow;
    }
  }

  void _onPageChanged(int pageIndex) {
    setState(() => _currentPage = pageIndex);
    _pendingSave = _pendingSave.then((_) async {
      final result = pageIndex == widget.chapter.pagesCount - 1
          ? await markChapterCompleted(widget.entry, widget.chapter)
          : await saveChapterPosition(widget.entry, widget.chapter, pageIndex);
      if (!result.success && mounted) await _showProgressError(result);
    });
  }

  Future<void> _showProgressError(ResponseBlock result) => showAppErrorSheet(
    context,
    result.error.isNotEmpty ? result.error : 'COULD NOT SAVE READING PROGRESS.',
    details: result.paylaod,
  );

  void _movePage(int offset) {
    final target = _currentPage + offset;
    if (target < 0 || target >= widget.chapter.pagesCount) return;
    _pageController?.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: Text(
        chapterTitle(widget.chapter.path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
    ),
    body: FutureBuilder<void>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '${snapshot.error}',
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (widget.chapter.pagesCount == 0) {
          return const Center(
            child: Text(
              'THIS CHAPTER HAS NO PAGES.',
              style: TextStyle(color: Colors.white),
            ),
          );
        }

        return PageView.builder(
          controller: _pageController,
          itemCount: widget.chapter.pagesCount,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, index) =>
              _ChapterPage(chapter: widget.chapter, pageIndex: index),
        );
      },
    ),
    bottomNavigationBar: widget.chapter.pagesCount == 0
        ? null
        : SafeArea(
            child: Container(
              color: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => _movePage(-1),
                    color: Colors.white,
                    icon: const Icon(LucideIcons.chevronLeft, size: 18),
                  ),
                  Text(
                    '${_currentPage + 1} / ${widget.chapter.pagesCount}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  IconButton(
                    onPressed: () => _movePage(1),
                    color: Colors.white,
                    icon: const Icon(LucideIcons.chevronRight, size: 18),
                  ),
                ],
              ),
            ),
          ),
  );
}

class _ChapterPage extends StatefulWidget {
  final Chapter chapter;
  final int pageIndex;

  const _ChapterPage({required this.chapter, required this.pageIndex});

  @override
  State<_ChapterPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends State<_ChapterPage> {
  late Future<Uint8List?> _page;

  @override
  void initState() {
    super.initState();
    _page = _loadPage();
  }

  @override
  void didUpdateWidget(covariant _ChapterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter.path != widget.chapter.path ||
        oldWidget.pageIndex != widget.pageIndex) {
      _page = _loadPage();
    }
  }

  Future<Uint8List?> _loadPage() async {
    final result = await readChapterPageBytes(widget.chapter, widget.pageIndex);
    if (!result.success) {
      final error = result.error.isNotEmpty
          ? result.error
          : 'COULD NOT READ CHAPTER PAGE.';
      if (mounted) {
        await showAppErrorSheet(context, error, details: result.paylaod);
      }
      throw StateError(error);
    }
    return result.paylaod as Uint8List;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _page,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '${snapshot.error}',
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      final bytes = snapshot.data;
      if (bytes == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return InteractiveViewer(
        minScale: 1,
        maxScale: 4,
        child: Center(
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            // Caps decoded size; some scans are far wider than the screen.
            cacheWidth:
                (MediaQuery.sizeOf(context).width *
                        MediaQuery.devicePixelRatioOf(context) *
                        1.5)
                    .round(),
          ),
        ),
      );
    },
  );
}