package com.example.app_picgo

import android.app.Notification
import android.app.Person
import android.os.Build
import android.os.Bundle
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log

// 12/13: 채팅+(RCS)로 온 거래처 답장은 "문자 도착" 신호가 없어서, 메시지 앱의 알림을 읽어 받음.
// 설정에서 사용자가 '알림 접근'을 직접 켜야 동작. 메시지 앱(문자 앱) 알림만 보고, 보낸 사람 후보와 내용만 MainActivity로 넘김.
// MainActivity가 답을 기다리는 거래처인지 가려서 맞을 때만 앱(Dart)으로 넘김. 번호·내용은 로그에 남기지 않음
class ReplyNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val cb = onMessage ?: return // 앱이 답을 기다리는 중이 아니면 아무것도 읽지 않음
        if (sbn == null || sbn.packageName == packageName || !isMessagingApp(sbn.packageName)) return
        try {
            val n = sbn.notification ?: return
            if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
            val ex = n.extras ?: return
            val who = ArrayList<String>()
            ex.getCharSequence(Notification.EXTRA_TITLE)?.let { who.add(it.toString()) }
            ex.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.let { who.add(it.toString()) }
            var text = ex.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""
            // 대화형 알림이면 마지막 메시지와 보낸 사람
            val msgs = ex.getParcelableArray(Notification.EXTRA_MESSAGES)
            val last = if (msgs != null && msgs.isNotEmpty()) msgs[msgs.size - 1] as? Bundle else null
            if (last != null) {
                last.getCharSequence("text")?.let { text = it.toString() }
                last.getCharSequence("sender")?.let { who.add(it.toString()) }
                if (Build.VERSION.SDK_INT >= 28) {
                    @Suppress("DEPRECATION")
                    (last.getParcelable<Person>("sender_person"))?.let { p ->
                        p.name?.let { who.add(it.toString()) }
                        p.uri?.let { who.add(it) }
                    }
                }
            }
            if (Build.VERSION.SDK_INT >= 28) {
                @Suppress("DEPRECATION")
                ex.getParcelableArrayList<Person>(Notification.EXTRA_PEOPLE_LIST)?.forEach { p ->
                    p.name?.let { who.add(it.toString()) }
                    p.uri?.let { who.add(it) }
                }
            }
            @Suppress("DEPRECATION")
            ex.getStringArray(Notification.EXTRA_PEOPLE)?.forEach { who.add(it) }
            n.shortcutId?.let { who.add(it) }
            sbn.tag?.let { who.add(it) }
            if (text.isEmpty() || who.isEmpty()) return
            cb(who, text)
        } catch (e: Exception) {
            Log.w(TAG, "알림 읽기 실패: ${e.javaClass.simpleName}")
        }
    }

    private fun isMessagingApp(pkg: String): Boolean =
        pkg in MESSAGING || pkg == try {
            Telephony.Sms.getDefaultSmsPackage(this)
        } catch (_: Exception) {
            null
        }

    companion object {
        /// 답을 기다리는 동안만 MainActivity가 넣어 둠 (보낸 사람 후보들, 내용)
        @JvmStatic
        @Volatile
        var onMessage: ((List<String>, String) -> Unit)? = null

        private val MESSAGING = setOf("com.samsung.android.messaging", "com.google.android.apps.messaging")
        private const val TAG = "PicgoSms"
    }
}
