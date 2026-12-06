package com.yourcompany.telebirrbybr7

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.telephony.SmsManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // BEGIN: sequential SMS permission request
    private val SMS_PERMISSION_REQUEST_CODE = 100
    private var smsPermissionResult: MethodChannel.Result? = null
    // END: sequential SMS permission request

    private val SMS_SEND_CHANNEL = "sms_sender"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
        registerSmsSentReceiver()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "sms_channel",
                "SMS Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Used for sending SMS confirmations"
            }
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun registerSmsSentReceiver() {
        val sentReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (resultCode) {
                    android.app.Activity.RESULT_OK -> {
                        // SMS sent successfully
                        android.util.Log.d("SmsSender", "SMS sent successfully")
                    }
                    SmsManager.RESULT_ERROR_GENERIC_FAILURE -> {
                        android.util.Log.e("SmsSender", "Generic failure")
                    }
                    SmsManager.RESULT_ERROR_NO_SERVICE -> {
                        android.util.Log.e("SmsSender", "No service")
                    }
                    SmsManager.RESULT_ERROR_NULL_PDU -> {
                        android.util.Log.e("SmsSender", "Null PDU")
                    }
                    SmsManager.RESULT_ERROR_RADIO_OFF -> {
                        android.util.Log.e("SmsSender", "Radio off")
                    }
                }
            }
        }
        registerReceiver(sentReceiver, IntentFilter("SMS_SENT"), RECEIVER_EXPORTED)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        // BEGIN: sequential SMS permission request
        if (requestCode == SMS_PERMISSION_REQUEST_CODE) {
            val pendingResult = smsPermissionResult
            smsPermissionResult = null
            pendingResult?.success(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            )
        }
        // END: sequential SMS permission request
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // MethodChannel for sending SMS (Android 12+ compatible)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SMS_SEND_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // BEGIN: sequential SMS permission request
                    "requestSendPermission" -> {
                        if (smsPermissionResult != null) {
                            result.error(
                                "PERMISSION_REQUEST_IN_PROGRESS",
                                "An SMS permission request is already in progress.",
                                null
                            )
                        } else if (
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.SEND_SMS
                            ) == PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else {
                            smsPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.SEND_SMS),
                                SMS_PERMISSION_REQUEST_CODE
                            )
                        }
                    }
                    // END: sequential SMS permission request
                    "sendSms" -> {
                        if (
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.SEND_SMS
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            result.error(
                                "SMS_PERMISSION_DENIED",
                                "SMS send permission has not been granted.",
                                null
                            )
                            return@setMethodCallHandler
                        }

                        val phone = call.argument<String>("phone") ?: ""
                        val message = call.argument<String>("message") ?: ""

                        try {
                            val smsManager = SmsManager.getDefault()
                            val parts = smsManager.divideMessage(message)
                            val sentIntents = ArrayList<PendingIntent>()
                            val deliveryIntents = ArrayList<PendingIntent>()

                            for (i in parts.indices) {
                                sentIntents.add(
                                    PendingIntent.getBroadcast(
                                        this,
                                        i,
                                        Intent("SMS_SENT"),
                                        PendingIntent.FLAG_IMMUTABLE
                                    )
                                )
                                deliveryIntents.add(
                                    PendingIntent.getBroadcast(
                                        this,
                                        i,
                                        Intent("SMS_DELIVERED"),
                                        PendingIntent.FLAG_IMMUTABLE
                                    )
                                )
                            }

                            if (parts.size == 1) {
                                smsManager.sendTextMessage(
                                    phone,
                                    null,
                                    message,
                                    sentIntents.firstOrNull(),
                                    deliveryIntents.firstOrNull()
                                )
                            } else {
                                smsManager.sendMultipartTextMessage(
                                    phone,
                                    null,
                                    parts,
                                    sentIntents,
                                    deliveryIntents
                                )
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SMS_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        super.onDestroy()
        // Unregister to avoid leaks
        try {
            unregisterReceiver(object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {}
            })
        } catch (e: Exception) {
            // Receiver not registered
        }
    }
}