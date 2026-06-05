package com.e2eechat.mobile

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import android.os.StatFs
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.hardware.fingerprint.FingerprintManager
import android.content.pm.PackageManager
import java.io.File

class MainActivity : FlutterActivity() {
	private val CHANNEL = "e2ee/update"
	private val PRIVACY_CHANNEL = "e2ee/privacy"
	private val STORAGE_CHANNEL = "e2ee/storage"
	private val BIOMETRIC_CHANNEL = "e2ee/biometric_auth"
	private val FOREGROUND_SYNC_CHANNEL = "e2ee/foreground_sync"
	private val SCREEN_SECURITY_CHANNEL = "e2ee_chat/screen_security"
	private var screenSecurityChannel: MethodChannel? = null

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
			when (call.method) {
				"installApk" -> {
					val filePath = call.argument<String>("filePath")
					if (filePath == null) {
						result.error("no_file", "filePath is null", null)
						return@setMethodCallHandler
					}
					try {
						installApk(filePath)
						result.success(true)
					} catch (e: Exception) {
						result.error("install_error", e.message, null)
					}
				}
				else -> result.notImplemented()
			}
		}

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PRIVACY_CHANNEL).setMethodCallHandler { call, result ->
			when (call.method) {
				"setSecureScreen" -> {
					val enabled = call.argument<Boolean>("enabled") ?: false
					try {
						if (enabled) {
							window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
						} else {
							window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
						}
						result.success(true)
					} catch (e: Exception) {
						result.error("privacy_error", e.message, null)
					}
				}
				else -> result.notImplemented()
			}
		}

		screenSecurityChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_SECURITY_CHANNEL)
		screenSecurityChannel?.setMethodCallHandler { call, result ->
			when (call.method) {
				"isCaptured" -> result.success(false)
				else -> result.notImplemented()
			}
		}

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
			when (call.method) {
				"getTotalStorageBytes" -> {
					try {
						val stat = StatFs(filesDir.absolutePath)
						val total = stat.totalBytes
						result.success(total)
					} catch (e: Exception) {
						result.error("storage_error", e.message, null)
					}
				}
				"getAppStorageBytes" -> {
					try {
						result.success(directorySize(File(applicationInfo.dataDir)))
					} catch (e: Exception) {
						result.error("storage_error", e.message, null)
					}
				}
				else -> result.notImplemented()
			}
		}

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BIOMETRIC_CHANNEL).setMethodCallHandler { call, result ->
			when (call.method) {
				"availableBiometrics" -> result.success(availableBiometrics())
				"authenticate" -> {
					val reason = call.argument<String>("reason") ?: "解锁应用"
					authenticateBiometric(reason, result)
				}
				else -> result.notImplemented()
			}
		}

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FOREGROUND_SYNC_CHANNEL).setMethodCallHandler { call, result ->
			when (call.method) {
				"start" -> {
					try {
						val intent = Intent(this, ForegroundSyncService::class.java)
						if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
							startForegroundService(intent)
						} else {
							startService(intent)
						}
						result.success(true)
					} catch (e: Exception) {
						result.error("foreground_sync_error", e.message, null)
					}
				}
				"stop" -> {
					try {
						stopService(Intent(this, ForegroundSyncService::class.java))
						result.success(true)
					} catch (e: Exception) {
						result.error("foreground_sync_error", e.message, null)
					}
				}
				"isRunning" -> result.success(ForegroundSyncService.isRunning)
				else -> result.notImplemented()
			}
		}
	}

	override fun onResume() {
		super.onResume()
		screenSecurityChannel?.invokeMethod("screenCaptureChanged", mapOf("isCaptured" to false))
	}

	private fun availableBiometrics(): List<String> {
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
			val manager = getSystemService(BiometricManager::class.java)
			if (manager != null && manager.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS) {
				val labels = mutableListOf<String>()
				if (packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)) labels.add("指纹")
				if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && packageManager.hasSystemFeature(PackageManager.FEATURE_FACE)) labels.add("面容")
				if (labels.isEmpty()) labels.add("系统生物识别")
				return labels
			}
			return emptyList()
		}
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
			val manager = getSystemService(FingerprintManager::class.java)
			@Suppress("DEPRECATION")
			if (manager != null && manager.isHardwareDetected && manager.hasEnrolledFingerprints()) {
				return listOf("指纹")
			}
		}
		return emptyList()
	}

	private fun directorySize(file: File): Long {
		if (!file.exists()) return 0L
		if (file.isFile) return file.length()
		var total = 0L
		file.listFiles()?.forEach { child ->
			total += directorySize(child)
		}
		return total
	}

	private fun authenticateBiometric(reason: String, result: MethodChannel.Result) {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || availableBiometrics().isEmpty()) {
			result.success(false)
			return
		}
		var completed = false
		fun finish(ok: Boolean) {
			if (completed) return
			completed = true
			result.success(ok)
		}
		val prompt = BiometricPrompt.Builder(this)
			.setTitle("应用锁")
			.setSubtitle(reason)
			.setNegativeButton("取消", mainExecutor) { _, _ ->
				finish(false)
			}
			.build()
		prompt.authenticate(
			android.os.CancellationSignal(),
			mainExecutor,
			object : BiometricPrompt.AuthenticationCallback() {
				override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
					finish(true)
				}

				override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
					finish(false)
				}

				override fun onAuthenticationFailed() {
					// Keep the system prompt open. Do not count this in Dart failure counters.
				}
			}
		)
	}

	private fun installApk(path: String) {
		val file = File(path)
		if (!file.exists()) throw Exception("APK not found: $path")

		// For Android O and above, check if the app can request package installs
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			val packageManager = this.packageManager
			if (!packageManager.canRequestPackageInstalls()) {
				val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
				intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
				startActivity(intent)
				throw Exception("需要允许安装未知来源，请在设置中允许后重试")
			}
		}

		val apkUri: Uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
		val intent = Intent(Intent.ACTION_VIEW)
		intent.setDataAndType(apkUri, "application/vnd.android.package-archive")
		intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
		intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
		startActivity(intent)
	}
}
