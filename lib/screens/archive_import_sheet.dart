import 'dart:async';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/library_import_progress.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/services/liberary_manager.dart';
import 'package:luna_comics/services/zip_manager.dart';
import 'package:luna_comics/widgets/floating_bottom_sheet.dart';
import 'package:path/path.dart' as p;

/// Presents archive selection, preview, progress, and import completion.
class ArchiveImportSheet extends StatefulWidget {
  const ArchiveImportSheet({super.key});

  @override
  State<ArchiveImportSheet> createState() => _ArchiveImportSheetState();
}

class _ArchiveImportSheetState extends State<ArchiveImportSheet> {
  PlatformFile? _file;
  Archive? _archive;
  List<String> _chapterNames = const [];
  int _pageCount = 0;
  LibraryImportProgress? _progress;
  StreamSubscription<LibraryImportProgress>? _progressSubscription;
  bool _busy = false;
  bool _complete = false;
  bool _failureShown = false;
  int? _failureStepIndex;
  int _activeStep = 0;
  String? _error;

  @override
  void dispose() {
    _progressSubscription?.cancel();
    super.dispose();
  }

  Future<void> _selectArchive() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    final selected = await selectCompressedFile();
    if (!mounted) return;
    if (!selected.success) {
      final cancelled = selected.error.startsWith('NO FILE WAS SELCTED');
      setState(() {
        _busy = false;
        _error = cancelled || selected.error.isEmpty ? null : selected.error;
      });
      if (!cancelled && selected.error.isNotEmpty) {
        await showAppErrorSheet(
          context,
          selected.error,
          details: selected.paylaod,
        );
      }
      return;
    }

    final file = selected.paylaod as PlatformFile;
    final decoded = await unzipTargetItem(file);
    if (!mounted) return;
    if (!decoded.success) {
      final error = decoded.error.isNotEmpty
          ? decoded.error
          : decoded.message.isNotEmpty
          ? decoded.message
          : 'COULD NOT READ ARCHIVE.';
      setState(() {
        _busy = false;
        _error = error;
      });
      await showAppErrorSheet(context, error, details: decoded.paylaod);
      return;
    }

    final archive = decoded.paylaod as Archive;
    final groups = <String, int>{};
    var pageCount = 0;
    for (final item in archive.files.where((item) => item.isFile)) {
      final extension = p.extension(item.name).toLowerCase();
      if (!const {
        '.avif',
        '.bmp',
        '.gif',
        '.jpeg',
        '.jpg',
        '.png',
        '.webp',
      }.contains(extension)) {
        continue;
      }

      pageCount++;
      final components = item.name.replaceAll('\\', '/').split('/');
      final chapterFolder = components.length > 1
          ? components.sublist(0, components.length - 1).join('/')
          : '.';
      groups.update(chapterFolder, (count) => count + 1, ifAbsent: () => 1);
    }

    setState(() {
      _file = file;
      _archive = archive;
      _chapterNames = groups.keys
          .map(
            (folder) => folder == '.'
                ? p.basenameWithoutExtension(file.name)
                : p.basename(folder),
          )
          .toList(growable: false);
      _pageCount = pageCount;
      _busy = false;
      _error = pageCount == 0 ? 'NO READABLE IMAGE PAGES WERE FOUND.' : null;
    });
    if (pageCount == 0) {
      await showAppErrorSheet(
        context,
        'NO READABLE IMAGE PAGES WERE FOUND.',
        details: file.name,
      );
    }
  }

  Future<void> _startImport() async {
    final file = _file;
    final archive = _archive;
    if (file == null || archive == null) return;

    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
      _failureShown = false;
      _failureStepIndex = null;
      _activeStep = 0;
    });

    try {
      final operation = startLibraryImport(file, decodedArchive: archive);
      _progressSubscription = operation.progress.listen(
        (progress) {
          if (mounted) {
            setState(() {
              _progress = progress;
              if (progress.stage != 'FAILED') {
                _activeStep = _stepIndex(progress.stage);
              }
            });
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          unawaited(_reportImportFailure(error.toString(), stackTrace));
        },
      );
      final result = await operation.result;
      if (!mounted) return;
      if (!result.success) {
        await _reportImportFailure(
          result.error.isNotEmpty
              ? result.error
              : result.message.isNotEmpty
              ? result.message
              : 'IMPORT FAILED.',
          result.paylaod,
        );
        return;
      }

      setState(() {
        _busy = false;
        _complete = true;
        _progress = LibraryImportProgress(
          completedPages: _pageCount,
          totalPages: _pageCount,
          currentChapter: '',
          stage: 'COMPLETE',
        );
      });
    } catch (error, stackTrace) {
      await _reportImportFailure(
        'LIBRARY IMPORT FAILED.',
        '$error\n$stackTrace',
      );
    }
  }

  Future<void> _reportImportFailure(String message, Object? details) async {
    if (!mounted || _failureShown) return;
    final previous = _progress;
    _failureStepIndex = _activeStep;
    setState(() {
      _busy = false;
      _complete = false;
      _error = message;
      _progress = LibraryImportProgress(
        completedPages: previous?.completedPages ?? 0,
        totalPages: previous?.totalPages ?? 0,
        currentChapter: previous?.currentChapter ?? '',
        stage: 'FAILED',
      );
      _failureShown = true;
    });
    await showAppErrorSheet(context, message, details: details);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              _complete ? 'IMPORT COMPLETE' : 'ADD TO LIBRARY',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (!_busy)
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context, _complete),
              icon: const Icon(LucideIcons.x, size: 18),
            ),
        ],
      ),
      Flexible(
        child: SingleChildScrollView(
          child: _complete ? _buildComplete() : _buildCurrentStage(),
        ),
      ),
    ],
  );

  Widget _buildCurrentStage() {
    if (_busy && _file == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_busy) return _buildProgress();
    if (_file == null || _archive == null) return _buildChoose();
    if (_error != null) return _buildError();
    return _buildPreview();
  }

  Widget _buildChoose() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      const Icon(LucideIcons.archive, size: 28),
      const SizedBox(height: 8),
      const Text(
        'CHOOSE A COMIC ARCHIVE TO PREVIEW ITS CHAPTERS BEFORE IMPORTING.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: _busy ? null : _selectArchive,
        icon: const Icon(LucideIcons.folderOpen, size: 18),
        label: const Text('SELECT ARCHIVE'),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
    ],
  );

  Widget _buildPreview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(LucideIcons.archive, size: 19),
        title: Text(p.basenameWithoutExtension(_file!.name)),
        subtitle: Text('$_pageCount PAGES'),
      ),
      const Divider(),
      Text(
        '${_chapterNames.length} CHAPTER${_chapterNames.length == 1 ? '' : 'S'} FOUND',
        style: Theme.of(context).textTheme.labelLarge,
      ),
      const SizedBox(height: 6),
      ..._chapterNames
          .take(6)
          .map(
            (name) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Icon(LucideIcons.bookOpen, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
      if (_chapterNames.length > 6)
        Text('AND ${_chapterNames.length - 6} MORE'),
      const SizedBox(height: 10),
      Text(
        'PAGES WILL BE STORED IN CBZ CHAPTER FILES IN THE APP LIBRARY.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: _startImport, child: const Text('IMPORT')),
      TextButton(
        onPressed: _selectArchive,
        child: const Text('CHOOSE A DIFFERENT ARCHIVE'),
      ),
    ],
  );

  Widget _buildProgress() {
    final progress = _progress;
    final failed = progress?.stage == 'FAILED';
    final activeStep = failed ? _activeStep : _stepIndex(progress?.stage);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _buildImportSteps(activeStep: activeStep, failed: failed),
        if (activeStep == 1 && !failed) _buildPageProgress(progress),
        const SizedBox(height: 8),
      ],
    );
  }

  static const _importSteps = [
    'PREPARE ARCHIVE',
    'PACKAGE CHAPTERS',
    'SAVE LIBRARY INDEX',
    'COMPLETE',
  ];

  int _stepIndex(String? stage) => switch (stage) {
    'PROCESSING PAGES' => 1,
    'SAVING INDEX' => 2,
    'COMPLETE' => 3,
    _ => 0,
  };

  Widget _buildImportSteps({
    required int activeStep,
    bool complete = false,
    bool failed = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var index = 0; index < _importSteps.length; index++)
        _buildImportStep(
          index,
          activeStep,
          complete: complete,
          failed: failed,
        ),
    ],
  );

  Widget _buildImportStep(
    int index,
    int activeStep, {
    required bool complete,
    required bool failed,
  }) {
    final isDone = complete || index < activeStep;
    final isCurrent = !complete && index == activeStep;
    final color = isDone
        ? Theme.of(context).colorScheme.primary
        : isCurrent && failed
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.outlineVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: isDone || isCurrent
                  ? null
                  : Border.all(color: color),
              color: isDone ? color : Colors.transparent,
            ),
            child: isDone
                ? const Icon(LucideIcons.check, size: 15, color: Colors.white)
                : isCurrent && failed
                ? Icon(LucideIcons.x, size: 14, color: color)
                : Text(
                    '${index + 1}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isCurrent && failed
                  ? '${_importSteps[index]} — FAILED'
                  : _importSteps[index],
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.normal,
                color: isCurrent ? color : null,
              ),
            ),
          ),
          if (isCurrent && !failed)
            Text(
              'CURRENT',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPageProgress(LibraryImportProgress? progress) {
    if (progress == null || progress.totalPages == 0) {
      return const Padding(
        padding: EdgeInsets.only(left: 34, top: 4, bottom: 8),
        child: Text('WAITING FOR PAGE PROGRESS...'),
      );
    }

    final percent = (progress.fraction * 100).round();
    return Padding(
      padding: const EdgeInsets.only(left: 34, top: 4, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(value: progress.fraction),
          const SizedBox(height: 8),
          Text(
            '$percent%  •  ${progress.completedPages} / ${progress.totalPages} PAGES',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (progress.currentChapter.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                progress.currentChapter,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildError() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_failureStepIndex != null)
        _buildImportSteps(
          activeStep: _failureStepIndex!,
          failed: true,
        ),
      const SizedBox(height: 12),
      Icon(
        LucideIcons.circleAlert,
        size: 28,
        color: Theme.of(context).colorScheme.error,
      ),
      const SizedBox(height: 8),
      Text(_error!, textAlign: TextAlign.center),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () {
          setState(() {
            _file = null;
            _archive = null;
            _error = null;
          });
        },
        child: const Text('SELECT ANOTHER ARCHIVE'),
      ),
    ],
  );

  Widget _buildComplete() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 6),
      _buildImportSteps(activeStep: _importSteps.length - 1, complete: true),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            LucideIcons.circleCheck,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          const Flexible(child: Text('YOUR ENTRY HAS BEEN SAVED TO THE LIBRARY.')),
        ],
      ),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('DONE'),
      ),
    ],
  );
}

/// Opens the import flow in the shared floating-sheet presentation.
Future<bool?> showArchiveImportSheet(BuildContext context) =>
    showFloatingBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (context) => const ArchiveImportSheet(),
    );
