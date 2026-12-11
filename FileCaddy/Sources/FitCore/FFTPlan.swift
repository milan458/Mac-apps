import Foundation

/// A radix-2 complex FFT in plain Swift, so the audio analysis in FitCore (tempo, key, alignment)
/// runs and is tested on Linux as well as macOS. Twiddles and the bit-reversal order are worked
/// out once per size; reuse a plan for every frame of the same size.
public struct FFTPlan: Sendable {
    public let size: Int
    private let cosines: [Double]
    private let sines: [Double]
    private let reversed: [Int]

    /// `size` must be a power of two, at least 2.
    public init?(size: Int) {
        guard size >= 2, size & (size - 1) == 0 else { return nil }
        self.size = size
        var c = [Double](repeating: 0, count: size / 2)
        var s = [Double](repeating: 0, count: size / 2)
        for k in 0..<(size / 2) {
            let angle = 2 * Double.pi * Double(k) / Double(size)
            c[k] = cos(angle)
            s[k] = sin(angle)
        }
        cosines = c
        sines = s
        var bits = 0
        while (1 << bits) < size { bits += 1 }
        var r = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var x = i, y = 0
            for _ in 0..<bits {
                y = (y << 1) | (x & 1)
                x >>= 1
            }
            r[i] = y
        }
        reversed = r
    }

    /// The smallest power of two that is at least `n`.
    public static func size(atLeast n: Int) -> Int {
        var s = 2
        while s < n { s <<= 1 }
        return s
    }

    /// Transforms `re` + i·`im` in place (both `size` long). The forward transform uses e^(−2πik/n);
    /// the inverse uses e^(+2πik/n) and divides by `size`, so forward then inverse gives the input back.
    public func transform(_ re: inout [Double], _ im: inout [Double], inverse: Bool = false) {
        let n = size
        precondition(re.count == n && im.count == n, "FFT input must be \(n) long")
        let sign: Double = inverse ? 1 : -1
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { m in
                for i in 0..<n {
                    let j = reversed[i]
                    if j > i {
                        let tr = r[i]; r[i] = r[j]; r[j] = tr
                        let ti = m[i]; m[i] = m[j]; m[j] = ti
                    }
                }
                cosines.withUnsafeBufferPointer { cosT in
                    sines.withUnsafeBufferPointer { sinT in
                        var span = 2
                        while span <= n {
                            let half = span / 2
                            let step = n / span
                            var start = 0
                            while start < n {
                                var k = 0
                                for j in start..<(start + half) {
                                    let wr = cosT[k], wi = sign * sinT[k]
                                    let l = j + half
                                    let tr = wr * r[l] - wi * m[l]
                                    let ti = wr * m[l] + wi * r[l]
                                    r[l] = r[j] - tr
                                    m[l] = m[j] - ti
                                    r[j] += tr
                                    m[j] += ti
                                    k += step
                                }
                                start += span
                            }
                            span <<= 1
                        }
                    }
                }
                if inverse {
                    let scale = 1 / Double(n)
                    for i in 0..<n {
                        r[i] *= scale
                        m[i] *= scale
                    }
                }
            }
        }
    }

    /// Magnitudes of the `size / 2 + 1` bins of a real frame (`size` samples, already windowed).
    public func magnitudes(_ frame: [Float]) -> [Double] {
        var re = [Double](repeating: 0, count: size)
        var im = [Double](repeating: 0, count: size)
        for i in 0..<min(size, frame.count) { re[i] = Double(frame[i]) }
        transform(&re, &im)
        var out = [Double](repeating: 0, count: size / 2 + 1)
        for k in 0...(size / 2) { out[k] = (re[k] * re[k] + im[k] * im[k]).squareRoot() }
        return out
    }

    /// A Hann window of `size` samples.
    public static func hann(_ size: Int) -> [Float] {
        guard size > 1 else { return [1] }
        return (0..<size).map { i -> Float in
            let phase = 2 * Double.pi * Double(i) / Double(size)
            return Float(0.5 - 0.5 * cos(phase))
        }
    }
}
