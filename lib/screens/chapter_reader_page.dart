import 'dart:typed_data';

import 'package:archive/archive.dart';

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

  const ChapterReaderPage({
    super.key,
    required this.entry,
    required this.chapter,
  });

  @override
  State<ChapterReaderPage> createState() => _ChapterReaderPageState();
}

class _ChapterReaderPageState extends State<ChapterReaderPage> {
  late final Future<List<ArchiveFile>> _pagesFuture;
  late final Future<void> _initialization;
  PageController? _pageController;
  final ValueNotifier<double> _zoomRequest = ValueNotifier<double>(1);
  final ValueNotifier<int> _resetZoomSignal = ValueNotifier<int>(0);
  List<ArchiveFile> _pages = const [];
  int _pageCount = 0;
  int _currentPage = 0;
  int _lastPreloadCenter = -1;
  double _zoom = 1;
  Future<void> _pendingSave = Future<void>.value();

  @override
  void initState() {
    super.initState();
    // Decode the CBZ once. The previous reader reopened and decompressed the
    // entire archive for every page request, making later pages appear stuck.
    _pagesFuture = _loadPages();
    _initialization = _initializeReader();
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _zoomRequest.dispose();
    _resetZoomSignal.dispose();
    super.dispose();
  }

  Future<List<ArchiveFile>> _loadPages() => decodeChapterCbz(widget.chapter.path);

  Future<void> _initializeReader() async {
    final opened = await markChapterOpened(widget.entry, widget.chapter);
    if (!opened.success) {
      throw StateError(opened.error.isNotEmpty
          ? opened.error
          : 'Could not update reading progress.');
    }

    final saved = await getChapterProgress(widget.entry.path, widget.chapter.path);
    if (!saved.success) {
      throw StateError(saved.error.isNotEmpty
          ? saved.error
          : 'Could not load reading progress.');
    }

    _pages = await _pagesFuture;
    _pageCount = _pages.length;
    final progress = saved.paylaod as ChapterReadingProgress?;
    _currentPage = _pageCount == 0
        ? 0
        : (progress?.pageIndex ?? 0).clamp(0, _pageCount - 1).toInt();
    _pageController = PageController(initialPage: _currentPage);
  }

  Uint8List _pageBytesAt(int index) {
    final content = _pages[index].content;
    return content is Uint8List ? content : Uint8List.fromList(content as List<int>);
  }

  void _preloadNearbyPages(int centerIndex) {
    if (!mounted || _pages.isEmpty || _lastPreloadCenter == centerIndex) return;
    _lastPreloadCenter = centerIndex;
    final start = (centerIndex - 2).clamp(0, _pageCount - 1);
    final end = (centerIndex + 2).clamp(0, _pageCount - 1);

    for (var index = start; index <= end; index++) {
      if (index == centerIndex) continue;
      precacheImage(MemoryImage(_pageBytesAt(index)), context).catchError((_) {});
    }
  }

  void _onPageChanged(int pageIndex) {
    _preloadNearbyPages(pageIndex);
    setState(() {
      _currentPage = pageIndex;
      _zoom = 1;
    });
    _zoomRequest.value = 1;
    _resetZoomSignal.value++;

    _pendingSave = _pendingSave.then((_) async {
      final result = pageIndex == _pageCount - 1
          ? await markChapterCompleted(widget.entry, widget.chapter)
          : await saveChapterPosition(widget.entry, widget.chapter, pageIndex);
      if (!result.success && mounted) {
        await showAppErrorSheet(
          context,
          result.error.isNotEmpty
              ? result.error
              : 'Could not save reading progress.',
          details: result.paylaod,
        );
      }
    });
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

  void _movePage(int offset) {
    final target = _currentPage + offset;
    if (target < 0 || target >= _pageCount) return;
    _pageController?.animateToPage(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chapterTitle(widget.chapter.path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            _pageCount == 0 ? 'LOADING PAGES' : 'PAGE ${_currentPage + 1} OF $_pageCount',
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 10,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Zoom out',
          onPressed: () => _setZoom(_zoom - 0.25),
          icon: const Icon(LucideIcons.minus, size: 19),
        ),
        Center(
          child: Text(
            '${(_zoom * 100).round()}%',
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ),
        IconButton(
          tooltip: 'Zoom in',
          onPressed: () => _setZoom(_zoom + 0.25),
          icon: const Icon(LucideIcons.plus, size: 19),
        ),
        IconButton(
          tooltip: 'Fit to screen',
          onPressed: _resetZoom,
          icon: const Icon(LucideIcons.maximize, size: 18),
        ),
        const SizedBox(width: 3),
      ],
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.imageOff, color: Colors.white54, size: 30),
                  const SizedBox(height: 12),
                  const Text(
                    'Could not load this chapter.',
                    style: TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${snapshot.error}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        }
        if (_pageCount == 0) {
          return const Center(
            child: Text(
              'This chapter has no readable pages.',
              style: TextStyle(color: Colors.white),
            ),
          );
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _preloadNearbyPages(_currentPage);
        });

        return Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              // Let the image receive drag gestures while zoomed. At fit scale,
              // horizontal swipes continue to navigate between pages.
              physics: _zoom > 1.05
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: _pageCount,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) => _ChapterPage(
                key: ValueKey('${widget.chapter.path}-$index'),
                bytes: _pageBytesAt(index),
                zoomRequest: _zoomRequest,
                resetZoomSignal: _resetZoomSignal,
                onZoomChanged: (scale) {
                  if (mounted && (scale - _zoom).abs() > 0.04) {
                    setState(() => _zoom = scale);
                  }
                },
                onDoubleTap: () => _setZoom(_zoom > 1.05 ? 1 : 2),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: _ReaderPageScrubber(
                  currentPage: _currentPage,
                  pageCount: _pageCount,
                  onPageChanged: (page) => _pageController?.jumpToPage(page),
                  onPrevious: () => _movePage(-1),
                  onNext: () => _movePage(1),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _ReaderPageScrubber extends StatelessWidget {
  final int currentPage;
  final int pageCount;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const _ReaderPageScrubber({
    required this.currentPage,
    required this.pageCount,
    required this.onPageChanged,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 360),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xE8202024),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: currentPage > 0 ? onPrevious : null,
          color: Colors.white70,
          icon: const Icon(LucideIcons.chevronLeft, size: 18),
        ),
        SizedBox(
          width: 150,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: (currentPage + 1).toDouble(),
              min: 1,
              max: pageCount.toDouble(),
              divisions: pageCount > 1 ? pageCount - 1 : null,
              activeColor: const Color(0xFFB7A7FF),
              inactiveColor: Colors.white24,
              onChanged: pageCount > 1
                  ? (value) => onPageChanged(value.round() - 1)
                  : null,
            ),
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            '${currentPage + 1}/$pageCount',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 10),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: currentPage < pageCount - 1 ? onNext : null,
          color: Colors.white70,
          icon: const Icon(LucideIcons.chevronRight, size: 18),
        ),
      ],
    ),
  );
}

class _ChapterPage extends StatefulWidget {
  final List<int> bytes;
  final ValueNotifier<double> zoomRequest;
  final ValueNotifier<int> resetZoomSignal;
  final ValueChanged<double> onZoomChanged;
  final VoidCallback onDoubleTap;

  const _ChapterPage({
    super.key,
    required this.bytes,
    required this.zoomRequest,
    required this.resetZoomSignal,
    required this.onZoomChanged,
    required this.onDoubleTap,
  });

  @override
  State<_ChapterPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends State<_ChapterPage> {
  late final TransformationController _transformController;
  late Uint8List _imageBytes;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _transformController = TransformationController();
    _imageBytes = widget.bytes is Uint8List
        ? widget.bytes as Uint8List
        : Uint8List.fromList(widget.bytes);
    widget.zoomRequest.addListener(_applyRequestedZoom);
    widget.resetZoomSignal.addListener(_resetToFit);
  }

  @override
  void didUpdateWidget(covariant _ChapterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      _imageBytes = widget.bytes is Uint8List
          ? widget.bytes as Uint8List
          : Uint8List.fromList(widget.bytes);
    }
    if (oldWidget.zoomRequest != widget.zoomRequest) {
      oldWidget.zoomRequest.removeListener(_applyRequestedZoom);
      widget.zoomRequest.addListener(_applyRequestedZoom);
    }
    if (oldWidget.resetZoomSignal != widget.resetZoomSignal) {
      oldWidget.resetZoomSignal.removeListener(_resetToFit);
      widget.resetZoomSignal.addListener(_resetToFit);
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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _viewportSize = constraints.biggest;
      return GestureDetector(
        onDoubleTap: widget.onDoubleTap,
        child: InteractiveViewer(
          panEnabled: true,
          scaleEnabled: true,
          transformationController: _transformController,
          minScale: 1,
          maxScale: 4,
          boundaryMargin: const EdgeInsets.all(64),
          onInteractionUpdate: (_) => widget.onZoomChanged(
            _transformController.value.getMaxScaleOnAxis(),
          ),
          child: Center(
            child: Image.memory(
              _imageBytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              cacheWidth: (constraints.maxWidth *
                      MediaQuery.devicePixelRatioOf(context) *
                      1.5)
                  .round(),
              errorBuilder: (_, _, error) => Center(
                child: Text(
                  'Image could not be displayed.\\n$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
