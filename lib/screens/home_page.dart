import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/screens/archive_import_sheet.dart';
import 'package:luna_comics/screens/entry_page.dart';
import 'package:luna_comics/screens/folder_selection_sheet.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/services/category_manager.dart';
import 'package:luna_comics/widgets/chapter_cover.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<LiberaryEntry> _entries = const [];
  List<LibraryCategory> _categories = const [];
  String? _selectedCategoryId;
  bool _loading = true;
  String? _error;
  String _query = '';
  bool _searchVisible = false;

  List<LiberaryEntry> get _visibleEntries => _entries.where((entry) {
    final matchesQuery = entry.title.toLowerCase().contains(_query.trim().toLowerCase());
    if (!matchesQuery || _selectedCategoryId == null) return matchesQuery;
    final matches = _categories.where((item) => item.id == _selectedCategoryId);
    return matches.isNotEmpty && matches.first.entryPaths.contains(entry.path);
  }).toList(growable: false);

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
    final categoryResult = await loadLibraryCategories();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _entries = result.paylaod as List<LiberaryEntry>;
        if (categoryResult.success) _categories = categoryResult.paylaod as List<LibraryCategory>;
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

  Future<void> _createCategory() async {
    final name = await showFloatingBottomSheet<String>(context: context, builder: (_) => const _CategoryNameSheet());
    if (name == null || !mounted) return;
    final result = await createLibraryCategory(name);
    if (!mounted) return;
    if (!result.success) { await showAppErrorSheet(context, result.error, details: result.paylaod); return; }
    await _loadLibrary(showLoading: false);
    final created = result.paylaod as LibraryCategory;
    if (mounted) setState(() => _selectedCategoryId = created.id);
  }

  Future<void> _manageEntryCategories(LiberaryEntry entry) async {
    final selected = await showFloatingBottomSheet<Set<String>>(
      context: context,
      builder: (_) => _CategoryPickerSheet(
        categories: _categories,
        initiallySelected: _categories.where((item) => item.entryPaths.contains(entry.path)).map((item) => item.id).toSet(),
      ),
    );
    if (selected == null || !mounted) return;
    final result = await setEntryCategories(entry.path, selected);
    if (!mounted) return;
    if (!result.success) { await showAppErrorSheet(context, result.error, details: result.paylaod); return; }
    await _loadLibrary(showLoading: false);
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
        title: const Text('Library'),
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: () => setState(() {
              _searchVisible = !_searchVisible;
              if (!_searchVisible) _query = '';
            }),
            icon: Icon(_searchVisible ? LucideIcons.x : LucideIcons.search),
          ),
          IconButton(
            tooltip: 'Choose library folder',
            onPressed: _showFolderPicker,
            icon: const Icon(LucideIcons.folderOpen),
          ),
          IconButton(
            tooltip: 'Refresh library',
            onPressed: _refreshLibrary,
            icon: const Icon(LucideIcons.refreshCw),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildBody(entries),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Import comic archive',
        onPressed: _showImport,
        child: const Icon(LucideIcons.plus),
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
          if (!_searchVisible)
            SliverToBoxAdapter(child: SizedBox(height: 48, child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12), scrollDirection: Axis.horizontal,
              children: [
                Padding(padding: const EdgeInsets.only(right: 7), child: ChoiceChip(
                  label: const Text('All'), selected: _selectedCategoryId == null,
                  onSelected: (_) => setState(() => _selectedCategoryId = null))),
                ..._categories.map((category) => Padding(padding: const EdgeInsets.only(right: 7), child: ChoiceChip(
                  label: Text('${category.name}  ·  ${category.entryPaths.length}'),
                  selected: _selectedCategoryId == category.id,
                  onSelected: (_) => setState(() => _selectedCategoryId = category.id)))),
                ActionChip(avatar: const Icon(LucideIcons.plus, size: 16), label: const Text('New category'), onPressed: _createCategory),
              ],
            ))),
          if (_searchVisible)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              sliver: SliverToBoxAdapter(
                child: TextField(
                  autofocus: true,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search titles',
                    prefixIcon: Icon(LucideIcons.search, size: 19),
                    isDense: true,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              sliver: SliverToBoxAdapter(
                child: Row(children: [
                  Text('${_entries.length} titles',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const Spacer(),
                  const Icon(LucideIcons.layoutGrid, size: 17, color: Color(0xFFAAAAB3)),
                  const SizedBox(width: 6),
                  Text('Library', style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
              ),
            ),
          if (entries.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(LucideIcons.library, size: 42,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(height: 16),
                  Text(_query.isEmpty ? 'Your library is empty' : 'No titles found',
                    style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(_query.isEmpty ? 'Import CBZ or CBR archives to start reading.' : 'Try a different search.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  if (_query.isEmpty) ...[
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: _showImport,
                      icon: const Icon(LucideIcons.plus, size: 18),
                      label: const Text('Import archive'),
                    ),
                  ],
                ]),
              )),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final columns = width >= 900 ? 6 : width >= 650 ? 5 : width >= 430 ? 4 : 3;
                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.57,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _LibraryCard(
                        entry: entries[index],
                        onTap: () => _openEntry(entries[index]),
                        onManageCategories: () => _manageEntryCategories(entries[index]),
                      ),
                      childCount: entries.length,
                    ),
                  );
                },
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
  final VoidCallback onManageCategories;
  const _LibraryCard({required this.entry, required this.onTap, required this.onManageCategories});

  @override
  Widget build(BuildContext context) {
    final cover = entry.chapters.isEmpty ? null : entry.chapters.first;
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: cover == null
                      ? ColoredBox(
                          color: colors.surfaceContainerHighest,
                          child: Icon(LucideIcons.bookOpen, size: 30, color: colors.onSurfaceVariant))
                      : ChapterCover(
                          chapter: cover,
                          width: double.infinity,
                          height: double.infinity,
                          borderRadius: BorderRadius.circular(8),
                        ),
                  ),
                  Positioned(left: 3, top: 3, child: Material(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(20),
                    child: IconButton(tooltip: 'Add to categories', visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32), padding: EdgeInsets.zero,
                      onPressed: onManageCategories,
                      icon: const Icon(LucideIcons.folderPlus, size: 16, color: Colors.white)),
                  )),
                  Positioned(
                    right: 5,
                    top: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Text('${entry.chapters.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(entry.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.onSurface,
                height: 1.18,
                fontWeight: FontWeight.w500,
              )),
          ],
        ),
      ),
    );
  }
}


class _CategoryNameSheet extends StatefulWidget {
  const _CategoryNameSheet();
  @override
  State<_CategoryNameSheet> createState() => _CategoryNameSheetState();
}
class _CategoryNameSheetState extends State<_CategoryNameSheet> {
  final _controller = TextEditingController();
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
    const SheetHeading(title: 'New category', subtitle: 'Create a collection for your comics.'),
    const SizedBox(height: 16),
    TextField(controller: _controller, autofocus: true, textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(hintText: 'Category name'),
      onSubmitted: (_) => Navigator.pop(context, _controller.text.trim())),
    const SizedBox(height: 14),
    SizedBox(width: double.infinity, child: FilledButton(
      onPressed: () { final name = _controller.text.trim(); if (name.isNotEmpty) Navigator.pop(context, name); },
      child: const Text('Create category'))),
  ]);
}

class _CategoryPickerSheet extends StatefulWidget {
  final List<LibraryCategory> categories;
  final Set<String> initiallySelected;
  const _CategoryPickerSheet({required this.categories, required this.initiallySelected});
  @override
  State<_CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}
class _CategoryPickerSheetState extends State<_CategoryPickerSheet> {
  late final Set<String> _selected = {...widget.initiallySelected};
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
    const SheetHeading(title: 'Organize comic', subtitle: 'Choose every category this title belongs to.'),
    const SizedBox(height: 10),
    if (widget.categories.isEmpty)
      const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: Text('Create a category first.')))
    else
      Flexible(child: ListView(shrinkWrap: true, children: widget.categories.map((category) => CheckboxListTile(
        contentPadding: EdgeInsets.zero, dense: true, title: Text(category.name),
        value: _selected.contains(category.id),
        onChanged: (checked) => setState(() { if (checked == true) { _selected.add(category.id); } else { _selected.remove(category.id); } }),
      )).toList())),
    const SizedBox(height: 10),
    SizedBox(width: double.infinity, child: FilledButton(
      onPressed: () => Navigator.pop(context, _selected), child: const Text('Save categories'))),
  ]);
}
