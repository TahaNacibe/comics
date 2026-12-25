import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/core/models/chapter_reading_progress.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/screens/chapter_reader_page.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/services/progress_manager.dart';
import 'package:luna_comics/widgets/chapter_cover.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';
import 'package:path/path.dart' as p;

/// Shows an entry's chapters and lets the user read or delete them.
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
    _chapters = widget.entry.chapters;
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showFloatingBottomSheet<bool>(
        context: context,
        builder: (_) => ConfirmActionSheet(
          title: title,
          message: message,
          confirmLabel: action,
          icon: LucideIcons.trash2,
        ),
      ) ??
      false;

  Future<void> _deleteEntry() async {
    final confirmed = await _confirm(
      'DELETE ENTRY?',
      'THE ENTRY, ALL ITS CHAPTER FILES, AND ITS READING PROGRESS WILL BE REMOVED.',
      'DELETE ENTRY',
    );
    if (!confirmed || !mounted) return;

    final result = await deleteLibraryEntry(widget.entry);
    if (!mounted) return;
    if (!result.success) {
      await _showError(result);
      return;
    }
    Navigator.pop(context, true);
  }

  Future<void> _deleteChapter(Chapter chapter) async {
    final chapterName = p.basenameWithoutExtension(chapter.path);
    final confirmed = await _confirm(
      'DELETE CHAPTER?',
      '$chapterName AND ITS READING PROGRESS WILL BE REMOVED.',
      'DELETE CHAPTER',
    );
    if (!confirmed || !mounted) return;

    final result = await deleteLibraryChapter(widget.entry, chapter);
    if (!mounted) return;
    if (!result.success) {
      await _showError(result);
      return;
    }
    final remaining = _chapters
        .where((item) => item.path != chapter.path)
        .toList(growable: false);
    if (remaining.isEmpty) {
      Navigator.pop(context, true);
      return;
    }
    setState(() => _chapters = remaining);
  }

  Future<void> _showError(ResponseBlock result) => showAppErrorSheet(
    context,
    result.error.isNotEmpty ? result.error : 'THE ACTION FAILED.',
    details: result.paylaod,
  );

  Future<void> _openChapter(Chapter chapter) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            ChapterReaderPage(entry: widget.entry, chapter: chapter),
      ),
    );
    if (mounted) setState(() => _progressRevision++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.entry.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        IconButton(
          tooltip: 'Delete entry',
          onPressed: _deleteEntry,
          icon: const Icon(LucideIcons.trash2, size: 18),
        ),
      ],
    ),
    body: _chapters.isEmpty
        ? const Center(child: Text('THIS ENTRY HAS NO CHAPTERS.'))
        : ListView.separated(
            padding: const EdgeInsets.all(10),
            itemCount: _chapters.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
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
  );
}

class _ChapterTile extends StatefulWidget {
  final LiberaryEntry entry;
  final Chapter chapter;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ChapterTile({
    super.key,
    required this.entry,
    required this.chapter,
    required this.onTap,
    required this.onDelete,
  });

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
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      leading: ChapterCover(chapter: widget.chapter, width: 46, height: 64),
      title: Text(
        p.basenameWithoutExtension(widget.chapter.path),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: FutureBuilder<ResponseBlock>(
        future: _progress,
        builder: (context, snapshot) {
          final response = snapshot.data;
          if (snapshot.hasError || (response != null && !response.success)) {
            final error = response?.error.isNotEmpty == true
                ? response!.error
                : 'COULD NOT LOAD CHAPTER READING PROGRESS.';
            _reportProgressError(error, response?.paylaod ?? snapshot.error);
            return const Text('READING PROGRESS UNAVAILABLE');
          }
          if (snapshot.connectionState != ConnectionState.done ||
              response == null) {
            return Text('${widget.chapter.pagesCount} PAGES');
          }
          final progress = response.paylaod as ChapterReadingProgress?;
          if (progress == null) {
            return Text('${widget.chapter.pagesCount} PAGES');
          }
          final status = progress.completed
              ? 'COMPLETED'
              : 'PAGE ${progress.pageIndex + 1} OF ${widget.chapter.pagesCount}';
          return Text('${widget.chapter.pagesCount} PAGES  •  $status');
        },
      ),
      trailing: IconButton(
        tooltip: 'Delete chapter',
        onPressed: widget.onDelete,
        icon: const Icon(LucideIcons.trash2, size: 18),
      ),
      onTap: widget.onTap,
    ),
  );
}
