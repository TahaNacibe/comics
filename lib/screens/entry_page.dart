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
              sliver: SliverList.separated(
                itemCount: _chapters.length,
                separatorBuilder: (_, _) => const SizedBox(height: 2),
                itemBuilder: (context, index) {
                  final chapter = _chapters[index];
                  return _ChapterTile(
                    key: ValueKey('${chapter.path}-$_progressRevision'),
                    entry: widget.entry,
                    chapter: chapter,
                    onTap: () => _openChapter(chapter),
                    onDelete: () => _deleteChapter(chapter),
                  );
                },
              ),
            ),
          ]),
    );
  }
}

class _ChapterTile extends StatefulWidget {
  final LiberaryEntry entry;
  final Chapter chapter;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _ChapterTile({super.key, required this.entry, required this.chapter, required this.onTap, required this.onDelete});
  @override
  State<_ChapterTile> createState() => _ChapterTileState();
}

class _ChapterTileState extends State<_ChapterTile> {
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
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        child: Row(children: [
          ChapterCover(chapter: widget.chapter, width: 48, height: 66,
            borderRadius: BorderRadius.circular(6)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(chapterTitle(widget.chapter.path), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500)),
            const SizedBox(height: 5),
            FutureBuilder<ResponseBlock>(
              future: _progress,
              builder: (context, snapshot) {
                final response = snapshot.data;
                if (snapshot.hasError || (response != null && !response.success)) {
                  final error = response?.error.isNotEmpty == true ? response!.error : 'Could not load reading progress.';
                  _reportProgressError(error, response?.paylaod ?? snapshot.error);
                  return const Text('Progress unavailable', style: TextStyle(fontSize: 11));
                }
                if (snapshot.connectionState != ConnectionState.done || response == null) {
                  return Text('${widget.chapter.pagesCount} pages', style: Theme.of(context).textTheme.bodySmall);
                }
                final progress = response.paylaod as ChapterReadingProgress?;
                if (progress == null) return Text('${widget.chapter.pagesCount} pages', style: Theme.of(context).textTheme.bodySmall);
                final status = progress.completed ? 'Completed' :
                  'Page ${progress.pageIndex + 1} of ${widget.chapter.pagesCount}';
                return Text('${widget.chapter.pagesCount} pages  ·  $status',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant));
              },
            ),
          ])),
          IconButton(tooltip: 'Delete chapter', onPressed: widget.onDelete,
            icon: const Icon(LucideIcons.trash2, size: 18)),
        ]),
      ),
    ),
  );
}
