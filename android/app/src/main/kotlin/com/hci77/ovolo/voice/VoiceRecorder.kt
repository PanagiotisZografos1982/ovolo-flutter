package com.hci77.ovolo.voice

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Records PCM16 mono 16 kHz into memory. Audio is never written to a file and
 * is overwritten with zeros as soon as it has been handed over or discarded.
 *
 * Every public method must be called on the main thread. Only the read loop runs
 * on its own thread, which also releases the AudioRecord.
 */
internal class VoiceRecorder(private val context: Context, private val emit: (Map<String, Any>) -> Unit) {
    private class Session(val samples: ShortArray) {
        lateinit var record: AudioRecord
        @Volatile var stopping = false
        @Volatile var abort: String? = null
        var count = 0
        var peak = 0
        var firstAudioMs = -1L
        var hitLimit = false
        var finished = false
        var onFinished: (() -> Unit)? = null
    }

    private val main = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var session: Session? = null
    private var focus: AudioFocusRequest? = null

    /** Whether the app is on screen. Recording cannot start while this is false. */
    var visible = false

    fun hasPermission() = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED

    /**
     * Opens the microphone on the recording thread, because that can take half a
     * second the first time. [done] receives the outcome.
     */
    fun start(maxMs: Int, done: (Result<Unit>) -> Unit) {
        if (session != null) return done(Result.failure(IllegalStateException("busy")))
        if (!hasPermission()) return done(Result.failure(SecurityException("permission")))
        if (!visible) return done(Result.failure(IllegalStateException("background")))
        val began = SystemClock.elapsedRealtime()
        val s = Session(ShortArray(RATE / 1000 * maxMs))
        session = s
        requestFocus()
        thread(name = "mic") {
            val opened = runCatching { open(s) }
            main.post { done(opened) }
            if (opened.isSuccess) {
                read(s, began)
            } else {
                main.post {
                    abandonFocus()
                    s.finished = true
                    if (session === s) session = null
                    s.onFinished?.invoke()
                }
            }
        }
    }

    @SuppressLint("MissingPermission") // Checked in start().
    private fun open(s: Session) {
        val channel = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val minimum = AudioRecord.getMinBufferSize(RATE, channel, encoding)
        check(minimum > 0) { "unsupported" }
        // Half a second, so that a busy device does not lose audio.
        val record = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, channel, encoding, max(minimum * 2, RATE),
        )
        try {
            check(record.state == AudioRecord.STATE_INITIALIZED) { "unavailable" }
            check(record.sampleRate == RATE && record.channelCount == 1 && record.audioFormat == encoding) { "format" }
            record.startRecording()
            check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "unavailable" }
        } catch (e: Throwable) {
            record.release()
            throw e
        }
        s.record = record
    }

    private fun read(s: Session, began: Long) {
        try {
            while (!s.stopping && s.abort == null && s.count < s.samples.size) {
                val n = s.record.read(s.samples, s.count, min(CHUNK, s.samples.size - s.count))
                if (n < 0) {
                    s.abort = "error"
                    break
                }
                if (s.firstAudioMs < 0) s.firstAudioMs = SystemClock.elapsedRealtime() - began
                keep(s, n, notify = true)
            }
            // What was captured before the stop request but not read yet.
            while (s.abort == null && s.count < s.samples.size) {
                val n = s.record.read(
                    s.samples, s.count, min(CHUNK, s.samples.size - s.count), AudioRecord.READ_NON_BLOCKING,
                )
                if (n <= 0) break
                keep(s, n, notify = false)
            }
        } finally {
            runCatching { s.record.stop() }
            s.record.release()
            main.post { finish(s) }
        }
    }

    private fun keep(s: Session, n: Int, notify: Boolean) {
        var peak = 0
        for (i in s.count until s.count + n) peak = max(peak, abs(s.samples[i].toInt()))
        s.count += n
        s.peak = max(s.peak, peak)
        val ms = s.count / (RATE / 1000)
        if (notify) main.post { if (session === s && s.abort == null) emit(mapOf("event" to "level", "ms" to ms, "peak" to peak)) }
    }

    private fun finish(s: Session) {
        abandonFocus()
        s.finished = true
        val reason = s.abort
        if (reason != null) {
            s.samples.fill(0)
            session = null
            if (reason != "cancelled") emit(mapOf("event" to "interrupted", "reason" to reason))
        } else if (!s.stopping) {
            s.hitLimit = true
            emit(mapOf("event" to "limit"))
        }
        s.onFinished?.invoke()
    }

    /** Ends the recording and hands over the audio, or null if there is none. */
    fun stop(deliver: (Map<String, Any>?) -> Unit) {
        val s = session ?: return deliver(null)
        whenFinished(s) {
            if (session !== s) return@whenFinished deliver(null)
            val bytes = ByteArray(s.count * 2)
            ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(s.samples, 0, s.count)
            s.samples.fill(0)
            session = null
            deliver(
                mapOf(
                    "pcm" to bytes, "peak" to s.peak, "first_audio_ms" to s.firstAudioMs, "hit_limit" to s.hitLimit,
                ),
            )
            bytes.fill(0)
        }
        s.stopping = true
    }

    /** Ends the recording and discards the audio. */
    fun cancel(done: () -> Unit) {
        val s = session ?: return done()
        if (s.finished) {
            s.samples.fill(0)
            session = null
            return done()
        }
        whenFinished(s, done)
        s.abort = "cancelled"
    }

    /** Discards a recording that the user did not finish: background, call, exit. */
    fun interrupt(reason: String) {
        val s = session ?: return
        if (!s.stopping && !s.finished && s.abort == null) s.abort = reason
    }

    private fun whenFinished(s: Session, action: () -> Unit) {
        if (s.finished) return action()
        val earlier = s.onFinished
        s.onFinished = { earlier?.invoke(); action() }
    }

    private fun requestFocus() {
        if (Build.VERSION.SDK_INT < 26) return
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build(),
            )
            .setOnAudioFocusChangeListener({ if (it < 0) interrupt("focus") }, main)
            .build()
        focus = request
        audio.requestAudioFocus(request)
    }

    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= 26) focus?.let { audio.abandonAudioFocusRequest(it) }
        focus = null
    }

    private companion object {
        const val RATE = 16000
        const val CHUNK = RATE / 10
    }
}
