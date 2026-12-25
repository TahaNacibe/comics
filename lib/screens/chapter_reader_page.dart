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
  PageController? _pageController;
  final ValueNotifier<double> _zoomRequest = ValueNotifier<double>(1);
  final ValueNotifier<int> _resetZoomSignal = ValueNotifier<int>(0);
  int _currentPage = 0;
  double _zoom = 1;
  Future<void> _pendingSave = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _initialization = _initializeReader();
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _zoomRequest.dispose();
    _resetZoomSignal.dispose();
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
    setState(() {
      _currentPage = pageIndex;
      _zoom = 1;
    });
    _zoomRequest.value = 1;
    _resetZoomSignal.value++;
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
    _pageController?.animateToPage(target, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  void _setZoom(double value) {
    final next = value.clamp(1.0, 4.0).toDouble();
    setState(() => _zoom = next);
    _zoomRequest.value = next;
  }

  void _resetZoom() {
    setState(() => _zoom = 1);
    _zoomRequest.value = 1;
    _resetZoomSignal.value++;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(chapterTitle(widget.chapter.path), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
        Text('PAGE ${_currentPage + 1} OF ${widget.chapter.pagesCount}',
          style: const TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 0.8)),
      ]),
      actions: [
        IconButton(tooltip: 'Zoom out', onPressed: () => _setZoom(_zoom - 0.25),
          icon: const Icon(LucideIcons.minus, size: 19)),
        Center(child: Text('${(_zoom * 100).round()}%',
          style: const TextStyle(color: Colors.white70, fontSize: 11))),
        IconButton(tooltip: 'Zoom in', onPressed: () => _setZoom(_zoom + 0.25),
          icon: const Icon(LucideIcons.plus, size: 19)),
        IconButton(tooltip: 'Fit to screen', onPressed: _resetZoom,
          icon: const Icon(LucideIcons.maximize, size: 18)),
        const SizedBox(width: 3),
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
            key: ValueKey('${widget.chapter.path}-$index'),
            chapter: widget.chapter,
            pageIndex: index,
            zoomRequest: _zoomRequest,
            resetZoomSignal: _resetZoomSignal,
            onZoomChanged: (scale) {
              if (mounted && (scale - _zoom).abs() > 0.04) setState(() => _zoom = scale);
            },
            onDoubleTap: () => _setZoom(_zoom > 1.05 ? 1 : 2),
          ),
        );
      },
    ),
    bottomNavigationBar: widget.chapter.pagesCount == 0 ? null : SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 9),
        child: Row(children: [
          IconButton(onPressed: () => _movePage(-1), color: Colors.white70,
            icon: const Icon(LucideIcons.chevronLeft)),
          Expanded(child: Slider(
            value: (_currentPage + 1).toDouble(),
            min: 1,
            max: widget.chapter.pagesCount.toDouble().clamp(1.0, double.infinity).toDouble(),
            divisions: widget.chapter.pagesCount > 1 ? widget.chapter.pagesCount - 1 : null,
            activeColor: const Color(0xFFB7A7FF),
            inactiveColor: Colors.white24,
            onChanged: (value) => _pageController?.jumpToPage(value.round() - 1),
          )),
          SizedBox(
            width: 48,
            child: Text('${_currentPage + 1}/${widget.chapter.pagesCount}',
              textAlign: TextAlign.end,
              style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
          IconButton(onPressed: () => _movePage(1), color: Colors.white70,
            icon: const Icon(LucideIcons.chevronRight)),
        ]),
      ),
    ),
  );
}

class _ChapterPage extends StatefulWidget {
  final Chapter chapter;
  final int pageIndex;
  final ValueNotifier<double> zoomRequest;
  final ValueNotifier<int> resetZoomSignal;
  final ValueChanged<double> onZoomChanged;
  final VoidCallback onDoubleTap;

  const _ChapterPage({
    super.key,
    required this.chapter,
    required this.pageIndex,
    required this.zoomRequest,
    required this.resetZoomSignal,
    required this.onZoomChanged,
    required this.onDoubleTap,
  });

  @override
  State<_ChapterPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends State<_ChapterPage> {
  late Future<Uint8List?> _page;
  late final TransformationController _transformController;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _transformController = TransformationController();
    widget.zoomRequest.addListener(_applyRequestedZoom);
    widget.resetZoomSignal.addListener(_resetToFit);
    _page = _loadPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.zoomRequest.value != 1) _applyRequestedZoom();
    });
  }

  @override
  void didUpdateWidget(covariant _ChapterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomRequest != widget.zoomRequest) {
      oldWidget.zoomRequest.removeListener(_applyRequestedZoom);
      widget.zoomRequest.addListener(_applyRequestedZoom);
    }
    if (oldWidget.resetZoomSignal != widget.resetZoomSignal) {
      oldWidget.resetZoomSignal.removeListener(_resetToFit);
      widget.resetZoomSignal.addListener(_resetToFit);
    }
    if (oldWidget.chapter.path != widget.chapter.path || oldWidget.pageIndex != widget.pageIndex) {
      _page = _loadPage();
    }
  }

  @override
  void dispose() {
    widget.zoomRequest.removeListener(_applyRequestedZoom);
    widget.resetZoomSignal.removeListener(_resetToFit);
    _transformController.dispose();
    super.dispose();
  }

  void _resetToFit() {
    _transformController.value = Matrix4.identity();
    widget.onZoomChanged(1);
  }

  void _applyRequestedZoom() {
    final scale = widget.zoomRequest.value;
    final size = _viewportSize;
    if (size.isEmpty) return;
    final offset = (1 - scale) / 2;
    _transformController.value = Matrix4.identity()
      ..translate(size.width * offset, size.height * offset)
      ..scale(scale);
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
      return LayoutBuilder(
        builder: (context, constraints) {
          _viewportSize = constraints.biggest;
          return GestureDetector(
            onDoubleTap: widget.onDoubleTap,
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 1,
              maxScale: 4,
              boundaryMargin: const EdgeInsets.all(64),
              onInteractionUpdate: (_) => widget.onZoomChanged(_transformController.value.getMaxScaleOnAxis()),
              child: Center(child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                cacheWidth: (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context) * 1.5).round(),
              )),
            ),
          );
        },
      );
    },
  );
}
