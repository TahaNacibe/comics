import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/chapter_reading_progress.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/chapter_title.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/screens/chapter_reader_page.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/services/progress_manager.dart';
import 'package:luna_comics/widgets/chapter_cover.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

class EntryPage extends StatefulWidget {
  final LiberaryEntry entry;
  const EntryPage({super.key, required this.entry});
  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  late List<Chapter> _chapters;
  int _progressRevision = 0;

  @override
  void initState() {
    super.initState();
    _chapters = [...widget.entry.chapters]..sort((a, b) => compareChapterPaths(a.path, b.path));
  }

  Future<bool> _confirm(String title, String message, String action) async =>
    await showFloatingBottomSheet<bool>(context: context, builder: (_) => ConfirmActionSheet(
      title: title, message: message, confirmLabel: action, icon: LucideIcons.trash2)) ?? false;

  Future<void> _deleteEntry() async {
    final confirmed = await _confirm('Delete series?', 'The series, all chapter files, and reading progress will be removed.', 'Delete series');
    if (!confirmed || !mounted) return;
    final result = await deleteLibraryEntry(widget.entry);
    if (!mounted) return;
    if (!result.success) { await _showError(result); return; }
    Navigator.pop(context, true);
  }

  Future<void> _deleteChapter(Chapter chapter) async {
    final name = chapterTitle(chapter.path);
    final confirmed = await _confirm('Delete chapter?', '$name and its reading progress will be removed.', 'Delete chapter');
    if (!confirmed || !mounted) return;
    final result = await deleteLibraryChapter(widget.entry, chapter);
    if (!mounted) return;
    if (!result.success) { await _showError(result); return; }
    final remaining = _chapters.where((item) => item.path != chapter.path).toList(growable: false);
    if (remaining.isEmpty) { Navigator.pop(context, true); return; }
    setState(() => _chapters = remaining);
  }

  Future<void> _showError(ResponseBlock result) => showAppErrorSheet(
    context, result.error.isNotEmpty ? result.error : 'The action failed.', details: result.paylaod);

  Future<void> _openChapter(Chapter chapter) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ChapterReaderPage(entry: widget.entry, chapter: chapter)));
    if (mounted) setState(() => _progressRevision++);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Delete series', onPressed: _deleteEntry,
            icon: const Icon(LucideIcons.trash2, size: 19)),
          const SizedBox(width: 4),
        ],
      ),
      body: _chapters.isEmpty
        ? const Center(child: Text('This series has no chapters.'))
        : CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
              sliver: SliverToBoxAdapter(child: Row(children: [
                Text('${_chapters.length} chapters',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                const Spacer(),
                Text('READING ORDER',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant, letterSpacing: 1)),
              ])),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final columns = width >= 1000 ? 6 : width >= 760 ? 5 : width >= 560 ? 4 : width >= 380 ? 3 : 2;
                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.62,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final chapter = _chapters[index];
                        return _ChapterCard(
                          key: ValueKey('\${chapter.path}-$_progressRevision'),
                          entry: widget.entry,
                          chapter: chapter,
                          onTap: () => _openChapter(chapter),
                          onDelete: () => _deleteChapter(chapter),
                        );
                      },
                      childCount: _chapters.length,
                    ),
                  );
                },
              ),
            ),
          ]),
    );
  }
}

class _ChapterCard extends StatefulWidget {
  final LiberaryEntry entry;
  final Chapter chapter;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ChapterCard({
    super.key,
    required this.entry,
    required this.chapter,
    required this.onTap,
    required this.onDelete,
  });

  @override
  State<_ChapterCard> createState() => _ChapterCardState();
}

class _ChapterCardState extends State<_ChapterCard> {
  late Future<ResponseBlock> _progress;
  bool _errorSheetQueued = false;

  @override
  void initState() {
    super.initState();
    _progress = getChapterProgress(widget.entry.path, widget.chapter.path);
  }

  void _reportProgressError(String error, Object? details) {
    if (_errorSheetQueued) return;
    _errorSheetQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await showAppErrorSheet(context, error, details: details);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ChapterCover(
                    chapter: widget.chapter,
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: BorderRadius.zero,
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(20),
                      child: IconButton(
                        tooltip: 'Delete chapter',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                        padding: EdgeInsets.zero,
                        onPressed: widget.onDelete,
                        icon: const Icon(LucideIcons.trash2, size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                  FutureBuilder<ResponseBlock>(
                    future: _progress,
                    builder: (context, snapshot) {
                      final response = snapshot.data;
                      if (snapshot.hasError || (response != null && !response.success)) {
                        final error = response?.error.isNotEmpty == true
                            ? response!.error
                            : 'Could not load reading progress.';
                        _reportProgressError(error, response?.paylaod ?? snapshot.error);
                        return const SizedBox.shrink();
                      }
                      if (snapshot.connectionState != ConnectionState.done || response == null) {
                        return const SizedBox.shrink();
                      }
                      final progress = response.paylaod as ChapterReadingProgress?;
                      if (progress == null) return const SizedBox.shrink();
                      return Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          color: Colors.black.withValues(alpha: 0.72),
                          child: Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    minHeight: 4,
                                    value: progress.completed
                                        ? 1
                                        : ((progress.pageIndex + 1) / widget.chapter.pagesCount)
                                            .clamp(0.0, 1.0),
                                    backgroundColor: Colors.white24,
                                    color: progress.completed ? Colors.greenAccent : Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                progress.completed
                                    ? 'Done'
                                    : '\${progress.pageIndex + 1}/\${widget.chapter.pagesCount}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chapterTitle(widget.chapter.path),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '\${widget.chapter.pagesCount} pages',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
