package com.castledangermusic.cdmc_audio

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Plucked-string reference tone. Each note is a sum of exact harmonics
 * (kept below 1.6 kHz so it never buzzes), plucked near the bridge, with
 * the upper overtones dying away first, like a real string. While the
 * tone is held, the pluck repeats every [CYCLE] seconds.
 *
 * Each harmonic is a rotating phasor that shrinks a little every sample,
 * so the audio thread does only a few multiplies per harmonic.
 */
class RefTone(private val sr: Double) {
    private var hz = -1.0
    private var n = 0                    // harmonics in use
    private val amp = DoubleArray(MAXH)  // start amplitude per harmonic
    private val cr = DoubleArray(MAXH)   // rotation per sample (cos, sin)
    private val ci = DoubleArray(MAXH)
    private val dk = DoubleArray(MAXH)   // decay per sample
    private val re = DoubleArray(MAXH)   // phasor state
    private val im = DoubleArray(MAXH)
    private var pos = 0
    private var cycleLen = 0
    private var norm = 1.0

    /** Start the next sample from the top of a fresh pluck. */
    fun reset() { pos = cycleLen }

    fun next(f: Double): Double {
        if (f <= 0) return 0.0
        if (f != hz) setNote(f)
        if (pos >= cycleLen) restartCycle()
        val i = pos++
        var s = 0.0
        for (k in 0 until n) {
            s += im[k]
            val r = (re[k] * cr[k] - im[k] * ci[k]) * dk[k]
            im[k] = (re[k] * ci[k] + im[k] * cr[k]) * dk[k]
            re[k] = r
        }
        return OUT * norm * s * env(i, cycleLen, sr)
    }

    private fun setNote(f: Double) {
        hz = f
        n = shape(f, sr, amp, cr, ci, dk)
        cycleLen = (CYCLE * sr).toInt()
        norm = 1.0 / peak(f, sr)
        restartCycle()
    }

    private fun restartCycle() {
        pos = 0
        // Each harmonic starts as a sine at phase 0: (cos, sin) = (amp, 0).
        for (k in 0 until n) { re[k] = amp[k]; im[k] = 0.0 }
    }

    companion object {
        private const val MAXH = 40
        private const val MAX_HZ = 1600.0
        const val CYCLE = 1.6
        private const val OUT = 2.5   // held tone level before the 0.22 mix gain
        private const val PICK = 0.18 // where along the string it is plucked

        /** Fills per-harmonic tables; returns how many harmonics to use. */
        private fun shape(f: Double, sr: Double, amp: DoubleArray, cr: DoubleArray,
                          ci: DoubleArray, dk: DoubleArray): Int {
            val h = max(1, min(MAXH, (MAX_HZ / f).toInt()))
            for (k in 1..h) {
                amp[k - 1] = sin(PI * k * PICK) / k
                val w = 2 * PI * k * f / sr
                cr[k - 1] = cos(w); ci[k - 1] = sin(w)
                dk[k - 1] = exp(-(1.4 + 0.9 * k) / sr)
            }
            return h
        }

        /** Fade in over 3 ms; fade out over the last 20 ms of a cycle. */
        private fun env(i: Int, len: Int, sr: Double): Double {
            val a = min(1.0, i / (0.003 * sr))
            val tail = 0.02 * sr
            val r = if (i > len - tail) max(0.0, (len - i) / tail) else 1.0
            return a * r
        }

        /** Peak level of one pluck, from its first 60 ms (where the peak is). */
        private fun peak(f: Double, sr: Double): Double {
            val a = DoubleArray(MAXH); val c = DoubleArray(MAXH); val sn = DoubleArray(MAXH); val d = DoubleArray(MAXH)
            val h = shape(f, sr, a, c, sn, d)
            val x = a.copyOf(); val y = DoubleArray(MAXH)
            var p = 0.0
            for (i in 0 until (0.06 * sr).toInt()) {
                var s = 0.0
                for (k in 0 until h) {
                    s += y[k]
                    val nx = (x[k] * c[k] - y[k] * sn[k]) * d[k]
                    y[k] = (x[k] * sn[k] + y[k] * c[k]) * d[k]
                    x[k] = nx
                }
                p = max(p, abs(s))
            }
            return if (p > 0) p else 1.0
        }

        /** One plucked note for "Hear it", same sound as the held tone. */
        fun pluck(f: Double, sr: Int): FloatArray {
            val h = max(1, min(MAXH, (MAX_HZ / f).toInt()))
            val norm = 0.6 / peak(f, sr.toDouble())
            val len = (2.2 * sr).toInt()
            val out = FloatArray(len)
            for (k in 1..h) {
                val a = sin(PI * k * PICK) / k * norm
                val w = 2 * PI * k * f / sr
                val c = cos(w); val sn = sin(w); val d = exp(-(1.4 + 0.9 * k) / sr)
                var x = a; var y = 0.0   // y is the sine part
                for (i in 0 until len) {
                    out[i] += y.toFloat()
                    val nx = (x * c - y * sn) * d
                    y = (x * sn + y * c) * d
                    x = nx
                }
            }
            for (i in 0 until len) out[i] *= env(i, len, sr.toDouble()).toFloat()
            return out
        }
    }
}
