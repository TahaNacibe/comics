import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/screens/archive_import_sheet.dart';
import 'package:luna_comics/screens/entry_page.dart';
import 'package:luna_comics/screens/folder_selection_sheet.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/widgets/chapter_cover.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

/// Displays library entries and provides import, refresh, and storage actions.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<LiberaryEntry> _entries = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLibrary();
  }

  Future<void> _loadLibrary({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final result = await loadLibraryEntries();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _entries = result.paylaod as List<LiberaryEntry>;
        _error = null;
      } else {
        _error = result.error.isNotEmpty
            ? result.error
            : 'COULD NOT LOAD THE LIBRARY.';
      }
    });
    if (!result.success && mounted) {
      await showAppErrorSheet(
        context,
        _error ?? 'COULD NOT LOAD THE LIBRARY.',
        details: result.paylaod,
      );
    }
  }

  Future<void> _showImport() async {
    final imported = await showArchiveImportSheet(context);
    if (imported == true) await _loadLibrary();
  }

  Future<void> _showFolderPicker() async {
    final changed = await showFolderSelectionSheet(context);
    if (changed == true) await _refreshLibrary();
  }

  Future<void> _openEntry(LiberaryEntry entry) async {
    final deleted = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => EntryPage(entry: entry)));
    if (deleted == true) await _loadLibrary();
  }

  Future<void> _refreshLibrary() async {
    final result = await refreshLibrary();
    if (!mounted) return;
    if (!result.success) {
      await showAppErrorSheet(
        context,
        result.error.isNotEmpty
            ? result.error
            : 'COULD NOT REFRESH THE LIBRARY.',
        details: result.paylaod,
      );
      return;
    }
    await _loadLibrary();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('MY LIBRARY'),
      actions: [
        IconButton(
          tooltip: 'Choose library folder',
          onPressed: _showFolderPicker,
          icon: const Icon(LucideIcons.folderOpen),
        ),
        IconButton(
          tooltip: 'Refresh library index',
          onPressed: _refreshLibrary,
          icon: const Icon(LucideIcons.refreshCw),
        ),
      ],
    ),
    body: _buildBody(),
    floatingActionButton: FloatingActionButton.small(
      tooltip: 'ADD COMIC',
      onPressed: _showImport,
      child: const Icon(LucideIcons.plus, size: 18),
    ),
  );

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.circleAlert, size: 26),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _loadLibrary,
                child: const Text('TRY AGAIN'),
              ),
            ],
          ),
        ),
      );
    }
    if (_entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _loadLibrary(showLoading: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            Icon(LucideIcons.library, size: 38),
            SizedBox(height: 10),
            Text('YOUR LIBRARY IS EMPTY', textAlign: TextAlign.center),
            SizedBox(height: 8),
            Text(
              'ADD A COMIC ARCHIVE TO GET STARTED.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _loadLibrary(showLoading: false),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 76),
        itemCount: _entries.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final entry = _entries[index];
          final firstChapter = entry.chapters.isEmpty
              ? null
              : entry.chapters.first;
          return Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.all(6),
              leading: firstChapter == null
                  ? const SizedBox(
                      width: 46,
                      height: 64,
                      child: Icon(LucideIcons.bookOpen, size: 22),
                    )
                  : ChapterCover(chapter: firstChapter, width: 46, height: 64),
              title: Text(
                entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${entry.chapters.length} CHAPTER${entry.chapters.length == 1 ? '' : 'S'}',
              ),
              trailing: const Icon(LucideIcons.chevronRight, size: 18),
              onTap: () => _openEntry(entry),
            ),
          );
        },
      ),
    );
  }
}
