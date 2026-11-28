package dev.sadhana.sadhana

import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : FlutterActivity() {
    private var databaseChannel: MethodChannel? = null
    private var timerChannel: MethodChannel? = null
    private var backupPickerResult: MethodChannel.Result? = null
    private val practiceTimer by lazy { PracticeTimer(applicationContext) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val database = DiaryDatabase.open(applicationContext)
        val backup = DiaryBackup(database)
        databaseChannel = MethodChannel(
            messenger,
            "dev.sadhana.diary/database",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                try {
                    if (call.method == "pickBackupFile") {
                        val export = call.argument<Boolean>("export") == true
                        runOnUiThread { pickBackupFile(export, result) }
                        return@setMethodCallHandler
                    }
                    val value = synchronized(database) {
                        when (call.method) {
                            "preferences" -> database.preferences()
                            "savePractice" -> database.savePractice(call)
                            "setActive" -> database.setActive(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<Boolean>("active"))
                            )
                            "setLanguage" -> {
                                val language = requireNotNull(call.argument<String>("language"))
                                require(language == "ru" || language == "en")
                                database.setSetting("language", language)
                            }
                            "setTimerSettings" -> database.setTimerSettings(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<Map<String, Any>>("settings"))
                            )
                            "days" -> database.days()
                            "setFormula" -> database.setFormula(
                                requireNotNull(call.argument<String>("id")),
                                call.argument<String>("source"),
                                call.argument<Number>("coefficient")?.toDouble()
                            )
                            "entries" -> database.entries(
                                requireNotNull(call.argument<String>("first")),
                                requireNotNull(call.argument<String>("last"))
                            )
                            "practiceEntries" -> database.practiceEntries(
                                requireNotNull(call.argument<String>("id"))
                            )
                            "save" -> database.save(call)
                            "delete" -> database.delete(requireNotNull(call.argument<Number>("id")).toLong())
                            "exportBackup" -> {
                                val uri = backupUri(call.argument<String>("uri"))
                                backup.exportTo { checkNotNull(contentResolver.openOutputStream(uri, "wt")) }
                            }
                            "importBackup" -> {
                                val uri = backupUri(call.argument<String>("uri"))
                                val file = File.createTempFile("diary-import-", ".db", cacheDir)
                                try {
                                    checkNotNull(contentResolver.openInputStream(uri)).use { input ->
                                        file.outputStream().use { input.copyTo(it) }
                                    }
                                    backup.importFrom(file)
                                } finally {
                                    SQLiteDatabase.deleteDatabase(file)
                                }
                            }
                            else -> {
                                result.notImplemented()
                                return@setMethodCallHandler
                            }
                        }
                    }
                    result.success(if (value == Unit) null else value)
                } catch (_: PastDayException) {
                    result.error("past_day", null, null)
                } catch (exception: Exception) {
                    result.error("database", exception.message, null)
                }
            }
        }
        timerChannel = MethodChannel(messenger, "dev.sadhana.diary/timer").also { channel ->
            channel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            val interval = call.argument<Number>("intervalSeconds")?.toLong()
                            val wakeMinutes = call.argument<Int>("wakeMinutes")
                            if (wakeMinutes != null && !WakeAlarm.canSchedule(this)) {
                                result.error("alarm_permission", null, null)
                                return@setMethodCallHandler
                            }
                            startTimer(requireNotNull(call.argument<String>("practiceId")), interval, wakeMinutes, call.argument<Boolean>("russian") == true)
                            result.success(null)
                        }
                        "session" -> result.success(practiceTimer.session())
                        "elapsed" -> result.success(practiceTimer.elapsed())
                        "finish" -> {
                            val elapsed = practiceTimer.elapsed()
                            stopTimer()
                            result.success(elapsed)
                        }
                        "openAlarmSettings" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !WakeAlarm.canSchedule(this)) {
                                startActivity(Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    Uri.fromParts("package", packageName, null)
                                ))
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (exception: Exception) {
                    result.error("timer", exception.message, null)
                }
            }
        }
    }

    private fun backupUri(value: String?): Uri =
        Uri.parse(requireNotNull(value)).also { require(it.scheme == "content") }

    @Suppress("DEPRECATION")
    private fun pickBackupFile(export: Boolean, result: MethodChannel.Result) {
        if (backupPickerResult != null) {
            result.error("backup_picker_busy", null, null)
            return
        }
        val intent = if (export) {
            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                type = "application/vnd.sqlite3"
                val timestamp = SimpleDateFormat("yyyy-MM-dd_HH-mm-ss", Locale.ROOT).format(Date())
                putExtra(Intent.EXTRA_TITLE, "sadhana-$timestamp.db")
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "*/*" }
        }
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        backupPickerResult = result
        try {
            startActivityForResult(intent, BACKUP_FILE_REQUEST)
        } catch (exception: Exception) {
            backupPickerResult = null
            result.error("backup_picker", exception.message, null)
        }
    }

    @Deprecated("Android document picker result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == BACKUP_FILE_REQUEST) {
            val result = backupPickerResult
            backupPickerResult = null
            result?.success(if (resultCode == RESULT_OK) data?.data?.toString() else null)
        }
    }

    private fun startTimer(practiceId: String, interval: Long?, wakeMinutes: Int?, russian: Boolean) {
        check(practiceTimer.session() == null)
        val startedAt = SystemClock.elapsedRealtime()
        require(interval == null || interval in 1..IntervalTickWave.MAX_INTERVAL_SECONDS)
        require(wakeMinutes == null || wakeMinutes > 0)
        WakeAlarm.cancel(this)
        try {
            practiceTimer.start(practiceId, startedAt)
            if (wakeMinutes != null) WakeAlarm.schedule(this, startedAt + wakeMinutes * 60_000L)
            if (interval != null) {
                val intent = IntervalTimerService.intent(this, startedAt, interval, russian)
                checkNotNull(if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(intent)
                } else {
                    startService(intent)
                })
            }
        } catch (exception: Exception) {
            stopTimer()
            throw exception
        }
    }

    private fun stopTimer() {
        practiceTimer.clear()
        stopService(Intent(this, IntervalTimerService::class.java))
        WakeAlarm.cancel(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        backupPickerResult?.success(null)
        backupPickerResult = null
        databaseChannel?.setMethodCallHandler(null)
        timerChannel?.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val BACKUP_FILE_REQUEST = 747
    }
}
