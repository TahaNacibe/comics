import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/screens/archive_import_sheet.dart';
import 'package:luna_comics/screens/entry_page.dart';
import 'package:luna_comics/screens/folder_selection_sheet.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/widgets/chapter_cover.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<LiberaryEntry> _entries = const [];
  bool _loading = true;
  String? _error;
  String _query = '';

  List<LiberaryEntry> get _visibleEntries => _entries
      .where((entry) => entry.title.toLowerCase().contains(_query.trim().toLowerCase()))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _loadLibrary();
  }

  Future<void> _loadLibrary({bool showLoading = true}) async {
    if (showLoading) {
      setState(() { _loading = true; _error = null; });
    }
    final result = await loadLibraryEntries();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _entries = result.paylaod as List<LiberaryEntry>;
        _error = null;
      } else {
        _error = result.error.isNotEmpty ? result.error : 'Could not load your library.';
      }
    });
    if (!result.success && mounted) {
      await showAppErrorSheet(context, _error ?? 'Could not load your library.', details: result.paylaod);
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
    final deleted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EntryPage(entry: entry)),
    );
    if (deleted == true) await _loadLibrary();
  }

  Future<void> _refreshLibrary() async {
    final result = await refreshLibrary();
    if (!mounted) return;
    if (!result.success) {
      await showAppErrorSheet(context,
        result.error.isNotEmpty ? result.error : 'Could not refresh your library.',
        details: result.paylaod);
      return;
    }
    await _loadLibrary();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _visibleEntries;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Luna Comics'),
        actions: [
          IconButton(
            tooltip: 'Library folder',
            onPressed: _showFolderPicker,
            icon: const Icon(LucideIcons.folderOpen),
          ),
          IconButton(
            tooltip: 'Refresh library',
            onPressed: _refreshLibrary,
            icon: const Icon(LucideIcons.refreshCw),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: _buildBody(entries),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showImport,
        icon: const Icon(LucideIcons.plus, size: 19),
        label: const Text('Add comics'),
      ),
    );
  }

  Widget _buildBody(List<LiberaryEntry> entries) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.circleAlert, size: 30),
          const SizedBox(height: 14),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: _loadLibrary, child: const Text('Try again')),
        ]),
      ));
    }

    return RefreshIndicator(
      onRefresh: () => _loadLibrary(showLoading: false),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            sliver: SliverToBoxAdapter(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('YOUR COLLECTION', style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: const Color(0xFF777873), letterSpacing: 1.4, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('${_entries.length} ${_entries.length == 1 ? 'series' : 'series'}',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700, letterSpacing: -0.7)),
                const SizedBox(height: 18),
                TextField(
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search your library',
                    prefixIcon: const Icon(LucideIcons.search, size: 19),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFECECE9))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFECECE9))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF6558D3), width: 1.4)),
                  ),
                ),
              ],
            )),
          ),
          if (entries.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 76, height: 76,
                    decoration: BoxDecoration(color: const Color(0xFFEDEBFA), borderRadius: BorderRadius.circular(24)),
                    child: const Icon(LucideIcons.bookOpen, size: 32, color: Color(0xFF6558D3)),
                  ),
                  const SizedBox(height: 18),
                  Text(_query.isEmpty ? 'Your library is empty' : 'No comics found',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 7),
                  Text(_query.isEmpty ? 'Import a comic archive to get started.' : 'Try another title.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.black54),
                    textAlign: TextAlign.center),
                ]),
              )),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 112),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 210,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.67,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _LibraryCard(
                    entry: entries[index],
                    onTap: () => _openEntry(entries[index]),
                  ),
                  childCount: entries.length,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LibraryCard extends StatelessWidget {
  final LiberaryEntry entry;
  final VoidCallback onTap;
  const _LibraryCard({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cover = entry.chapters.isEmpty ? null : entry.chapters.first;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: cover == null
                      ? ColoredBox(color: const Color(0xFFECECE9), child: Icon(LucideIcons.bookOpen, size: 34, color: Colors.grey.shade500))
                      : ChapterCover(chapter: cover, width: double.infinity, height: double.infinity,
                          borderRadius: BorderRadius.circular(14)),
                  ),
                  Positioned(
                    right: 9, top: 9,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.68), borderRadius: BorderRadius.circular(20)),
                      child: Text('${entry.chapters.length} ch',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
            Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, height: 1.2)),
          ],
        ),
      ),
    );
  }
}
