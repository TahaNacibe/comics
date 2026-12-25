package com.example.luna_comics

import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val storageChannel = "luna_comics/library_storage"
    private val storageExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                storageExecutor.execute {
                    try {
                        // A change to the library can make the cached copy stale.
                        if (call.method in setOf("writeFile", "rename", "delete")) {
                            readCache().deleteRecursively()
                        }
                        val value: Any? = when (call.method) {
                            "exists" -> documentMimeType(uri(call.argument("path"))) != null
                            "name" -> documentName(uri(call.argument("path")))
                            "stat" -> stat(uri(call.argument("path")))
                            "list" -> listChildren(uri(call.argument("path")))
                            "createDirectory" ->
                            createDirectory(
                                uri(call.argument("parentPath")),
                                call.argument<String>("name") ?: error("Missing directory name."),
                            )
                            "writeFile" ->
                            writeFile(
                                uri(call.argument("parentPath")),
                                call.argument<String>("name") ?: error("Missing file name."),
                                call.argument<ByteArray>("bytes") ?: error("Missing file bytes."),
                            )
                            "cacheFile" -> cacheFile(uri(call.argument("path")))
                            "rename" ->
                            rename(
                                uri(call.argument("path")),
                                call.argument<String>("name") ?: error("Missing new name."),
                            )
                            "delete" -> delete(uri(call.argument("path")))
                            "isWithin" ->
                            isWithin(
                                uri(call.argument("rootPath")),
                                uri(call.argument("targetPath")),
                            )
                            else -> {
                                runOnUiThread { result.notImplemented() }
                                return@execute
                            }
                        }
                        runOnUiThread { result.success(value) }
                    } catch (error: Exception) {
                        runOnUiThread {
                            result.error("storage_error", error.message ?: error.toString(), null)
                        }
                    }
                }
            }
    }

    private fun uri(value: String?): Uri = Uri.parse(value ?: error("Missing storage URI."))

    private fun treeUri(uri: Uri): Uri {
        if (!DocumentsContract.isTreeUri(uri)) return uri
        val authority = uri.authority ?: error("Storage URI has no authority.")
        return DocumentsContract.buildTreeDocumentUri(
            authority,
            DocumentsContract.getTreeDocumentId(uri),
        )
    }

    private fun documentUri(uri: Uri): Uri {
        if (!DocumentsContract.isTreeUri(uri)) return uri
        val documentId = if (DocumentsContract.isDocumentUri(this, uri)) {
            DocumentsContract.getDocumentId(uri)
        } else {
            DocumentsContract.getTreeDocumentId(uri)
        }
        return DocumentsContract.buildDocumentUriUsingTree(uri, documentId)
    }

    private fun documentMimeType(uri: Uri): String? {
        val document = documentUri(uri)
        contentResolver.query(
            document,
            arrayOf(DocumentsContract.Document.COLUMN_MIME_TYPE),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                return cursor.getString(0)
            }
        }
        return null
    }

    private fun documentName(uri: Uri): String? {
        val document = documentUri(uri)
        contentResolver.query(
            document,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                return cursor.getString(0)
            }
        }
        return null
    }

    private fun stat(uri: Uri): Map<String, Any>? {
        val document = documentUri(uri)
        contentResolver.query(
            document,
            arrayOf(
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
            ),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val name = cursor.getString(0) ?: ""
                val mimeType = cursor.getString(1) ?: ""
                val isDirectory = mimeType == DocumentsContract.Document.MIME_TYPE_DIR
                return mapOf(
                    "path" to uri.toString(),
                    "name" to name,
                    "isDirectory" to isDirectory,
                    "isFile" to !isDirectory,
                )
            }
        }
        return null
    }

    private fun listChildren(uri: Uri): List<Map<String, Any>> {
        val parent = documentUri(uri)
        val parentId = DocumentsContract.getDocumentId(parent)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(uri, parentId)
        val children = mutableListOf<Map<String, Any>>()
        contentResolver.query(
            childrenUri,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
            ),
            null,
            null,
            null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val documentId = cursor.getString(0)
                val name = cursor.getString(1) ?: ""
                val mimeType = cursor.getString(2) ?: ""
                children.add(
                    mapOf(
                        "path" to DocumentsContract.buildDocumentUriUsingTree(uri, documentId).toString(),
                        "name" to name,
                        "isDirectory" to (mimeType == DocumentsContract.Document.MIME_TYPE_DIR),
                        "isFile" to (mimeType != DocumentsContract.Document.MIME_TYPE_DIR),
                    ),
                )
            }
        }
        return children
    }

    private fun createDirectory(parentUri: Uri, name: String): String {
        val created = DocumentsContract.createDocument(
            contentResolver,
            documentUri(parentUri),
            DocumentsContract.Document.MIME_TYPE_DIR,
            name,
        ) ?: error("The selected storage provider could not create the directory.")
        return DocumentsContract.buildDocumentUriUsingTree(
            treeUri(parentUri),
            DocumentsContract.getDocumentId(created),
        ).toString()
    }

    private fun writeFile(parentUri: Uri, name: String, bytes: ByteArray): String {
        if (listChildren(parentUri).any { it["name"] == name }) {
            error("A file with this name already exists.")
        }
        val created = DocumentsContract.createDocument(
            contentResolver,
            documentUri(parentUri),
            if (name.endsWith(".cbz", ignoreCase = true)) "application/zip" else "application/octet-stream",
            name,
        ) ?: error("The selected storage provider could not create the file.")
        try {
            val output = contentResolver.openOutputStream(created, "wt")
                ?: error("The selected storage provider could not open the file for writing.")
            output.use { it.write(bytes) }
        } catch (error: Exception) {
            DocumentsContract.deleteDocument(contentResolver, created)
            throw error
        }
        return DocumentsContract.buildDocumentUriUsingTree(
            treeUri(parentUri),
            DocumentsContract.getDocumentId(created),
        ).toString()
    }

    private fun readCache(): File = File(cacheDir, "library_read")

    // Streams to disk: sending a large file over the channel runs out of memory.
    private fun cacheFile(uri: Uri): String {
        val directory = readCache()
        val target = File(directory, Uri.encode(uri.toString()).hashCode().toString())
        if (target.exists()) return target.path
        directory.deleteRecursively()
        directory.mkdirs()
        val partial = File(directory, "partial")
        val input = contentResolver.openInputStream(documentUri(uri))
            ?: error("The selected storage provider could not open the file.")
        input.use { source -> partial.outputStream().use { source.copyTo(it) } }
        if (!partial.renameTo(target)) error("Could not cache the file.")
        return target.path
    }

    private fun rename(uri: Uri, name: String): String {
        val renamed = DocumentsContract.renameDocument(
            contentResolver,
            documentUri(uri),
            name,
        ) ?: error("The selected storage provider could not rename the file.")
        return DocumentsContract.buildDocumentUriUsingTree(
            treeUri(uri),
            DocumentsContract.getDocumentId(renamed),
        ).toString()
    }

    private fun delete(uri: Uri): Boolean {
        val mimeType = documentMimeType(uri)
        if (mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
            for (child in listChildren(uri)) {
                if (!delete(Uri.parse(child["path"] as String))) {
                    error("The selected storage provider could not delete a child.")
                }
            }
        }
        val deleted = DocumentsContract.deleteDocument(contentResolver, documentUri(uri))
        if (!deleted) error("The selected storage provider could not delete the item.")
        return true
    }

    private fun isWithin(rootUri: Uri, targetUri: Uri): Boolean {
        val root = documentUri(rootUri)
        val target = documentUri(targetUri)
        return root != target && DocumentsContract.isChildDocument(
            contentResolver,
            root,
            target,
        )
    }
}