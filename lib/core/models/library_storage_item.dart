class LibraryStorageItem {
  final String path;
  final String name;
  final bool isDirectory;
  final bool isFile;
  final bool isSymbolicLink;

  const LibraryStorageItem({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.isFile,
    this.isSymbolicLink = false,
  });
}
