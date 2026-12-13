package com.example.app_picgo

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// 12/13: 발주 문자를 문자 앱을 열지 않고 앱 안에서 바로 보냄 (lib/services/sms_service.dart가 부름).
// 처음 한 번만 문자 권한 허용 창. 돌려주는 값: "sent" 보냄 · "pending" 보냈는데 결과가 늦음 ·
// "denied" 권한 거절 · "failed" 못 보냄(유심 없음·비행기 모드 등) → 앱은 거절·실패 때 문자 앱을 대신 염
class MainActivity : FlutterActivity() {
    private var afterPermission: ((Boolean) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "picgo/sms").setMethodCallHandler { call, result ->
            if (call.method != "send") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val phone = call.argument<String>("phone") ?: ""
            val body = call.argument<String>("body") ?: ""
            if (phone.isEmpty() || body.isEmpty()) {
                result.success("failed")
                return@setMethodCallHandler
            }
            Log.i(TAG, "문자 바로 보내기 요청")
            if (checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED) {
                sendSms(phone, body) { result.success(it) }
            } else {
                afterPermission?.invoke(false) // 앞서 기다리던 요청은 거절로 끝냄
                afterPermission = { ok -> if (ok) sendSms(phone, body) { result.success(it) } else result.success("denied") }
                requestPermissions(arrayOf(Manifest.permission.SEND_SMS), REQ_SMS)
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_SMS) return
        val next = afterPermission
        afterPermission = null
        next?.invoke(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
    }

    // 긴 문자는 나눠서 보내고, 나눈 조각이 모두 보내졌는지 확인 (20초 안에 결과가 안 오면 "pending")
    private fun sendSms(phone: String, body: String, done: (String) -> Unit) {
        try {
            // 12/13: 기기에 따라 getSystemService가 null이면 예전 방식으로
            @Suppress("DEPRECATION")
            val sms: SmsManager = (if (Build.VERSION.SDK_INT >= 31) getSystemService(SmsManager::class.java) else null)
                ?: SmsManager.getDefault()
            // 12/13: divideMessage가 기기·통신사 설정에 따라 '전화 상태' 권한(getGroupIdLevel1)을 요구해 막히면 직접 나눔
            val parts: ArrayList<String> = try {
                sms.divideMessage(body)
            } catch (e: SecurityException) {
                Log.i(TAG, "문자 나누기를 앱에서 직접 함")
                splitSms(body)
            }
            val action = "$packageName.SMS_SENT.${System.nanoTime()}"
            var left = parts.size
            var failed = false
            var finished = false
            var receiver: BroadcastReceiver? = null
            val finish = { r: String ->
                if (!finished) {
                    finished = true
                    try {
                        receiver?.let { unregisterReceiver(it) }
                    } catch (_: Exception) {
                    }
                    done(r)
                }
            }
            receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    if (resultCode != Activity.RESULT_OK) {
                        failed = true
                        Log.w(TAG, "문자 전송 결과 코드 $resultCode") // 번호·내용은 남기지 않음
                    }
                    left -= 1
                    if (left <= 0) finish(if (failed) "failed" else "sent")
                }
            }
            val filter = IntentFilter(action)
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            val sent = ArrayList<PendingIntent>()
            for (k in parts.indices) {
                val intent = Intent(action).setPackage(packageName)
                sent.add(PendingIntent.getBroadcast(this, k, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT))
            }
            Log.i(TAG, "문자 보내는 중 (${parts.size}조각)")
            if (parts.size <= 1) {
                sms.sendTextMessage(phone, null, body, sent[0], null)
            } else {
                sms.sendMultipartTextMessage(phone, null, parts, sent, null)
            }
            Handler(Looper.getMainLooper()).postDelayed({ finish(if (failed) "failed" else "pending") }, 20000)
        } catch (e: Exception) {
            Log.w(TAG, "문자 보내기 실패: ${e.javaClass.simpleName} ${e.message ?: ""}")
            done("failed")
        }
    }

    companion object {
        /// 문자 한 통 길이로 나눔: 영문·숫자만이면 160자(나누면 153자), 한글 등이 섞이면 70자(나누면 67자)
        /// 이모지처럼 두 칸짜리 글자는 가운데서 자르지 않음
        @JvmStatic
        fun splitSms(body: String): ArrayList<String> {
            // [ ] { } \ ^ ~ | ` 는 GSM 기본 글자가 아니라서 한글처럼 70자 기준
            val gsm = body.all { (it.code in 0x20..0x7E && it !in "[]{}\\^~|`") || it == '\n' || it == '\r' }
            val single = if (gsm) 160 else 70
            val multi = if (gsm) 153 else 67
            val out = ArrayList<String>()
            if (body.length <= single) {
                out.add(body)
                return out
            }
            var i = 0
            while (i < body.length) {
                var end = minOf(i + multi, body.length)
                if (end < body.length && Character.isHighSurrogate(body[end - 1])) end -= 1
                out.add(body.substring(i, end))
                i = end
            }
            return out
        }

        private const val REQ_SMS = 7155
        private const val TAG = "PicgoSms"
    }
}
