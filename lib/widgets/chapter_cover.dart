import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:luna_comics/core/models/chapter.dart';
import 'package:luna_comics/services/file_manager.dart';

class ChapterCover extends StatefulWidget {
  final Chapter chapter;
  final double width;
  final double height;
  final BorderRadius borderRadius;

  const ChapterCover({
    super.key,
    required this.chapter,
    this.width = 46,
    this.height = 64,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  @override
  State<ChapterCover> createState() => _ChapterCoverState();
}

class _ChapterCoverState extends State<ChapterCover> {
  late Future<Uint8List?> _cover;

  @override
  void initState() {
    super.initState();
    _cover = _loadCover();
  }

  @override
  void didUpdateWidget(covariant ChapterCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter.path != widget.chapter.path) {
      _cover = _loadCover();
    }
  }

  Future<Uint8List?> _loadCover() async {
    final result = await readChapterPageBytes(widget.chapter, 0);
    return result.success ? result.paylaod as Uint8List : null;
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: widget.borderRadius,
    child: SizedBox(
      width: widget.width,
      height: widget.height,
      child: FutureBuilder<Uint8List?>(
        future: _cover,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) {
            return ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Icon(
                LucideIcons.bookOpen,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 22,
              ),
            );
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final logicalWidth = widget.width.isFinite
                  ? widget.width
                  : constraints.maxWidth;
              final pixelWidth = logicalWidth *
                  MediaQuery.devicePixelRatioOf(context) * 1.6;
              final cacheWidth = pixelWidth.isFinite && pixelWidth > 0
                  ? pixelWidth.round()
                  : null;

              return Image.memory(
                bytes,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(LucideIcons.imageOff, size: 22),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
