package com.e2eechat.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder

class ForegroundSyncService : Service() {
	companion object {
		const val CHANNEL_ID = "background_sync"
		const val NOTIFICATION_ID = 7001
		@Volatile
		var isRunning: Boolean = false
			private set
	}

	override fun onCreate() {
		super.onCreate()
		isRunning = true
		createChannel()
	}

	override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
		startForeground(NOTIFICATION_ID, buildNotification())
		return START_STICKY
	}

	override fun onDestroy() {
		isRunning = false
		super.onDestroy()
	}

	override fun onBind(intent: Intent?): IBinder? = null

	private fun createChannel() {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
		val manager = getSystemService(NotificationManager::class.java)
		val channel = NotificationChannel(
			CHANNEL_ID,
			"后台同步",
			NotificationManager.IMPORTANCE_LOW
		).apply {
			description = "用于及时接收新消息通知"
			setShowBadge(false)
		}
		manager.createNotificationChannel(channel)
	}

	private fun buildNotification(): Notification {
		val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
		val pendingIntent = PendingIntent.getActivity(
			this,
			0,
			launchIntent,
			PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
		)
		val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			Notification.Builder(this, CHANNEL_ID)
		} else {
			@Suppress("DEPRECATION")
			Notification.Builder(this)
		}
		return builder
			.setSmallIcon(applicationInfo.icon)
			.setContentTitle("匿爪正在后台同步")
			.setContentText("用于及时接收新消息通知")
			.setContentIntent(pendingIntent)
			.setOngoing(true)
			.setShowWhen(false)
			.build()
	}
}
