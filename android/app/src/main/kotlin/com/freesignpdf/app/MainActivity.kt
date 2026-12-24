package com.freesignpdf.app

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.freesignpdf.app/intent"
    private val REQ_SAVE_DOCUMENT_AS = 9042

    private var intentData: Map<String, Any?>? = null
    private var methodChannel: MethodChannel? = null

    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveFilePath: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
        val pending = intentData
        if (pending != null && methodChannel != null) {
            intentData = null
            methodChannel?.invokeMethod("onIncomingIntent", pending)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getIncomingIntent" -> {
                    result.success(intentData)
                    intentData = null
                }

                "resolveContentUri" -> {
                    val uriString = call.argument<String>("uri")
                    if (uriString == null) {
                        result.error("INVALID_ARGUMENT", "URI string is null", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(uriString)
                        val rawName = sanitizeFileName(getFileName(uri) ?: "temp_scan.jpg")
                        val file = copyUriToTempFile(uri, rawName, uniquePrefix = "resolve_${System.currentTimeMillis()}_")
                        if (file != null) {
                            result.success(file.absolutePath)
                        } else {
                            result.error("COPY_FAILED", "Failed to copy URI to temp file", null)
                        }
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }

                "writeBackToSourceUri" -> {
                    val sourceUriStr = call.argument<String>("sourceUri")
                    val filePath = call.argument<String>("filePath")
                    if (sourceUriStr.isNullOrBlank() || filePath.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENT", "sourceUri and filePath are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(sourceUriStr)
                        val srcFile = File(filePath)
                        if (!srcFile.exists()) {
                            result.error("FILE_MISSING", "Source signed file does not exist", null)
                            return@setMethodCallHandler
                        }
                        val outStream = try {
                            contentResolver.openOutputStream(uri, "wt")
                        } catch (_: Exception) {
                            contentResolver.openOutputStream(uri, "w")
                        }
                        if (outStream == null) {
                            result.error("WRITE_DENIED", "Target provider did not grant an output stream", null)
                            return@setMethodCallHandler
                        }
                        outStream.use { out ->
                            FileInputStream(srcFile).use { input ->
                                input.copyTo(out)
                                out.flush()
                            }
                        }
                        try {
                            setResult(
                                Activity.RESULT_OK,
                                Intent().setData(uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            )
                        } catch (_: Exception) {
                            // Non-fatal if launched without startActivityForResult
                        }
                        result.success(true)
                    } catch (e: SecurityException) {
                        result.error("WRITE_DENIED", e.message ?: "Write permission denied", null)
                    } catch (e: Exception) {
                        result.error("WRITE_DENIED", e.message ?: "Failed to write back to source URI", null)
                    }
                }

                "shareBackToSourceApp" -> {
                    val filePath = call.argument<String>("filePath")
                    val targetPackage = call.argument<String>("targetPackage")
                    val fileName = sanitizeFileName(call.argument<String>("fileName") ?: "signed_document.pdf")
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENT", "filePath is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val originalFile = File(filePath)
                        if (!originalFile.exists()) {
                            result.error("FILE_MISSING", "Signed file does not exist", null)
                            return@setMethodCallHandler
                        }
                        val shareDir = File(cacheDir, "roundtrip_share").apply { mkdirs() }
                        val shareFile = File(shareDir, fileName)
                        originalFile.copyTo(shareFile, overwrite = true)

                        val authority = "${packageName}.freesign.fileprovider"
                        val contentUri = FileProvider.getUriForFile(this, authority, shareFile)

                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "application/pdf"
                            putExtra(Intent.EXTRA_STREAM, contentUri)
                            putExtra(Intent.EXTRA_SUBJECT, fileName)
                            clipData = ClipData.newRawUri(fileName, contentUri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }

                        var launchedDirect = false
                        if (!targetPackage.isNullOrBlank() && targetPackage != packageName) {
                            sendIntent.setPackage(targetPackage)
                            val matches = packageManager.queryIntentActivities(sendIntent, 0)
                            if (matches.isNotEmpty()) {
                                startActivity(sendIntent)
                                launchedDirect = true
                            }
                        }

                        if (!launchedDirect) {
                            sendIntent.setPackage(null)
                            startActivity(Intent.createChooser(sendIntent, fileName))
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                }

                "saveToDownloadsMediaStore" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = sanitizeFileName(call.argument<String>("fileName") ?: "signed_document.pdf")
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENT", "filePath is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val srcFile = File(filePath)
                        if (!srcFile.exists()) {
                            result.error("FILE_MISSING", "Signed file does not exist", null)
                            return@setMethodCallHandler
                        }
                        val savedPath = saveFileToDownloads(srcFile, fileName)
                        result.success(savedPath)
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }

                "saveDocumentAs" -> {
                    val filePath = call.argument<String>("filePath")
                    val suggestedFileName = sanitizeFileName(
                        call.argument<String>("suggestedFileName") ?: "signed_document.pdf"
                    )
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENT", "filePath is required", null)
                        return@setMethodCallHandler
                    }
                    val srcFile = File(filePath)
                    if (!srcFile.exists()) {
                        result.error("FILE_MISSING", "Signed file does not exist", null)
                        return@setMethodCallHandler
                    }
                    if (pendingSaveResult != null) {
                        pendingSaveResult?.error("CANCELLED", "Another save dialog is already active", null)
                        pendingSaveResult = null
                        pendingSaveFilePath = null
                    }
                    pendingSaveResult = result
                    pendingSaveFilePath = filePath
                    try {
                        val createIntent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/pdf"
                            putExtra(Intent.EXTRA_TITLE, suggestedFileName)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(createIntent, REQ_SAVE_DOCUMENT_AS)
                    } catch (e: Exception) {
                        pendingSaveResult = null
                        pendingSaveFilePath = null
                        result.error("LAUNCH_FAILED", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_SAVE_DOCUMENT_AS) {
            val cb = pendingSaveResult
            val srcPath = pendingSaveFilePath
            pendingSaveResult = null
            pendingSaveFilePath = null

            if (cb == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null || srcPath == null) {
                cb.success(null)
                return
            }
            val destUri = data.data!!
            try {
                val srcFile = File(srcPath)
                val outStream = try {
                    contentResolver.openOutputStream(destUri, "wt")
                } catch (_: Exception) {
                    contentResolver.openOutputStream(destUri, "w")
                }
                if (outStream == null) {
                    cb.error("WRITE_FAILED", "Could not open output stream for selected location", null)
                    return
                }
                outStream.use { out ->
                    FileInputStream(srcFile).use { input ->
                        input.copyTo(out)
                        out.flush()
                    }
                }
                val displayName = getFileName(destUri) ?: srcFile.name
                cb.success(displayName)
            } catch (e: Exception) {
                cb.error("WRITE_FAILED", e.message, null)
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        val type = intent.type

        val sourceMeta = extractSourceMetadata(intent)

        when (action) {
            Intent.ACTION_VIEW, Intent.ACTION_EDIT -> {
                val uri = intent.data ?: return
                if (action == Intent.ACTION_VIEW && uri.scheme.equals("freesign", ignoreCase = true)) {
                    intentData = mapOf("deepLinkUri" to uri.toString())
                    return
                }

                tryPersistWritePermissionIfAvailable(intent, uri)

                val rawName = sanitizeFileName(getFileName(uri) ?: "document")
                val sniffedExt = sniffExtension(uri)
                val finalName = ensureExtension(rawName, type, sniffedExt, fallback = "pdf")
                val file = copyUriToTempFile(
                    uri,
                    finalName,
                    uniquePrefix = "${System.currentTimeMillis()}_0_"
                ) ?: return

                val isImage = isImageType(type, finalName, sniffedExt)
                val isPdf = isPdfType(type, finalName, sniffedExt)
                val canWriteBack = isPdf && canWriteBackToUri(intent, uri, action)

                if (isImage) {
                    intentData = sourceMeta + mapOf(
                        "sharedImages" to listOf(file.absolutePath),
                        "sourceUri" to uri.toString(),
                        "intentAction" to action,
                        "canWriteBack" to false
                    )
                } else {
                    intentData = sourceMeta + mapOf(
                        "filePath" to file.absolutePath,
                        "fileName" to finalName,
                        "sourceUri" to uri.toString(),
                        "intentAction" to action,
                        "canWriteBack" to canWriteBack
                    )
                }
            }

            Intent.ACTION_SEND -> {
                val uri = extractSingleStreamUri(intent) ?: return
                tryPersistWritePermissionIfAvailable(intent, uri)

                val rawName = sanitizeFileName(getFileName(uri) ?: "shared_file")
                val sniffedExt = sniffExtension(uri)
                val isImage = isImageType(type, rawName, sniffedExt)
                val finalName = ensureExtension(rawName, type, sniffedExt, fallback = if (isImage) "jpg" else "pdf")
                val file = copyUriToTempFile(
                    uri,
                    finalName,
                    uniquePrefix = "${System.currentTimeMillis()}_0_"
                ) ?: return

                val isPdf = isPdfType(type, finalName, sniffedExt)
                val canWriteBack = isPdf && canWriteBackToUri(intent, uri, action)

                if (isImage) {
                    intentData = sourceMeta + mapOf(
                        "sharedImages" to listOf(file.absolutePath),
                        "sourceUri" to uri.toString(),
                        "intentAction" to action,
                        "canWriteBack" to false
                    )
                } else {
                    intentData = sourceMeta + mapOf(
                        "filePath" to file.absolutePath,
                        "fileName" to finalName,
                        "sourceUri" to uri.toString(),
                        "intentAction" to action,
                        "canWriteBack" to canWriteBack
                    )
                }
            }

            Intent.ACTION_SEND_MULTIPLE -> {
                val uris = extractMultipleStreamUris(intent)
                if (uris.isEmpty()) return

                val ts = System.currentTimeMillis()
                val imagePaths = mutableListOf<String>()
                val pdfPaths = mutableListOf<String>()
                val pdfNames = mutableListOf<String>()
                var firstDocPath: String? = null
                var firstDocName: String? = null

                uris.forEachIndexed { idx, uri ->
                    val rawName = sanitizeFileName(getFileName(uri) ?: "shared_$idx")
                    val sniffedExt = sniffExtension(uri)
                    val isImg = isImageType(type, rawName, sniffedExt)
                    val isPdf = isPdfType(type, rawName, sniffedExt)
                    val finalName = ensureExtension(
                        rawName,
                        type,
                        sniffedExt,
                        fallback = if (isImg) "jpg" else "pdf"
                    )
                    val file = copyUriToTempFile(uri, finalName, uniquePrefix = "${ts}_${idx}_")
                        ?: return@forEachIndexed

                    when {
                        isImg -> imagePaths.add(file.absolutePath)
                        isPdf -> {
                            pdfPaths.add(file.absolutePath)
                            pdfNames.add(finalName)
                        }
                        firstDocPath == null -> {
                            firstDocPath = file.absolutePath
                            firstDocName = finalName
                        }
                    }
                }

                when {
                    pdfPaths.size > 1 -> {
                        intentData = sourceMeta + mapOf(
                            "sharedPdfPaths" to pdfPaths,
                            "sharedPdfNames" to pdfNames,
                            "intentAction" to action,
                            "canWriteBack" to false
                        )
                    }
                    pdfPaths.size == 1 && imagePaths.isEmpty() -> {
                        intentData = sourceMeta + mapOf(
                            "filePath" to pdfPaths[0],
                            "fileName" to pdfNames[0],
                            "sourceUri" to uris[0].toString(),
                            "intentAction" to action,
                            "canWriteBack" to false
                        )
                    }
                    imagePaths.isNotEmpty() -> {
                        intentData = sourceMeta + mapOf(
                            "sharedImages" to imagePaths,
                            "intentAction" to action,
                            "canWriteBack" to false
                        )
                    }
                    firstDocPath != null && firstDocName != null -> {
                        intentData = sourceMeta + mapOf(
                            "filePath" to firstDocPath,
                            "fileName" to firstDocName,
                            "intentAction" to action,
                            "canWriteBack" to false
                        )
                    }
                }
            }
        }
    }

    private fun extractSourceMetadata(intent: Intent): Map<String, Any?> {
        val rawPkg = callingPackage ?: try {
            referrer?.host
        } catch (_: Exception) {
            null
        }
        val sourcePackage = if (!rawPkg.isNullOrBlank() && rawPkg != packageName) rawPkg else null
        val sourceAppLabel = if (sourcePackage != null) {
            try {
                val info = packageManager.getApplicationInfo(sourcePackage, 0)
                packageManager.getApplicationLabel(info).toString()
            } catch (_: PackageManager.NameNotFoundException) {
                null
            } catch (_: Exception) {
                null
            }
        } else {
            null
        }

        val canShareBackToSource = if (sourcePackage != null) {
            try {
                val probe = Intent(Intent.ACTION_SEND).apply {
                    type = "application/pdf"
                    setPackage(sourcePackage)
                }
                packageManager.queryIntentActivities(probe, 0).isNotEmpty()
            } catch (_: Exception) {
                false
            }
        } else {
            false
        }

        return mapOf(
            "sourcePackage" to sourcePackage,
            "sourceAppLabel" to sourceAppLabel,
            "canShareBackToSource" to canShareBackToSource
        )
    }

    private fun tryPersistWritePermissionIfAvailable(intent: Intent, uri: Uri) {
        if (uri.scheme != "content") return
        if ((intent.flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION) != 0) {
            val rwFlags = intent.flags and (
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            if (rwFlags != 0) {
                try {
                    contentResolver.takePersistableUriPermission(uri, rwFlags)
                } catch (_: Exception) {
                    // Provider may not allow persistable permissions
                }
            }
        }
    }

    private fun canWriteBackToUri(intent: Intent, uri: Uri, action: String): Boolean {
        if (uri.scheme != "content" && uri.scheme != "file") return false
        if (uri.scheme == "file") {
            val path = uri.path ?: return false
            val f = File(path)
            return f.exists() && f.canWrite()
        }
        val hasWriteFlag = (intent.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION) != 0
        if (hasWriteFlag) return true
        if (action == Intent.ACTION_EDIT) return true
        return isDocumentWritable(uri)
    }

    private fun isDocumentWritable(uri: Uri): Boolean {
        return try {
            if (!DocumentsContract.isDocumentUri(this, uri)) return false
            contentResolver.query(
                uri,
                arrayOf(DocumentsContract.Document.COLUMN_FLAGS),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val colIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_FLAGS)
                    if (colIdx != -1) {
                        val flags = cursor.getInt(colIdx)
                        return (flags and DocumentsContract.Document.FLAG_SUPPORTS_WRITE) != 0
                    }
                }
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun extractSingleStreamUri(intent: Intent): Uri? {
        val stream = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }
        if (stream != null) return stream
        val clip = intent.clipData
        if (clip != null && clip.itemCount > 0) {
            return clip.getItemAt(0).uri
        }
        return intent.data
    }

    private fun extractMultipleStreamUris(intent: Intent): List<Uri> {
        val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }
        if (!list.isNullOrEmpty()) return list

        val fromClip = mutableListOf<Uri>()
        val clip = intent.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { fromClip.add(it) }
            }
        }
        return fromClip
    }

    private fun sniffExtension(uri: Uri): String? {
        return try {
            val header = ByteArray(12)
            val bytesRead = contentResolver.openInputStream(uri)?.use { it.read(header) } ?: 0
            if (bytesRead >= 4 &&
                header[0] == 0x25.toByte() && // %
                header[1] == 0x50.toByte() && // P
                header[2] == 0x44.toByte() && // D
                header[3] == 0x46.toByte()    // F
            ) {
                "pdf"
            } else if (bytesRead >= 3 &&
                header[0] == 0xFF.toByte() &&
                header[1] == 0xD8.toByte() &&
                header[2] == 0xFF.toByte()
            ) {
                "jpg"
            } else if (bytesRead >= 8 &&
                header[0] == 0x89.toByte() &&
                header[1] == 0x50.toByte() &&
                header[2] == 0x4E.toByte() &&
                header[3] == 0x47.toByte()
            ) {
                "png"
            } else if (bytesRead >= 12 &&
                String(header, 0, 4, Charsets.US_ASCII) == "RIFF" &&
                String(header, 8, 4, Charsets.US_ASCII) == "WEBP"
            ) {
                "webp"
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun isPdfType(mimeType: String?, fileName: String, sniffedExt: String?): Boolean {
        if (sniffedExt == "pdf") return true
        if (mimeType.equals("application/pdf", ignoreCase = true)) return true
        return fileName.lowercase().endsWith(".pdf")
    }

    private fun isImageType(mimeType: String?, fileName: String, sniffedExt: String?): Boolean {
        if (sniffedExt == "jpg" || sniffedExt == "png" || sniffedExt == "webp") return true
        if (mimeType?.startsWith("image/", ignoreCase = true) == true) return true
        val lower = fileName.lowercase()
        return lower.endsWith(".jpg") || lower.endsWith(".jpeg") ||
            lower.endsWith(".png") || lower.endsWith(".webp") || lower.endsWith(".heic")
    }

    private fun ensureExtension(
        rawName: String,
        mimeType: String?,
        sniffedExt: String?,
        fallback: String
    ): String {
        val knownExts = setOf("pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf", "odt", "ods", "jpg", "jpeg", "png", "webp", "heic")
        val dotIdx = rawName.lastIndexOf('.')
        if (dotIdx != -1) {
            val ext = rawName.substring(dotIdx + 1).lowercase()
            if (ext in knownExts) return rawName
        }
        val chosenExt = sniffedExt ?: when (mimeType?.lowercase()) {
            "application/pdf" -> "pdf"
            "application/msword" -> "doc"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
            "application/vnd.ms-excel" -> "xls"
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" -> "xlsx"
            "application/vnd.ms-powerpoint" -> "ppt"
            "application/vnd.openxmlformats-officedocument.presentationml.presentation" -> "pptx"
            "application/rtf", "text/rtf" -> "rtf"
            "application/vnd.oasis.opendocument.text" -> "odt"
            "application/vnd.oasis.opendocument.spreadsheet" -> "ods"
            "image/png" -> "png"
            "image/webp" -> "webp"
            "image/jpeg", "image/jpg" -> "jpg"
            else -> fallback
        }
        return "$rawName.$chosenExt"
    }

    private fun sanitizeFileName(raw: String): String {
        val stripped = raw.substringAfterLast('/').substringAfterLast('\\')
            .replace(Regex("[\\r\\n\\t:*?\"<>|]"), "_")
            .trim()
        return if (stripped.isEmpty()) "document" else stripped
    }

    private fun saveFileToDownloads(srcFile: File, fileName: String): String {
        val finalName = if (fileName.lowercase().endsWith(".pdf")) fileName else "$fileName.pdf"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, finalName)
                put(MediaStore.Downloads.MIME_TYPE, "application/pdf")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val itemUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Failed to create MediaStore Downloads entry")
            try {
                resolver.openOutputStream(itemUri)?.use { out ->
                    FileInputStream(srcFile).use { input ->
                        input.copyTo(out)
                        out.flush()
                    }
                } ?: throw IllegalStateException("Failed to open MediaStore output stream")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(itemUri, values, null, null)
                return "Downloads/$finalName"
            } catch (e: Exception) {
                try {
                    resolver.delete(itemUri, null, null)
                } catch (_: Exception) {
                }
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val targetFile = File(downloadsDir, finalName)
            srcFile.copyTo(targetFile, overwrite = true)
            return targetFile.absolutePath
        }
    }

    private fun getFileName(uri: Uri): String? {
        var result: String? = null
        if (uri.scheme == "content") {
            try {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val columnIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (columnIndex != -1) {
                            result = cursor.getString(columnIndex)
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }
        if (result == null) {
            result = uri.path
            val cut = result?.lastIndexOf('/') ?: -1
            if (cut != -1) {
                result = result?.substring(cut + 1)
            }
        }
        return result
    }

    private fun copyUriToTempFile(uri: Uri, fileName: String, uniquePrefix: String = ""): File? {
        return try {
            val safeName = sanitizeFileName(fileName)
            val incomingDir = File(cacheDir, "incoming_docs").apply { mkdirs() }
            val tempFile = File(incomingDir, "${uniquePrefix}${safeName}")
            val inputStream: InputStream? = contentResolver.openInputStream(uri)
            if (inputStream == null) return null
            inputStream.use { input ->
                FileOutputStream(tempFile).use { output ->
                    input.copyTo(output)
                }
            }
            if (tempFile.length() == 0L) null else tempFile
        } catch (e: Exception) {
            e.printStackTrace()
            null
        }
    }
}
