import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';
import 'package:flutter_rar/flutter_rar.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';

/// Decodes a selected ZIP/CBZ or RAR file for the library import flow.
Future<ResponseBlock> unzipTargetItem(PlatformFile? file) async {
  if (file == null) {
    return ResponseBlock(
      success: false,
      error:
          "THE SUPPLIED FILE OBJECT WAS NULL EITHER IT WAS HANDED TO THIS METHOD AS NULL OR THIS METHOD DID NOT GET THE RIGHT OBJECT HANDED 'lib/services/zip_manager.dart'",
    );
  }

  try {
    final bytes = await file.readAsBytes();
    final Archive archive;
    if (file.name.toLowerCase().endsWith('.rar')) {
      final result = await FlutterRar.listBytes(bytes: bytes);
      if (!result.success) {
        throw FormatException(result.message);
      }
      if (result.entries.any((entry) => entry.skipped)) {
        throw const FormatException(
          'RAR ARCHIVE CONTAINS UNSUPPORTED OR UNSAFE ENTRIES',
        );
      }

      archive = Archive();
      for (final entry in result.entries) {
        if (entry.isDirectory) {
          archive.add(ArchiveFile.directory(entry.name));
        } else if (entry.isFile) {
          final fileResult = await FlutterRar.readEntry(
            bytes: bytes,
            entryName: entry.name,
          );
          if (!fileResult.success) {
            throw FormatException(fileResult.message);
          }
          archive.add(ArchiveFile.bytes(entry.name, fileResult.bytes));
        }
      }
    } else {
      archive = ZipDecoder().decodeBytes(bytes);
    }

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
