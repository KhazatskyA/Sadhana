package dev.sadhana.sadhana

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

class MainActivity : FlutterActivity() {
    private var databaseChannel: MethodChannel? = null
    private var timerChannel: MethodChannel? = null
    private var alarmChannel: MethodChannel? = null
    private var soundChannel: MethodChannel? = null
    private var uiSoundChannel: MethodChannel? = null
    private var uiSounds: UiSounds? = null
    private var documentPickerResult: MethodChannel.Result? = null
    private var notificationPermissionResult: MethodChannel.Result? = null
    private var openTodayPending = false
    private var sessionPending: Map<String, String?>? = null
    private val practiceTimer by lazy { PracticeTimer(applicationContext) }
    private val practiceAudio by lazy { PracticeAudio(applicationContext) }
    private val timerSounds by lazy { TimerSoundSettings(applicationContext) }
    private var voicePreview: PracticeAnnouncement? = null
    private val soundPlayback by lazy { TimerSoundPlayback(applicationContext) }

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
                    if (call.method == "pickSetFile") {
                        val export = call.argument<Boolean>("export") == true
                        runOnUiThread {
                            val intent = if (export) Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                type = "application/json"
                                putExtra(Intent.EXTRA_TITLE, "sadhana-set.json")
                            } else Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "*/*" }
                            pickDocument(intent, BACKUP_FILE_REQUEST, result)
                        }
                        return@setMethodCallHandler
                    }
                    if (call.method == "openSetLink") {
                        val uri = Uri.parse(requireNotNull(call.argument<String>("url")))
                        require(uri.scheme in listOf("https", "http") && !uri.host.isNullOrBlank())
                        runOnUiThread {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("link", e.message, null)
                            }
                        }
                        return@setMethodCallHandler
                    }
                    if (call.method == "readSetFile" || call.method == "writeSetFile") {
                        val uri = documentUri(call.argument<String>("uri"))
                        if (call.method == "readSetFile") {
                            val bytes = ByteArray(512 * 1024 + 1)
                            var size = 0
                            checkNotNull(contentResolver.openInputStream(uri)).use { stream ->
                                while (size < bytes.size) {
                                    val count = stream.read(bytes, size, bytes.size - size)
                                    if (count < 0) break
                                    size += count
                                }
                            }
                            require(size < bytes.size)
                            result.success(bytes.copyOf(size))
                        } else {
                            val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                            checkNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
                            result.success(null)
                        }
                        return@setMethodCallHandler
                    }
                    if (call.method == "pickAudioFile") {
                        runOnUiThread {
                            pickDocument(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                type = "audio/*"
                                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                            }, AUDIO_FILE_REQUEST, result)
                        }
                        return@setMethodCallHandler
                    }
                    val value = synchronized(database) {
                        when (call.method) {
                            "preferences" -> {
                                PracticeAlarmScheduler.ensureScheduled(this, database)
                                database.preferences() + ("audioFiles" to practiceAudio.names())
                            }
                            "archiveSet" -> database.archiveSet(requireNotNull(call.argument<String>("id"))).also {
                                PracticeAlarmScheduler.refresh(this, database)
                            }
                            "saveSet" -> database.saveSet(call.argument<String>("id"),
                                requireNotNull(call.argument<String>("document")),
                                call.argument<String>("uid"), call.argument<List<Map<String, Any?>>>("current")
                            ).also {
                                if (call.hasArgument("current")) PracticeAlarmScheduler.refresh(this, database)
                            }
                            "savePractice" -> database.savePractice(call).also {
                                PracticeAlarmScheduler.refresh(this, database)
                            }
                            "setPracticeReminder" -> {
                                val enabled = requireNotNull(call.argument<Boolean>("enabled"))
                                if (enabled && !WakeAlarm.canSchedule(this)) {
                                    result.error("alarm_permission", null, null)
                                    return@setMethodCallHandler
                                }
                                val id = requireNotNull(call.argument<String>("practiceId"))
                                val reminder = requireNotNull(database.reminderFor(id)).copy(
                                    startedAt = if (enabled) System.currentTimeMillis() else 0L
                                )
                                val db = database.writableDatabase
                                db.beginTransaction()
                                try {
                                    database.saveReminder(reminder)
                                    PracticeAlarmScheduler.refresh(this, database)
                                    db.setTransactionSuccessful()
                                } finally {
                                    db.endTransaction()
                                }
                                reminder.toMap()
                            }
                            "practiceAlarms" -> database.practiceAlarms().map { it.toMap() }
                            "savePracticeAlarm", "setPracticeAlarmEnabled", "deletePracticeAlarm" ->
                                changePracticeAlarm(database, call)
                            "setActive" -> database.setActive(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<Boolean>("active"))
                            )
                            "setLanguage" -> {
                                val language = requireNotNull(call.argument<String>("language"))
                                require(language == "ru" || language == "en")
                                database.setSetting("language", language)
                            }
                            "setTheme" -> {
                                val theme = requireNotNull(call.argument<String>("theme"))
                                require(theme == "system" || theme == "light" || theme == "dark")
                                database.setSetting("theme", theme)
                            }
                            "setLastPracticeSet" -> {
                                val id = requireNotNull(call.argument<String>("id"))
                                require(id == DEFAULT_SET || id == SCHEDULE_SET || database.setting("$SET_PREFIX$id") != null)
                                database.setSetting("last_practice_set", id)
                            }
                            "setTimerFocus" -> {
                                val focus = requireNotNull(call.argument<String>("focus"))
                                require(focus == "minutes" || focus == "seconds")
                                database.setSetting("timer_focus", focus)
                            }
                            "setTimerSettings" -> database.setTimerSettings(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<Map<String, Any>>("settings"))
                            )
                            "addPracticeAudio" -> practiceAudio.add(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<List<String>>("uris")).map(::documentUri)
                            )
                            "removePracticeAudio" -> practiceAudio.remove(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<Int>("index"))
                            )
                            "days" -> database.days()
                            "progress" -> database.progress(requireNotNull(call.argument<String>("through")))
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
                            "saveComposite" -> database.saveComposite(call)
                            "delete" -> database.delete(requireNotNull(call.argument<Number>("id")).toLong())
                            "exportBackup" -> {
                                val uri = documentUri(call.argument<String>("uri"))
                                backup.exportTo { checkNotNull(contentResolver.openOutputStream(uri, "wt")) }
                            }
                            "importBackup" -> {
                                val uri = documentUri(call.argument<String>("uri"))
                                val file = File.createTempFile("diary-import-", ".db", cacheDir)
                                try {
                                    checkNotNull(contentResolver.openInputStream(uri)).use { input ->
                                        file.outputStream().use { input.copyTo(it) }
                                    }
                                    backup.importFrom(file).also {
                                        PracticeAlarmScheduler.refresh(this, database)
                                    }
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
                } catch (_: ScheduledMemberException) {
                    result.error("scheduled_member", null, null)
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
                            val wakeSeconds = call.argument<Number>("wakeSeconds")?.toLong()
                            val russian = call.argument<Boolean>("russian") == true
                            val plan = call.argument<List<Map<String, Any?>>>("steps")?.let { items ->
                                CompositePlan(russian, items.map {
                                    CompositePlan.Step(it["practiceId"] as String, it["title"] as String,
                                        it["seconds"] as Int, (it["intervalSeconds"] as Number?)?.toLong(),
                                        it["open"] == true)
                                })
                            }
                            if ((wakeSeconds != null || plan != null) && !WakeAlarm.canSchedule(this)) {
                                result.error("alarm_permission", null, null)
                                return@setMethodCallHandler
                            }
                            startTimer(requireNotNull(call.argument<String>("practiceId")), interval, wakeSeconds,
                                russian, plan, call.argument("alarmId"))
                            result.success(null)
                        }
                        "setWake" -> {
                            val seconds = call.argument<Number>("seconds")?.toLong()
                            if (seconds != null && !WakeAlarm.canSchedule(this)) {
                                result.error("alarm_permission", null, null)
                                return@setMethodCallHandler
                            }
                            moveWakeAlarm(seconds)
                            result.success(null)
                        }
                        "session" -> result.success(practiceTimer.session())
                        "pause" -> {
                            practiceTimer.pause()
                            restartTimerService()
                            result.success(null)
                        }
                        "resume" -> {
                            practiceTimer.resume()
                            restartTimerService()
                            result.success(null)
                        }
                        "completeStep" -> {
                            check(!practiceTimer.paused())
                            val index = requireNotNull(call.argument<Int>("step"))
                            if (practiceTimer.advance(index)) {
                                restartTimerService()
                            }
                            result.success(null)
                        }
                        "elapsed" -> result.success(practiceTimer.elapsed())
                        "finish" -> {
                            val elapsed = practiceTimer.elapsed()
                            stopTimer()
                            result.success(elapsed)
                        }
                        "openAlarmSettings" -> {
                            openExactAlarmSettings()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (exception: Exception) {
                    result.error("timer", exception.message, null)
                }
            }
        }
        soundChannel = MethodChannel(messenger, "dev.sadhana.diary/sounds").also { channel ->
            channel.setMethodCallHandler { call, result ->
                try {
                    fun sound() = requireNotNull(TimerSound.find(call.argument<String>("id")))
                    fun russian() = requireNotNull(call.argument<Boolean>("russian"))
                    when (call.method) {
                        "selections" -> result.success(mapOf(
                            "finish" to timerSounds.selected(TimerSoundKind.FINISH).id,
                            "tick" to timerSounds.selected(TimerSoundKind.TICK).id,
                            "volumes" to SoundLevel.entries.associate { it.key to timerSounds.percent(it) },
                            "voice" to timerSounds.voice(russian())
                        ))
                        "setVolume" -> {
                            val level = SoundLevel.entries.first { it.key == call.argument<String>("kind") }
                            timerSounds.saveVolume(level, requireNotNull(call.argument<Int>("percent")))
                            result.success(null)
                        }
                        "voices" -> listVoices(applicationContext, russian()) { result.success(it) }
                        "setVoice" -> {
                            timerSounds.saveVoice(russian(), call.argument<String>("name"))
                            result.success(null)
                        }
                        "previewVoice" -> {
                            stopPreview()
                            voicePreview = PracticeAnnouncement(applicationContext).also { it.preview(russian()) }
                            result.success(null)
                        }
                        "select" -> {
                            timerSounds.save(sound())
                            result.success(null)
                        }
                        "preview" -> {
                            stopPreview()
                            soundPlayback.play(sound(), alarm = call.argument<Boolean>("alarm") == true)
                            result.success(null)
                        }
                        "stopPreview" -> {
                            stopPreview()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (exception: RuntimeException) {
                    result.error("timer_sound", exception.message, null)
                }
            }
        }
        val interfaceSounds = UiSounds(applicationContext).also { uiSounds = it }
        // Our own tap sound replaces Android's click; with ours off, the
        // system setting decides again.
        window.decorView.isSoundEffectsEnabled = !interfaceSounds.enabled
        uiSoundChannel = MethodChannel(messenger, "dev.sadhana.diary/ui_sounds").also { channel ->
            channel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "play" -> {
                            interfaceSounds.play(requireNotNull(call.argument<String>("id")))
                            result.success(null)
                        }
                        "enabled" -> result.success(interfaceSounds.enabled)
                        "setEnabled" -> {
                            val enabled = requireNotNull(call.argument<Boolean>("enabled"))
                            interfaceSounds.enabled = enabled
                            window.decorView.isSoundEffectsEnabled = !enabled
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (exception: RuntimeException) {
                    result.error("ui_sound", exception.message, null)
                }
            }
        }
        openTodayPending = handleAlarmIntent(intent)
        alarmChannel = MethodChannel(messenger, "dev.sadhana.diary/alarms").also { channel ->
            channel.setMethodCallHandler { call, result ->
                try {
                    val russian = call.argument<Boolean>("russian") == true
                    when (call.method) {
                        "consumeStartSession" -> {
                            val session = sessionPending
                            sessionPending = null
                            result.success(session)
                        }
                        "consumeOpenToday" -> {
                            val openToday = openTodayPending
                            openTodayPending = false
                            result.success(openToday)
                        }
                        "permissions" -> result.success(mapOf(
                            "exact" to WakeAlarm.canSchedule(this),
                            "notifications" to PracticeAlarmService.notificationsEnabled(this, russian)
                        ))
                        "openExactSettings" -> {
                            openExactAlarmSettings()
                            result.success(null)
                        }
                        "enableNotifications" -> enableAlarmNotifications(result)
                        else -> result.notImplemented()
                    }
                } catch (exception: Exception) {
                    result.error("practice_alarm", exception.message, null)
                }
            }
        }
    }

    private fun changePracticeAlarm(database: DiaryDatabase, call: MethodCall): List<Map<String, Any>> {
        val id = call.argument<String>("id")
        when (call.method) {
            "savePracticeAlarm" -> {
                val practices = requireNotNull(call.argument<List<Map<String, String>>>("practices"))
                require(practices.size == 1)
                database.savePracticeAlarm(PracticeAlarm(
                    id ?: UUID.randomUUID().toString(),
                    requireNotNull(call.argument<Int>("minute")),
                    requireNotNull(call.argument<Int>("weekdays")),
                    requireNotNull(call.argument<Boolean>("enabled")),
                    practices.map { AlarmPractice(it.getValue("id"), it.getValue("ru"), it.getValue("en")) },
                    call.argument<Int>("ringMinutes") ?: PracticeAlarm.DEFAULT_RING_MINUTES,
                    call.argument<String>("sound")?.let { requireNotNull(TimerSound.find(it)) }
                        ?: TimerSoundKind.FINISH.defaultSound
                ))
            }
            "setPracticeAlarmEnabled" -> {
                val alarm = database.practiceAlarms().first { it.id == id }
                database.savePracticeAlarm(alarm.copy(enabled = requireNotNull(call.argument<Boolean>("enabled"))))
            }
            "deletePracticeAlarm" -> database.removePracticeAlarm(requireNotNull(id))
        }
        PracticeAlarmScheduler.refresh(this, database)
        return database.practiceAlarms().map { it.toMap() }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (handleAlarmIntent(intent)) {
            openTodayPending = true
            alarmChannel?.invokeMethod("openToday", null)
        }
    }

    private fun handleAlarmIntent(intent: Intent?): Boolean = when (intent?.action) {
        PracticeAlarmScheduler.OPEN_RINGING_ALARM -> {
            stopService(Intent(this, PracticeAlarmService::class.java))
            true
        }
        PracticeAlarmScheduler.OPEN_TODAY -> true
        PracticeAlarmScheduler.START_SESSION -> {
            stopService(Intent(this, PracticeAlarmService::class.java))
            getSystemService(android.app.NotificationManager::class.java).cancel(PracticeAlarmService.NOTIFICATION_ID)
            sessionPending = mapOf(
                "practiceId" to intent.getStringExtra(PracticeAlarmScheduler.SESSION_ID),
                "alarmId" to intent.getStringExtra(PracticeAlarmScheduler.ALARM_ID)
            )
            true
        }
        else -> false
    }

    private fun openExactAlarmSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !WakeAlarm.canSchedule(this)) {
            startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.fromParts("package", packageName, null)))
        }
    }

    private fun enableAlarmNotifications(result: MethodChannel.Result) {
        val state = getPreferences(MODE_PRIVATE)
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED &&
            (!state.getBoolean("asked_alarm_notifications", false) ||
                shouldShowRequestPermissionRationale(permission))
        ) {
            check(notificationPermissionResult == null)
            state.edit().putBoolean("asked_alarm_notifications", true).apply()
            notificationPermissionResult = result
            requestPermissions(arrayOf(permission), ALARM_NOTIFICATIONS_REQUEST)
            return
        }
        val manager = getSystemService(NotificationManager::class.java)
        val settings = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.areNotificationsEnabled() ->
                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, PracticeAlarmService.CHANNEL_ID)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O ->
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
        }
        startActivity(settings)
        result.success(null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == ALARM_NOTIFICATIONS_REQUEST) {
            notificationPermissionResult?.success(null)
            notificationPermissionResult = null
        }
    }

    private fun documentUri(value: String?): Uri =
        Uri.parse(requireNotNull(value)).also { require(it.scheme == "content") }

    private fun pickBackupFile(export: Boolean, result: MethodChannel.Result) {
        val intent = if (export) {
            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                type = "application/vnd.sqlite3"
                val timestamp = SimpleDateFormat("yyyy-MM-dd_HH-mm-ss", Locale.ROOT).format(Date())
                putExtra(Intent.EXTRA_TITLE, "sadhana-$timestamp.db")
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "*/*" }
        }
        pickDocument(intent, BACKUP_FILE_REQUEST, result)
    }

    @Suppress("DEPRECATION")
    private fun pickDocument(intent: Intent, request: Int, result: MethodChannel.Result) {
        if (documentPickerResult != null) {
            result.error("document_picker_busy", null, null)
            return
        }
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        documentPickerResult = result
        try {
            startActivityForResult(intent, request)
        } catch (exception: Exception) {
            documentPickerResult = null
            result.error("document_picker", exception.message, null)
        }
    }

    @Deprecated("Android document picker result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == BACKUP_FILE_REQUEST || requestCode == AUDIO_FILE_REQUEST) {
            val result = documentPickerResult
            documentPickerResult = null
            val selection = if (resultCode != RESULT_OK || data == null) null else when (requestCode) {
                AUDIO_FILE_REQUEST -> data.clipData?.let { clip ->
                    List(clip.itemCount) { clip.getItemAt(it).uri.toString() }
                } ?: listOfNotNull(data.data?.toString())
                else -> data.data?.toString()
            }
            result?.success(selection)
        }
    }

    private fun startTimer(practiceId: String, interval: Long?, wakeSeconds: Long?, russian: Boolean,
                           plan: CompositePlan?, alarmId: String?) {
        check(practiceTimer.session() == null)
        val startedAt = SystemClock.elapsedRealtime()
        require(interval == null || interval in 1..IntervalTickWave.MAX_INTERVAL_SECONDS)
        require(wakeSeconds == null || wakeSeconds > 0)
        val hasAudio = practiceAudio.paths(practiceId).isNotEmpty()
        WakeAlarm.cancel(this)
        try {
            practiceTimer.start(practiceId, startedAt, wakeSeconds, plan, alarmId)
            if (wakeSeconds != null) WakeAlarm.schedule(this, startedAt + wakeSeconds * 1_000L)
            if (interval != null || hasAudio || plan != null) {
                val intent = IntervalTimerService.intent(this, startedAt, interval, russian, practiceId)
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

    /**
     * Moves (or sets, or clears) the wake-up alarm of the running session:
     * the countdown on the dial now ends [seconds] after the start.
     */
    private fun moveWakeAlarm(seconds: Long?) {
        val startedAt = checkNotNull(practiceTimer.startedAt()) { "No running timer" }
        require(seconds == null || seconds > practiceTimer.elapsed())
        WakeAlarm.cancel(this)
        if (seconds != null) WakeAlarm.schedule(this, startedAt + seconds * 1_000L)
        practiceTimer.setWakeSeconds(seconds)
    }

    /** The service rereads the session: a pause, a moved start or a shorter step. */
    private fun restartTimerService() {
        val start = checkNotNull(practiceTimer.startedAt()) { "No running timer" }
        val plan = checkNotNull(practiceTimer.plan()) { "No plan" }
        val intent = IntervalTimerService.intent(this, start, null, plan.russian)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
    }

    private fun stopTimer() {
        practiceTimer.clear()
        stopService(Intent(this, IntervalTimerService::class.java))
        WakeAlarm.cancel(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        documentPickerResult?.success(null)
        documentPickerResult = null
        notificationPermissionResult?.success(null)
        notificationPermissionResult = null
        databaseChannel?.setMethodCallHandler(null)
        timerChannel?.setMethodCallHandler(null)
        alarmChannel?.setMethodCallHandler(null)
        soundChannel?.setMethodCallHandler(null)
        uiSoundChannel?.setMethodCallHandler(null)
        uiSounds?.release()
        uiSounds = null
        stopPreview()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun stopPreview() {
        soundPlayback.close()
        voicePreview?.close()
        voicePreview = null
    }

    private companion object {
        const val BACKUP_FILE_REQUEST = 747
        const val AUDIO_FILE_REQUEST = 748
        const val ALARM_NOTIFICATIONS_REQUEST = 749
    }
}
