package com.nipuldaki.kharchamate

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    companion object {
        const val ACTION_ADD_EXPENSE = "com.nipuldaki.kharchamate.ACTION_ADD_EXPENSE"
        const val ACTION_SCAN_BILL = "com.nipuldaki.kharchamate.ACTION_SCAN_BILL"

        private const val QUICK_ACTIONS_CHANNEL = "com.nipuldaki.kharchamate/quick_actions"
        private const val SMS_READER_CHANNEL = "com.nipuldaki.kharchamate/sms_reader"
        private const val SMS_PERMISSION_REQUEST_CODE = 2042
    }

    private var pendingWidgetAction: String? = null
    private var quickActionsChannel: MethodChannel? = null
    private var pendingSmsPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractWidgetAction(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = extractWidgetAction(intent)
        if (action != null) {
            quickActionsChannel?.invokeMethod("onWidgetAction", action)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        quickActionsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            QUICK_ACTIONS_CHANNEL,
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialWidgetAction" -> {
                        val action = pendingWidgetAction
                        pendingWidgetAction = null
                        result.success(action)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SMS_READER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasSmsPermission" -> {
                    result.success(hasReadSmsPermission())
                }
                "requestSmsPermission" -> {
                    if (hasReadSmsPermission()) {
                        result.success(true)
                    } else {
                        pendingSmsPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.READ_SMS),
                            SMS_PERMISSION_REQUEST_CODE,
                        )
                    }
                }
                "getRecentSms" -> {
                    if (!hasReadSmsPermission()) {
                        result.success(emptyList<Map<String, Any>>())
                        return@setMethodCallHandler
                    }
                    val days = call.argument<Int>("days") ?: 7
                    val limit = call.argument<Int>("limit") ?: 40
                    result.success(readRecentInboxSms(days, limit))
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingSmsPermissionResult?.success(granted)
            pendingSmsPermissionResult = null
        }
    }

    private fun extractWidgetAction(intent: Intent?): String? {
        val action = when (intent?.action) {
            ACTION_ADD_EXPENSE -> "add_expense"
            ACTION_SCAN_BILL -> "scan_bill"
            else -> null
        }
        if (action != null) {
            pendingWidgetAction = action
        }
        return action
    }

    private fun hasReadSmsPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_SMS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun readRecentInboxSms(days: Int, limit: Int): List<Map<String, Any>> {
        val messages = mutableListOf<Map<String, Any>>()
        val minTimestamp = System.currentTimeMillis() - (days.toLong() * 24L * 60L * 60L * 1000L)
        val uri = Uri.parse("content://sms/inbox")
        val projection = arrayOf("_id", "address", "body", "date")
        val selection = "date >= ?"
        val selectionArgs = arrayOf(minTimestamp.toString())

        try {
            contentResolver.query(
                uri,
                projection,
                selection,
                selectionArgs,
                "date DESC",
            )?.use { cursor ->
                val idIdx = cursor.getColumnIndex("_id")
                val addressIdx = cursor.getColumnIndex("address")
                val bodyIdx = cursor.getColumnIndex("body")
                val dateIdx = cursor.getColumnIndex("date")

                while (cursor.moveToNext() && messages.size < limit) {
                    val id = if (idIdx >= 0) cursor.getString(idIdx) ?: "" else ""
                    val address = if (addressIdx >= 0) cursor.getString(addressIdx) ?: "" else ""
                    val body = if (bodyIdx >= 0) cursor.getString(bodyIdx) ?: "" else ""
                    val date = if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L

                    if (body.isNotBlank()) {
                        messages.add(
                            mapOf(
                                "id" to id,
                                "address" to address,
                                "body" to body,
                                "date" to date,
                            ),
                        )
                    }
                }
            }
        } catch (_: Exception) {
            // Gracefully return whatever was collected.
        }
        return messages
    }
}
