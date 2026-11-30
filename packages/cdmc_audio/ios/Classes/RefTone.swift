import Foundation

/// Plucked-string reference tone. Each note is a sum of exact harmonics
/// (kept below 1.6 kHz so it never buzzes), plucked near the bridge, with
/// the upper overtones dying away first, like a real string. While the
/// tone is held, the pluck repeats every `cycle` seconds.
///
/// Each harmonic is a rotating phasor that shrinks a little every sample,
/// so the audio thread does only a few multiplies per harmonic.
/// Keep in step with RefTone.kt.
final class RefTone {
    private static let maxH = 40
    private static let maxHz = 1600.0
    static let cycle = 1.6
    private static let out = 2.5    // held tone level before the 0.22 mix gain
    private static let pick = 0.18  // where along the string it is plucked

    private let sr: Double
    private var hz = -1.0
    private var n = 0
    private var amp = [Double](repeating: 0, count: RefTone.maxH)
    private var cr = [Double](repeating: 0, count: RefTone.maxH)
    private var ci = [Double](repeating: 0, count: RefTone.maxH)
    private var dk = [Double](repeating: 0, count: RefTone.maxH)
    private var re = [Double](repeating: 0, count: RefTone.maxH)
    private var im = [Double](repeating: 0, count: RefTone.maxH)
    private var pos = 0
    private var cycleLen = 0
    private var norm = 1.0

    init(sampleRate: Double) { sr = sampleRate }

    /// Start the next sample from the top of a fresh pluck.
    func reset() { pos = cycleLen }

    func next(_ f: Double) -> Double {
        if f <= 0 { return 0 }
        if f != hz { setNote(f) }
        if pos >= cycleLen { restartCycle() }
        let i = pos
        pos += 1
        var s = 0.0
        for k in 0..<n {
            s += im[k]
            let r = (re[k] * cr[k] - im[k] * ci[k]) * dk[k]
            im[k] = (re[k] * ci[k] + im[k] * cr[k]) * dk[k]
            re[k] = r
        }
        return RefTone.out * norm * s * RefTone.env(i, cycleLen, sr)
    }

    private func setNote(_ f: Double) {
        hz = f
        n = RefTone.shape(f, sr, &amp, &cr, &ci, &dk)
        cycleLen = Int(RefTone.cycle * sr)
        norm = 1 / RefTone.peak(f, sr)
        restartCycle()
    }

    private func restartCycle() {
        pos = 0
        // Each harmonic starts as a sine at phase 0: (cos, sin) = (amp, 0).
        for k in 0..<n { re[k] = amp[k]; im[k] = 0 }
    }

    /// Fills per-harmonic tables; returns how many harmonics to use.
    private static func shape(_ f: Double, _ sr: Double, _ amp: inout [Double], _ cr: inout [Double],
                              _ ci: inout [Double], _ dk: inout [Double]) -> Int {
        let h = max(1, min(maxH, Int(maxHz / f)))
        for k in 1...h {
            let kk = Double(k)
            amp[k - 1] = sin(Double.pi * kk * pick) / kk
            let w = 2 * Double.pi * kk * f / sr
            cr[k - 1] = cos(w); ci[k - 1] = sin(w)
            dk[k - 1] = exp(-(1.4 + 0.9 * kk) / sr)
        }
        return h
    }

    /// Fade in over 3 ms; fade out over the last 20 ms of a cycle.
    private static func env(_ i: Int, _ len: Int, _ sr: Double) -> Double {
        let a = min(1, Double(i) / (0.003 * sr))
        let tail = 0.02 * sr
        let r = Double(i) > Double(len) - tail ? max(0, Double(len - i) / tail) : 1
        return a * r
    }

    /// Peak level of one pluck, from its first 60 ms (where the peak is).
    private static func peak(_ f: Double, _ sr: Double) -> Double {
        var a = [Double](repeating: 0, count: maxH), c = a, sn = a, d = a
        let h = shape(f, sr, &a, &c, &sn, &d)
        var x = a, y = [Double](repeating: 0, count: maxH)
        var p = 0.0
        for _ in 0..<Int(0.06 * sr) {
            var s = 0.0
            for k in 0..<h {
                s += y[k]
                let nx = (x[k] * c[k] - y[k] * sn[k]) * d[k]
                y[k] = (x[k] * sn[k] + y[k] * c[k]) * d[k]
                x[k] = nx
            }
            p = max(p, abs(s))
        }
        return p > 0 ? p : 1
    }

    /// One plucked note for "Hear it", same sound as the held tone.
    static func pluck(_ f: Double, sampleRate sr: Double) -> [Float] {
        let h = max(1, min(maxH, Int(maxHz / f)))
        let norm = 0.6 / peak(f, sr)
        let len = Int(2.2 * sr)
        var buf = [Float](repeating: 0, count: len)
        for k in 1...h {
            let kk = Double(k)
            let a = sin(Double.pi * kk * pick) / kk * norm
            let w = 2 * Double.pi * kk * f / sr
            let c = cos(w), sn = sin(w), d = exp(-(1.4 + 0.9 * kk) / sr)
            var x = a, y = 0.0
            for i in 0..<len {
                buf[i] += Float(y)
                let nx = (x * c - y * sn) * d
                y = (x * sn + y * c) * d
                x = nx
            }
        }
        for i in 0..<len { buf[i] *= Float(env(i, len, sr)) }
        return buf
    }
}
