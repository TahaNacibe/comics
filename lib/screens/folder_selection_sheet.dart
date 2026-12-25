import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';

/// Shows the configured app-library folder and opens the platform folder picker.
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
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await userSelectDirectory();
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    if (result.error.isNotEmpty) {
      await showAppErrorSheet(context, result.error, details: result.paylaod);
      if (!mounted) return;
    }
    setState(() {
      _busy = false;
      if (result.error.isNotEmpty) _error = result.error;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'LIBRARY FOLDER',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      FutureBuilder<String>(
        future: _rootPath,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Text('COULD NOT LOAD THE CURRENT LIBRARY FOLDER.');
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.folder, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: SelectableText(
                    snapshot.data!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          );
        },
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _busy ? null : _selectFolder,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(LucideIcons.folderUp, size: 18),
        label: const Text('CHOOSE FOLDER'),
      ),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: const Text('CLOSE'),
      ),
    ],
  );
}

/// Opens the library-folder selector inside a floating bottom sheet.
Future<bool?> showFolderSelectionSheet(BuildContext context) =>
    showFloatingBottomSheet<bool>(
      context: context,
      builder: (context) => const FolderSelectionSheet(),
    );
