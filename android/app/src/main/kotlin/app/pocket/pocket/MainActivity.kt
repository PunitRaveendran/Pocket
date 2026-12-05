package app.pocket.pocket

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Telephony
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private val KEYSTORE_CHANNEL = "app.pocket.pocket/keystore"
    private val SMS_CHANNEL = "app.pocket.pocket/sms"
    private val PDF_CHANNEL = "app.pocket.pocket/pdf_export"
    private val PDF_IMPORT_CHANNEL = "app.pocket.pocket/pdf_import"
    private val KEY_ALIAS = "pocket_credentials_key"
    private val ANDROID_KEYSTORE = "AndroidKeyStore"
    private val TRANSFORMATION = "AES/GCM/NoPadding"
    private val GCM_TAG_LENGTH = 128
    private val SMS_REQ_CODE = 2001
    private val PDF_PICK_REQ_CODE = 2002
    private var pendingSmsPermissionResult: MethodChannel.Result? = null
    private var pendingPdfPickResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        optimizeDisplayForHighRefreshRate()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Keystore Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, KEYSTORE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "encrypt" -> {
                    val input = call.argument<String>("data") ?: ""
                    try {
                        val encrypted = encryptString(input)
                        result.success(encrypted)
                    } catch (e: Exception) {
                        result.error("KEYSTORE_ENCRYPT_ERROR", e.message, null)
                    }
                }
                "decrypt" -> {
                    val input = call.argument<String>("data") ?: ""
                    try {
                        val decrypted = decryptString(input)
                        result.success(decrypted)
                    } catch (e: Exception) {
                        result.error("KEYSTORE_DECRYPT_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // SMS Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SMS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> {
                    val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED
                    result.success(granted)
                }
                "requestPermission" -> {
                    val alreadyGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED
                    if (alreadyGranted) {
                        result.success(true)
                    } else {
                        pendingSmsPermissionResult = result
                        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.READ_SMS), SMS_REQ_CODE)
                    }
                }
                "readSms" -> {
                    val hasPerm = ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED
                    if (!hasPerm) {
                        result.error("PERMISSION_DENIED", "READ_SMS permission not granted", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val sinceMs = (call.argument<Number>("sinceMs"))?.toLong() ?: 0L
                        val limit = (call.argument<Number>("limit"))?.toInt() ?: 200
                        val messages = queryInboxSms(sinceMs, limit)
                        result.success(messages)
                    } catch (e: Exception) {
                        result.error("SMS_QUERY_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // File Export & Open Channel (PDF & CSV/Excel)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PDF_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "savePdfToDownloads" -> {
                    try {
                        val bytes = call.argument<ByteArray>("bytes")
                        val filename = call.argument<String>("filename") ?: "Pocket_Statement.pdf"
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_BYTES", "Bytes cannot be empty", null)
                            return@setMethodCallHandler
                        }
                        val map = saveFileToDownloads(bytes, filename, "application/pdf")
                        result.success(map)
                    } catch (e: Exception) {
                        result.error("SAVE_PDF_ERROR", e.message, null)
                    }
                }
                "saveFileToDownloads" -> {
                    try {
                        val bytes = call.argument<ByteArray>("bytes")
                        val filename = call.argument<String>("filename") ?: "Pocket_Export.csv"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_BYTES", "Bytes cannot be empty", null)
                            return@setMethodCallHandler
                        }
                        val map = saveFileToDownloads(bytes, filename, mimeType)
                        result.success(map)
                    } catch (e: Exception) {
                        result.error("SAVE_FILE_ERROR", e.message, null)
                    }
                }
                "openPdf" -> {
                    try {
                        val uriStr = call.argument<String>("uri")
                        val path = call.argument<String>("path")
                        openFileIntent(uriStr, path, "application/pdf", "Open Statement")
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_PDF_ERROR", e.message, null)
                    }
                }
                "openFile" -> {
                    try {
                        val uriStr = call.argument<String>("uri")
                        val path = call.argument<String>("path")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        val title = call.argument<String>("title") ?: "Open File"
                        openFileIntent(uriStr, path, mimeType, title)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_FILE_ERROR", e.message, null)
                    }
                }
                "sharePdf" -> {
                    try {
                        val uriStr = call.argument<String>("uri")
                        val path = call.argument<String>("path")
                        shareFileIntent(uriStr, path, "application/pdf", "Share Statement")
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_PDF_ERROR", e.message, null)
                    }
                }
                "shareFile" -> {
                    try {
                        val uriStr = call.argument<String>("uri")
                        val path = call.argument<String>("path")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        val title = call.argument<String>("title") ?: "Share File"
                        shareFileIntent(uriStr, path, mimeType, title)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FILE_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // PDF Statement Import Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PDF_IMPORT_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickPdfFile" -> {
                    if (pendingPdfPickResult != null) {
                        result.error("PICK_IN_PROGRESS", "A file picker is already open", null)
                        return@setMethodCallHandler
                    }
                    pendingPdfPickResult = result
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/pdf"
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/pdf"))
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, PDF_PICK_REQ_CODE)
                    } catch (e: Exception) {
                        pendingPdfPickResult = null
                        result.error("PDF_PICK_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun saveFileToDownloads(bytes: ByteArray, filename: String, mimeType: String): Map<String, Any> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val contentValues = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, contentValues)
                ?: throw Exception("Failed to insert MediaStore record")

            resolver.openOutputStream(uri)?.use { os ->
                os.write(bytes)
                os.flush()
            } ?: throw Exception("Failed to open output stream")

            contentValues.clear()
            contentValues.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, contentValues, null, null)

            val publicPath = "/storage/emulated/0/Download/$filename"
            return mapOf(
                "uri" to uri.toString(),
                "path" to publicPath,
                "filename" to filename
            )
        } else {
            val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, filename)
            file.writeBytes(bytes)
            android.media.MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf(mimeType), null)
            val uri = FileProvider.getUriForFile(this, "${applicationContext.packageName}.provider", file)
            return mapOf(
                "uri" to uri.toString(),
                "path" to file.absolutePath,
                "filename" to filename
            )
        }
    }

    private fun getFileUri(uriStr: String?, path: String?): Uri {
        if (!uriStr.isNullOrEmpty() && uriStr.startsWith("content://")) {
            return Uri.parse(uriStr)
        }
        if (!path.isNullOrEmpty()) {
            val file = File(path)
            if (file.exists()) {
                return try {
                    FileProvider.getUriForFile(this, "${applicationContext.packageName}.provider", file)
                } catch (e: Exception) {
                    Uri.fromFile(file)
                }
            }
        }
        throw Exception("No valid file URI or file path available")
    }

    private fun openFileIntent(uriStr: String?, path: String?, mimeType: String, title: String) {
        val uri = getFileUri(uriStr, path)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val chooser = Intent.createChooser(intent, title)
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(chooser)
    }

    private fun shareFileIntent(uriStr: String?, path: String?, mimeType: String, title: String) {
        val uri = getFileUri(uriStr, path)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(intent, title)
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(chooser)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_REQ_CODE) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingSmsPermissionResult?.success(granted)
            pendingSmsPermissionResult = null
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PDF_PICK_REQ_CODE) {
            val pending = pendingPdfPickResult
            pendingPdfPickResult = null
            if (pending == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                pending.success(null)
                return
            }

            try {
                val uri = data.data!!
                val payload = readPdfMetadataAndBytes(uri)
                pending.success(payload)
            } catch (e: Exception) {
                pending.error("PDF_READ_ERROR", e.message, null)
            }
        }
    }

    private fun readPdfMetadataAndBytes(uri: Uri): Map<String, Any> {
        var displayName = "statement.pdf"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) {
                    val name = cursor.getString(idx)
                    if (!name.isNullOrBlank()) {
                        displayName = name
                    }
                }
            }
        }
        val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw Exception("Unable to read selected PDF file")
        if (bytes.isEmpty()) {
            throw Exception("Selected PDF file is empty")
        }
        return mapOf(
            "filename" to displayName,
            "bytes" to bytes
        )
    }

    private fun queryInboxSms(sinceMs: Long, limit: Int): List<Map<String, Any>> {
        val messages = mutableListOf<Map<String, Any>>()
        val uri = Telephony.Sms.Inbox.CONTENT_URI
        val projection = arrayOf(
            Telephony.Sms._ID,
            Telephony.Sms.ADDRESS,
            Telephony.Sms.BODY,
            Telephony.Sms.DATE
        )
        val selection = if (sinceMs > 0) "${Telephony.Sms.DATE} >= ?" else null
        val selectionArgs = if (sinceMs > 0) arrayOf(sinceMs.toString()) else null
        val sortOrder = "${Telephony.Sms.DATE} DESC" + (if (limit > 0) " LIMIT $limit" else "")

        val cursor = contentResolver.query(uri, projection, selection, selectionArgs, sortOrder)
        cursor?.use {
            val idCol = it.getColumnIndexOrThrow(Telephony.Sms._ID)
            val addrCol = it.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
            val bodyCol = it.getColumnIndexOrThrow(Telephony.Sms.BODY)
            val dateCol = it.getColumnIndexOrThrow(Telephony.Sms.DATE)

            while (it.moveToNext()) {
                val id = it.getString(idCol) ?: ""
                val address = it.getString(addrCol) ?: ""
                val body = it.getString(bodyCol) ?: ""
                val date = it.getLong(dateCol)
                messages.add(
                    mapOf(
                        "id" to id,
                        "address" to address,
                        "body" to body,
                        "date" to date
                    )
                )
            }
        }
        return messages
    }

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        if (!keyStore.containsAlias(KEY_ALIAS)) {
            val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
            val spec = KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
            keyGenerator.init(spec)
            return keyGenerator.generateKey()
        }
        val entry = keyStore.getEntry(KEY_ALIAS, null) as KeyStore.SecretKeyEntry
        return entry.secretKey
    }

    private fun encryptString(plainText: String): String {
        if (plainText.isEmpty()) return ""
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val encryptedBytes = cipher.doFinal(plainText.toByteArray(Charsets.UTF_8))
        val ivBase64 = Base64.encodeToString(iv, Base64.NO_WRAP)
        val cipherBase64 = Base64.encodeToString(encryptedBytes, Base64.NO_WRAP)
        return "$ivBase64:$cipherBase64"
    }

    private fun decryptString(cipherTextWithIv: String): String {
        if (cipherTextWithIv.isEmpty()) return ""
        val parts = cipherTextWithIv.split(":")
        if (parts.size != 2) return ""
        val iv = Base64.decode(parts[0], Base64.NO_WRAP)
        val encryptedBytes = Base64.decode(parts[1], Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        val spec = GCMParameterSpec(GCM_TAG_LENGTH, iv)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), spec)
        val decryptedBytes = cipher.doFinal(encryptedBytes)
        return String(decryptedBytes, Charsets.UTF_8)
    }

    private fun optimizeDisplayForHighRefreshRate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val maxMode = display?.supportedModes?.maxByOrNull { it.refreshRate }
            if (maxMode != null) {
                val params = window.attributes
                params.preferredDisplayModeId = maxMode.modeId
                window.attributes = params
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val params = window.attributes
            params.preferredRefreshRate = 120f
            window.attributes = params
        }
    }
}
