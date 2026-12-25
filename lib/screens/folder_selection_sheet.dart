import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

class FolderSelectionSheet extends StatefulWidget {
  const FolderSelectionSheet({super.key});

  @override
  State<FolderSelectionSheet> createState() => _FolderSelectionSheetState();
}

class _FolderSelectionSheetState extends State<FolderSelectionSheet> {
  late Future<String> _rootPath;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rootPath = getLibraryRootPath();
  }

  Future<void> _selectFolder() async {
    setState(() { _busy = true; _error = null; });
    final result = await userSelectDirectory();
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    if (result.error.isNotEmpty) {
      setState(() => _error = result.error);
    } else {
      setState(() => _busy = false);
    }
    if (result.error.isNotEmpty) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetHeading(
        title: 'Library location',
        subtitle: 'Choose where your comic archives are stored.',
        trailing: IconButton(
          tooltip: 'Close',
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          icon: const Icon(LucideIcons.x, size: 19),
        ),
      ),
      const SizedBox(height: 18),
      FutureBuilder<String>(
        future: _rootPath,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const SheetInfoCard(
              icon: LucideIcons.folderX,
              title: 'Location unavailable',
              subtitle: 'The current library folder could not be read.',
            );
          }
          if (!snapshot.hasData) {
            return const LinearProgressIndicator();
          }
          return Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.folder, size: 19),
                const SizedBox(width: 10),
                Expanded(child: SelectableText(
                  snapshot.data!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4),
                )),
              ],
            ),
          );
        },
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
      const SizedBox(height: 18),
      FilledButton.icon(
        onPressed: _busy ? null : _selectFolder,
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(LucideIcons.folderOpen, size: 18),
        label: Text(_busy ? 'Opening folder picker…' : 'Choose folder'),
      ),
      const SizedBox(height: 4),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
    ],
  );
}

Future<bool?> showFolderSelectionSheet(BuildContext context) =>
    showFloatingBottomSheet<bool>(
      context: context,
      builder: (_) => const FolderSelectionSheet(),
    );
