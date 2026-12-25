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

class ChapterReaderPage extends StatefulWidget {
  final LiberaryEntry entry;
  final Chapter chapter;
  const ChapterReaderPage({super.key, required this.entry, required this.chapter});

  @override
  State<ChapterReaderPage> createState() => _ChapterReaderPageState();
}

class _ChapterReaderPageState extends State<ChapterReaderPage> {
  late final Future<void> _initialization;
  final TransformationController _zoomController = TransformationController();
  PageController? _pageController;
  int _currentPage = 0;
  Future<void> _pendingSave = Future<void>.value();
  double _zoom = 1;

  @override
  void initState() {
    super.initState();
    _initialization = _initializeReader();
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  Future<void> _initializeReader() async {
    try {
      final opened = await markChapterOpened(widget.entry, widget.chapter);
      if (!opened.success) throw StateError(opened.error.isNotEmpty ? opened.error : 'Could not update reading progress.');
      final saved = await getChapterProgress(widget.entry.path, widget.chapter.path);
      if (!saved.success) throw StateError(saved.error.isNotEmpty ? saved.error : 'Could not load reading progress.');
      final progress = saved.paylaod as ChapterReadingProgress?;
      final pageIndex = widget.chapter.pagesCount == 0 ? 0 :
        (progress?.pageIndex ?? 0).clamp(0, widget.chapter.pagesCount - 1).toInt();
      _currentPage = pageIndex;
      _pageController = PageController(initialPage: pageIndex);
    } catch (error) {
      if (mounted) await showAppErrorSheet(context, 'Could not open chapter.', details: error);
      rethrow;
    }
  }

  void _onPageChanged(int pageIndex) {
    setState(() => _currentPage = pageIndex);
    _resetZoom();
    _pendingSave = _pendingSave.then((_) async {
      final result = pageIndex == widget.chapter.pagesCount - 1
        ? await markChapterCompleted(widget.entry, widget.chapter)
        : await saveChapterPosition(widget.entry, widget.chapter, pageIndex);
      if (!result.success && mounted) await _showProgressError(result);
    });
  }

  Future<void> _showProgressError(ResponseBlock result) => showAppErrorSheet(
    context, result.error.isNotEmpty ? result.error : 'Could not save reading progress.',
    details: result.paylaod);

  void _movePage(int offset) {
    final target = _currentPage + offset;
    if (target < 0 || target >= widget.chapter.pagesCount) return;
    _pageController?.animateToPage(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  void _setZoom(double value) {
    final next = value.clamp(1.0, 4.0).toDouble();
    setState(() => _zoom = next);
    _zoomController.value = Matrix4.identity()..scale(next);
  }

  void _resetZoom() {
    _zoomController.value = Matrix4.identity();
    if (mounted && _zoom != 1) setState(() => _zoom = 1);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF101012),
    appBar: AppBar(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(chapterTitle(widget.chapter.path), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
        Text('PAGE ${_currentPage + 1} OF ${widget.chapter.pagesCount}',
          style: const TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1)),
      ]),
      backgroundColor: const Color(0xFF101012),
      foregroundColor: Colors.white,
      actions: [
        IconButton(tooltip: 'Zoom out', onPressed: () => _setZoom(_zoom - 0.25), icon: const Icon(LucideIcons.zoomOut, size: 19)),
        IconButton(tooltip: 'Reset zoom', onPressed: _resetZoom, icon: const Icon(LucideIcons.maximize, size: 18)),
        IconButton(tooltip: 'Zoom in', onPressed: () => _setZoom(_zoom + 0.25), icon: const Icon(LucideIcons.zoomIn, size: 19)),
        const SizedBox(width: 4),
      ],
    ),
    body: FutureBuilder<void>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('${snapshot.error}', style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)));
        if (widget.chapter.pagesCount == 0) return const Center(
          child: Text('This chapter has no pages.', style: TextStyle(color: Colors.white)));
        return PageView.builder(
          controller: _pageController,
          itemCount: widget.chapter.pagesCount,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, index) => _ChapterPage(
            chapter: widget.chapter,
            pageIndex: index,
            controller: _zoomController,
            onDoubleTap: () => _setZoom(_zoom > 1 ? 1 : 2),
          ),
        );
      },
    ),
    bottomNavigationBar: widget.chapter.pagesCount == 0 ? null : SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFF252529),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(children: [
            IconButton(onPressed: () => _movePage(-1), color: Colors.white,
              icon: const Icon(LucideIcons.chevronLeft)),
            Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${_currentPage + 1} / ${widget.chapter.pagesCount}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
              const SizedBox(height: 5),
              ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(
                value: (_currentPage + 1) / widget.chapter.pagesCount,
                minHeight: 3, backgroundColor: Colors.white12, color: const Color(0xFFB5A9FF))),
            ])),
            IconButton(onPressed: () => _movePage(1), color: Colors.white,
              icon: const Icon(LucideIcons.chevronRight)),
          ]),
        ),
      ),
    ),
  );
}

class _ChapterPage extends StatefulWidget {
  final Chapter chapter;
  final int pageIndex;
  final TransformationController controller;
  final VoidCallback onDoubleTap;
  const _ChapterPage({required this.chapter, required this.pageIndex, required this.controller, required this.onDoubleTap});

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
    if (oldWidget.chapter.path != widget.chapter.path || oldWidget.pageIndex != widget.pageIndex) {
      _page = _loadPage();
    }
  }

  Future<Uint8List?> _loadPage() async {
    final result = await readChapterPageBytes(widget.chapter, widget.pageIndex);
    if (!result.success) {
      final error = result.error.isNotEmpty ? result.error : 'Could not read chapter page.';
      if (mounted) await showAppErrorSheet(context, error, details: result.paylaod);
      throw StateError(error);
    }
    return result.paylaod as Uint8List;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _page,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text('${snapshot.error}', style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)));
      final bytes = snapshot.data;
      if (bytes == null) return const Center(child: CircularProgressIndicator());
      return GestureDetector(
        onDoubleTap: widget.onDoubleTap,
        child: InteractiveViewer(
          transformationController: widget.controller,
          minScale: 1,
          maxScale: 4,
          boundaryMargin: const EdgeInsets.all(48),
          child: Center(child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context) * 1.5).round(),
          )),
        ),
      );
    },
  );
}
