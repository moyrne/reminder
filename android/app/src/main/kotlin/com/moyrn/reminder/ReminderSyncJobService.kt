package com.moyrn.reminder

import android.app.job.JobParameters
import android.app.job.JobService
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

class ReminderSyncJobService : JobService() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessionLock = Any()
    private var activeSession: JobSession? = null

    override fun onStartJob(params: JobParameters): Boolean {
        val session: JobSession
        synchronized(sessionLock) {
            activeSession?.cancelSilently()
            session = JobSession(params)
            activeSession = session
        }

        return try {
            session.start()
            !session.finished.get()
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to start sync Dart isolate", t)
            session.finishWithJobCallback()
            false
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        val session: JobSession?
        synchronized(sessionLock) {
            session = activeSession
            activeSession = null
        }
        session?.cancelSilently()
        // Do not retry: native alarms already fire independently.
        return false
    }

    override fun onDestroy() {
        super.onDestroy()
        val session: JobSession?
        synchronized(sessionLock) {
            session = activeSession
            activeSession = null
        }
        session?.cancelSilently()
    }

    private inner class JobSession(
        private val params: JobParameters
    ) {
        val finished = AtomicBoolean(false)
        private var engine: FlutterEngine? = null
        private var controlChannel: MethodChannel? = null
        private val timeoutRunnable = Runnable { finishWithJobCallback() }

        fun start() {
            val context = applicationContext
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)

            val newEngine = FlutterEngine(context)
            engine = newEngine

            val channel = MethodChannel(
                newEngine.dartExecutor.binaryMessenger,
                SYNC_CONTROL_CHANNEL_NAME
            )
            channel.setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                if (call.method == "jobDone") {
                    result.success(true)
                    finishWithJobCallback()
                } else {
                    result.notImplemented()
                }
            }
            controlChannel = channel

            mainHandler.postDelayed(timeoutRunnable, JOB_TIMEOUT_MS)

            loader.ensureInitializationComplete(context, null)
            val appBundlePath = loader.findAppBundlePath()
            val entrypoint = DartExecutor.DartEntrypoint(
                appBundlePath,
                "package:reminder/platform/background_sync.dart",
                "reminderSyncEntrypoint"
            )
            newEngine.dartExecutor.executeDartEntrypoint(entrypoint)
        }

        fun finishWithJobCallback() {
            if (!finished.compareAndSet(false, true)) return
            mainHandler.removeCallbacks(timeoutRunnable)
            val task = Runnable {
                cleanupResources()
                try {
                    jobFinished(params, false)
                } catch (e: Exception) {
                    Log.w(TAG, "jobFinished failed", e)
                }
            }
            if (Looper.myLooper() == Looper.getMainLooper()) {
                task.run()
            } else {
                mainHandler.post(task)
            }
        }

        fun cancelSilently() {
            if (!finished.compareAndSet(false, true)) return
            mainHandler.removeCallbacks(timeoutRunnable)
            val task = Runnable { cleanupResources() }
            if (Looper.myLooper() == Looper.getMainLooper()) {
                task.run()
            } else {
                mainHandler.post(task)
            }
        }

        private fun cleanupResources() {
            try {
                controlChannel?.setMethodCallHandler(null)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to clear control channel handler", e)
            }
            controlChannel = null
            try {
                engine?.destroy()
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to destroy FlutterEngine", t)
            }
            engine = null
            synchronized(sessionLock) {
                if (activeSession === this) {
                    activeSession = null
                }
            }
        }
    }

    companion object {
        private const val TAG = "ReminderSyncJob"
        private const val JOB_TIMEOUT_MS = 45_000L
    }
}
