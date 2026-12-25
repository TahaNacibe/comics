import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:luna_comics/core/models/downloaded_entry_image.dart';
import 'package:luna_comics/core/models/internet_image_candidate.dart';
import 'package:luna_comics/core/models/liberary_entry.dart';
import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:luna_comics/services/file_manager.dart';
import 'package:luna_comics/services/library_storage.dart';
import 'package:path/path.dart' as p;

const _commonsApi = 'https://commons.wikimedia.org/w/api.php';
const _requestTimeout = Duration(seconds: 25);
const _maxImageBytes = 25 * 1024 * 1024;
const _supportedExtensions = {
  '.avif',
  '.bmp',
  '.gif',
  '.jpeg',
  '.jpg',
  '.png',
  '.webp',
};

/// Searches Wikimedia Commons for bitmap images matching an entry title.
Future<ResponseBlock> searchImagesForEntry(
  String entryTitle, {
  int limit = 20,
}) async {
  final query = entryTitle.trim();
  if (query.isEmpty) {
    return ResponseBlock(
      success: false,
      error: 'AN ENTRY TITLE IS REQUIRED TO SEARCH FOR IMAGES.',
    );
  }

  final client = HttpClient()..connectionTimeout = _requestTimeout;
  try {
    final requestUri = Uri.parse(_commonsApi).replace(
      queryParameters: {
        'action': 'query',
        'generator': 'search',
        'gsrsearch': 'filetype:bitmap $query',
        'gsrnamespace': '6',
        'gsrlimit': '${limit.clamp(1, 50)}',
        'prop': 'imageinfo',
        'iiprop': 'url|extmetadata',
        'iiurlwidth': '640',
        'format': 'json',
        'formatversion': '2',
      },
    );
    final request = await client.getUrl(requestUri).timeout(_requestTimeout);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'LunaComics/1.0 (Wikimedia Commons image search)',
    );
    final response = await request.close().timeout(_requestTimeout);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'WIKIMEDIA COMMONS RETURNED HTTP ${response.statusCode}.',
        uri: requestUri,
      );
    }

    final decoded = jsonDecode(
      await utf8.decoder.bind(response).join().timeout(_requestTimeout),
    );
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('WIKIMEDIA COMMONS RETURNED INVALID DATA.');
    }
    if (decoded['error'] != null) {
      final apiError = decoded['error'];
      final errorCode = apiError is Map<String, dynamic>
          ? apiError['code']
          : null;
      throw HttpException(
        'WIKIMEDIA COMMONS API ERROR${errorCode == null ? '' : ': $errorCode'}.',
        uri: requestUri,
      );
    }
    final queryData = decoded['query'];
    final pages = queryData is Map<String, dynamic> ? queryData['pages'] : null;
    if (pages == null) {
      return ResponseBlock(
        success: true,
        message: 'NO WIKIMEDIA IMAGES MATCHED THE ENTRY TITLE.',
        paylaod: <InternetImageCandidate>[],
      );
    }
    if (pages is! List) {
      throw const FormatException('WIKIMEDIA COMMONS RETURNED INVALID PAGES.');
    }

    final candidates = <InternetImageCandidate>[];
    for (final page in pages) {
      if (page is! Map<String, dynamic>) {
        continue;
      }
      final imageInfoList = page['imageinfo'];
      if (imageInfoList is! List || imageInfoList.isEmpty) {
        continue;
      }
      final imageInfo = imageInfoList.first;
      if (imageInfo is! Map<String, dynamic>) {
        continue;
      }

      final thumbUrl = imageInfo['thumburl'] as String?;
      final originalUrl = imageInfo['url'] as String?;
      if (thumbUrl == null || originalUrl == null) {
        continue;
      }
      final metadata = imageInfo['extmetadata'];
      final extmetadata = metadata is Map<String, dynamic>
          ? metadata
          : const <String, dynamic>{};
      candidates.add(
        InternetImageCandidate(
          title: page['title'] as String? ?? '',
          thumbnailUrl: thumbUrl,
          originalUrl: originalUrl,
          pageUrl: imageInfo['descriptionurl'] as String? ?? '',
          mimeType: imageInfo['mime'] as String? ?? '',
          author: _metadataValue(extmetadata, 'Artist'),
          license: _metadataValue(extmetadata, 'LicenseShortName'),
          licenseUrl: _metadataValue(extmetadata, 'LicenseUrl'),
        ),
      );
    }

    return ResponseBlock(
      success: true,
      message: 'WIKIMEDIA IMAGE SEARCH COMPLETE.',
      paylaod: candidates,
    );
  } catch (error) {
    return ResponseBlock(
      success: false,
      error: 'COULD NOT SEARCH WIKIMEDIA COMMONS.',
      paylaod: error,
    );
  } finally {
    client.close(force: true);
  }
}

/// Downloads a Commons thumbnail into the entry's `images` folder without
/// replacing any previously downloaded image.
Future<ResponseBlock> downloadImageForEntry(
  LiberaryEntry entry,
  InternetImageCandidate candidate,
) async {
  String? createdImagePath;
  String? createdMetadataPath;
  final client = HttpClient()..connectionTimeout = _requestTimeout;
  try {
    final directory = await _ensureEntryImagesDirectory(entry);

    final uri = Uri.parse(candidate.thumbnailUrl);
    _validateCommonsImageUri(uri);
    final request = await client.getUrl(uri).timeout(_requestTimeout);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'LunaComics/1.0 (Wikimedia Commons image download)',
    );
    final response = await request.close().timeout(_requestTimeout);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'WIKIMEDIA COMMONS RETURNED HTTP ${response.statusCode}.',
        uri: uri,
      );
    }
    for (final redirect in response.redirects) {
      _validateCommonsImageUri(redirect.location);
    }

    final mimeType = response.headers.contentType?.mimeType.toLowerCase() ?? '';
    if (!mimeType.startsWith('image/')) {
      throw const FormatException('THE DOWNLOADED RESOURCE IS NOT AN IMAGE.');
    }
    if (response.contentLength > _maxImageBytes) {
      throw const FormatException('THE IMAGE EXCEEDS THE DOWNLOAD SIZE LIMIT.');
    }

    final data = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(_requestTimeout)) {
      if (data.length + chunk.length > _maxImageBytes) {
        throw const FormatException(
          'THE IMAGE EXCEEDS THE DOWNLOAD SIZE LIMIT.',
        );
      }
      data.add(chunk);
    }
    final bytes = data.takeBytes();
    final extension = _imageExtension(uri, mimeType);
    final name = _safeFileName(
      p.basenameWithoutExtension(Uri.decodeComponent(uri.path)),
    );

    final existingNames = (await listLibraryStorage(
      directory,
    )).map((item) => item.name).toSet();
    var suffix = 1;
    var uniqueName = name;
    while (existingNames.contains('$uniqueName$extension') ||
        existingNames.contains('$uniqueName$extension.json')) {
      suffix++;
      uniqueName = '$name ($suffix)';
    }

    final imagePath = await writeLibraryStorageFile(
      directory,
      '$uniqueName$extension',
      bytes,
    );
    createdImagePath = imagePath;
    final downloaded = DownloadedEntryImage(
      filePath: imagePath,
      candidate: candidate,
      downloadedAt: DateTime.now().toUtc(),
    );
    final metadataPath = await writeLibraryStorageFile(
      directory,
      '$uniqueName$extension.json',
      Uint8List.fromList(utf8.encode(jsonEncode(downloaded.toJson()))),
    );
    createdMetadataPath = metadataPath;

    return ResponseBlock(
      success: true,
      message: 'IMAGE DOWNLOADED WITHOUT REPLACING EXISTING FILES.',
      paylaod: downloaded,
    );
  } catch (error) {
    try {
      if (createdMetadataPath != null &&
          await libraryStoragePathExists(createdMetadataPath)) {
        await deleteLibraryStoragePath(createdMetadataPath);
      }
      if (createdImagePath != null &&
          await libraryStoragePathExists(createdImagePath)) {
        await deleteLibraryStoragePath(createdImagePath);
      }
    } on FileSystemException catch (cleanupError) {
      return ResponseBlock(
        success: false,
        error: 'IMAGE DOWNLOAD FAILED AND PARTIAL FILES COULD NOT BE REMOVED.',
        paylaod: cleanupError,
      );
    }
    return ResponseBlock(
      success: false,
      error: 'COULD NOT DOWNLOAD THE WIKIMEDIA IMAGE.',
      paylaod: error,
    );
  } finally {
    client.close(force: true);
  }
}

/// Lists all downloaded images saved for this library entry.
Future<ResponseBlock> listDownloadedEntryImages(LiberaryEntry entry) async {
  try {
    final directory = await _entryImagesDirectory(entry);
    if (directory == null) {
      return ResponseBlock(
        success: true,
        message: 'NO IMAGES HAVE BEEN DOWNLOADED FOR THIS ENTRY.',
        paylaod: <DownloadedEntryImage>[],
      );
    }

    final images = <DownloadedEntryImage>[];
    for (final entity in await listLibraryStorage(directory)) {
      if (!entity.isFile ||
          !_supportedExtensions.contains(
            p.extension(entity.name).toLowerCase(),
          )) {
        continue;
      }
      final metadataPath = await findLibraryStorageChild(
        directory,
        '${entity.name}.json',
      );
      if (metadataPath == null) {
        throw FileSystemException(
          'IMAGE ATTRIBUTION DATA IS MISSING.',
          entity.path,
        );
      }
      final decoded = jsonDecode(
        utf8.decode(await readLibraryStorageFile(metadataPath)),
      );
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('IMAGE ATTRIBUTION DATA IS INVALID.');
      }
      images.add(DownloadedEntryImage.fromJson(decoded));
    }
    images.sort(
      (first, second) => first.downloadedAt.compareTo(second.downloadedAt),
    );
    return ResponseBlock(
      success: true,
      message: 'DOWNLOADED ENTRY IMAGES LOADED.',
      paylaod: images,
    );
  } catch (error) {
    return ResponseBlock(
      success: false,
      error: 'COULD NOT LOAD DOWNLOADED ENTRY IMAGES.',
      paylaod: error,
    );
  }
}

String _metadataValue(Map<String, dynamic> metadata, String key) {
  final value = metadata[key];
  return value is Map<String, dynamic> ? value['value'] as String? ?? '' : '';
}

Future<String> _validatedEntryPath(LiberaryEntry entry) async {
  final root = await getLibraryRootPath();
  if (!await isLibraryStoragePathWithin(root, entry.path) ||
      !await libraryStoragePathExists(entry.path)) {
    throw const FileSystemException(
      'THE LIBRARY ENTRY DIRECTORY IS NOT AVAILABLE.',
    );
  }
  return entry.path;
}

Future<String> _ensureEntryImagesDirectory(LiberaryEntry entry) async {
  final entryPath = await _validatedEntryPath(entry);
  return await findLibraryStorageChild(entryPath, 'images') ??
      await createLibraryStorageDirectory(entryPath, 'images');
}

Future<String?> _entryImagesDirectory(LiberaryEntry entry) async {
  final entryPath = await _validatedEntryPath(entry);
  return findLibraryStorageChild(entryPath, 'images');
}

void _validateCommonsImageUri(Uri uri) {
  if (uri.scheme != 'https' ||
      !(uri.host == 'wikimedia.org' || uri.host.endsWith('.wikimedia.org'))) {
    throw const FormatException('IMAGE URL IS NOT FROM WIKIMEDIA COMMONS.');
  }
}

String _imageExtension(Uri uri, String mimeType) {
  final urlExtension = p.extension(uri.path).toLowerCase();
  if (_supportedExtensions.contains(urlExtension)) {
    return urlExtension;
  }

  const mimeExtensions = {
    'image/avif': '.avif',
    'image/bmp': '.bmp',
    'image/gif': '.gif',
    'image/jpeg': '.jpg',
    'image/png': '.png',
    'image/webp': '.webp',
  };
  final extension = mimeExtensions[mimeType];
  if (extension == null) {
    throw const FormatException('THE IMAGE FORMAT IS NOT SUPPORTED.');
  }
  return extension;
}

String _safeFileName(String value) {
  final sanitized = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .trim();
  return sanitized.isEmpty ? 'commons-image' : sanitized;
}
