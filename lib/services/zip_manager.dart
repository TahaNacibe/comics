import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';
import 'package:flutter_rar/flutter_rar.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:path/path.dart' as p;

/// Reports the current decoding stage; a total of 0 means unknown.
typedef DecodeProgress = void Function(String stage, int done, int total);

/// Decodes a selected ZIP/CBZ or RAR file for the library import flow.
Future<ResponseBlock> unzipTargetItem(
  PlatformFile? file, {
  DecodeProgress? onProgress,
}) async {
  if (file == null) {
    return ResponseBlock(
      success: false,
      error:
          "THE SUPPLIED FILE OBJECT WAS NULL EITHER IT WAS HANDED TO THIS METHOD AS NULL OR THIS METHOD DID NOT GET THE RIGHT OBJECT HANDED 'lib/services/zip_manager.dart'",
    );
  }

  try {
    onProgress?.call('READING', 0, 0);
    final bytes = await file.readAsBytes();
    onProgress?.call('EXTRACTING', 0, 0);
    // Gives the sheet a frame to repaint before the blocking ZIP decode.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final archive = file.name.toLowerCase().endsWith('.rar')
        ? await _decodeRar(bytes, onProgress)
        : ZipDecoder().decodeBytes(bytes);

    return ResponseBlock(
      success: true,
      message: 'COMPLETED DECOMPRESSING PROCESS WITHOUT ERRORS',
      paylaod: archive,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: "UNKOWEN ERROR ACCURED AND CAN'T RECOVER ON 'unzipTargetItem'",
      paylaod: e,
    );
  }
}

/// Extracts a RAR in a single pass. Reading it entry by entry re-decodes the
/// whole archive for every page, which leaves large comics loading forever.
Future<Archive> _decodeRar(
  Uint8List bytes,
  DecodeProgress? onProgress,
) async {
  final work = await Directory.systemTemp.createTemp('rar_import_');
  try {
    final source = File(p.join(work.path, 'source.rar'));
    await source.writeAsBytes(bytes, flush: true);
    final output = await Directory(p.join(work.path, 'out')).create();

    // The plugin has no progress callback, so count the files as they appear.
    final listing = await FlutterRar.listContents(rarFilePath: source.path);
    final total = listing.entries.where((entry) => entry.isFile).length;
    var counting = false;
    var extracting = true;
    final timer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (counting) return;
      counting = true;
      try {
        final done = await output
            .list(recursive: true)
            .where((entity) => entity is File)
            .length;
        if (extracting) onProgress?.call('EXTRACTING', done, total);
      } on FileSystemException {
        // A folder can change while it is listed; the next tick retries.
      } finally {
        counting = false;
      }
    });
    final RarResult result;
    try {
      result = await FlutterRar.extract(
        rarFilePath: source.path,
        destinationPath: output.path,
      );
    } finally {
      extracting = false;
      timer.cancel();
    }
    if (!result.success) {
      throw FormatException(result.message);
    }
    if (result.entries.any((entry) => entry.skipped)) {
      throw const FormatException(
        'RAR ARCHIVE CONTAINS UNSUPPORTED OR UNSAFE ENTRIES',
      );
    }

    final files = await output
        .list(recursive: true, followLinks: false)
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));

    final archive = Archive();
    for (final file in files) {
      final name = p
          .relative(file.path, from: output.path)
          .replaceAll('\\', '/');
      archive.add(ArchiveFile.bytes(name, await file.readAsBytes()));
      onProgress?.call('LOADING', archive.length, files.length);
    }
    return archive;
  } finally {
    await work.delete(recursive: true);
  }
}