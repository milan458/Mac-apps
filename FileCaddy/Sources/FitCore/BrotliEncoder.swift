import Foundation

/// A small Brotli compressor (RFC 7932) for WOFF2 fonts (Convert Fonts). Apple's Compression
/// framework decodes Brotli but doesn't encode it, so FileCaddy writes its own streams: greedy LZ77
/// matching with a hash chain, then one prefix code each for literals, commands and distances per
/// meta-block. It doesn't use Brotli's built-in dictionary or context modelling, so results are a
/// little larger than the reference encoder's, but any Brotli decoder reads them.
public enum BrotliEncoder {
    static let insertBase: [Int] = [0, 1, 2, 3, 4, 5, 6, 8, 10, 14, 18, 26, 34, 50, 66, 98, 130, 194, 322, 578, 1090, 2114, 6210, 22594]
    static let insertExtra: [Int] = [0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 12, 14, 24]
    static let copyBase: [Int] = [2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 18, 22, 30, 38, 54, 70, 102, 134, 198, 326, 582, 1094, 2118]
    static let copyExtra: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 24]
    /// The order code length code lengths are stored in.
    static let codeLengthOrder: [Int] = [1, 2, 3, 4, 0, 5, 17, 6, 16, 7, 8, 9, 10, 11, 12, 13, 14, 15]
    /// The fixed code for code length code lengths 0…5, as (bits written LSB first, bit count).
    static let codeLengthStatic: [(UInt64, Int)] = [(0, 2), (7, 4), (3, 3), (2, 2), (1, 2), (15, 4)]

    static let windowBits = 22
    static let maxMetaBlock = 1 << 24
    static let minMatch = 4
    static let maxChain = 32

    public static func compress(_ input: [UInt8]) -> [UInt8] {
        var w = BitWriter()
        w.write(1, 1)
        w.write(UInt64(windowBits - 17), 3)
        if input.isEmpty {
            w.write(1, 1) // ISLAST
            w.write(1, 1) // ISLASTEMPTY
            return w.finish()
        }
        var matcher = Matcher(data: input, window: (1 << windowBits) - 16)
        var pos = 0
        while pos < input.count {
            let end = min(input.count, pos + maxMetaBlock)
            let last = end == input.count
            let commands = matcher.commands(from: pos, to: end)
            writeMetaBlock(commands, data: input, length: end - pos, last: last, into: &w)
            pos = end
        }
        return w.finish()
    }

    // MARK: Bits

    struct BitWriter {
        var out: [UInt8] = []
        var acc: UInt64 = 0
        var count = 0

        mutating func write(_ value: UInt64, _ bits: Int) {
            guard bits > 0 else { return }
            let mask: UInt64 = bits >= 64 ? ~0 : (UInt64(1) << UInt64(bits)) - 1
            acc |= (value & mask) << UInt64(count)
            count += bits
            while count >= 8 {
                out.append(UInt8(truncatingIfNeeded: acc))
                acc >>= 8
                count -= 8
            }
        }

        mutating func finish() -> [UInt8] {
            if count > 0 {
                out.append(UInt8(truncatingIfNeeded: acc))
                acc = 0
                count = 0
            }
            return out
        }
    }

    // MARK: Matching

    struct Command {
        var literalStart: Int
        var literalCount: Int
        /// 0 for the final command of a meta-block that only inserts literals.
        var copyLength: Int
        var distance: Int
    }

    struct Matcher {
        let data: [UInt8]
        let window: Int
        static let hashBits = 16
        var head: [Int32]
        var previous: [Int32]
        /// Positions below this are already in the hash chains.
        var hashed = 0

        init(data: [UInt8], window: Int) {
            self.data = data
            self.window = window
            head = [Int32](repeating: -1, count: 1 << Self.hashBits)
            previous = [Int32](repeating: -1, count: data.count)
        }

        func hash(_ i: Int) -> Int {
            let v = UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
            return Int((v &* 0x1E35_A7BD) >> UInt32(32 - Self.hashBits))
        }

        mutating func insert(_ i: Int) {
            let h = hash(i)
            previous[i] = head[h]
            head[h] = Int32(i)
        }

        /// Greedy LZ77 over data[start..<end]; matches may reach back before `start`.
        mutating func commands(from start: Int, to end: Int) -> [Command] {
            var out: [Command] = []
            var literalStart = start
            var i = start
            while i + BrotliEncoder.minMatch <= end {
                var bestLength = 0
                var bestDistance = 0
                var candidate = Int(head[hash(i)])
                var chain = 0
                while candidate >= 0 && chain < BrotliEncoder.maxChain {
                    let distance = i - candidate
                    if distance > window { break }
                    if data[candidate + bestLength] == data[i + bestLength] || bestLength == 0 {
                        var length = 0
                        let most = end - i
                        while length < most && data[candidate + length] == data[i + length] { length += 1 }
                        if length > bestLength {
                            bestLength = length
                            bestDistance = distance
                            if length == most { break }
                        }
                    }
                    candidate = Int(previous[candidate])
                    chain += 1
                }
                insert(i)
                if bestLength >= BrotliEncoder.minMatch {
                    out.append(Command(literalStart: literalStart, literalCount: i - literalStart, copyLength: bestLength, distance: bestDistance))
                    let matchEnd = i + bestLength
                    var j = i + 1
                    while j < matchEnd && j + BrotliEncoder.minMatch <= data.count {
                        insert(j)
                        j += 1
                    }
                    i = matchEnd
                    literalStart = i
                } else {
                    i += 1
                }
            }
            if literalStart < end || out.isEmpty {
                out.append(Command(literalStart: literalStart, literalCount: end - literalStart, copyLength: 0, distance: 0))
            }
            return out
        }
    }

    // MARK: Codes

    static func codeIndex(_ table: [Int], _ value: Int) -> Int {
        var i = table.count - 1
        while table[i] > value { i -= 1 }
        return i
    }

    /// Insert-and-copy symbol for these length codes, always with an explicit distance (≥ 128).
    static func commandSymbol(insertCode ic: Int, copyCode cc: Int) -> Int {
        let base: Int
        if ic < 8 && cc < 8 { base = 128 }
        else if ic < 8 && cc < 16 { base = 192 }
        else if ic < 16 && cc < 8 { base = 256 }
        else if ic < 16 && cc < 16 { base = 320 }
        else if ic < 8 { base = 384 }
        else if cc < 8 { base = 448 }
        else if ic < 16 { base = 512 }
        else if cc < 16 { base = 576 }
        else { base = 640 }
        return base + ((ic & 7) << 3) + (cc & 7)
    }

    /// Distance symbol, extra bit count and extra bits (NPOSTFIX 0, NDIRECT 0).
    static func distanceSymbol(_ distance: Int) -> (symbol: Int, bits: Int, extra: Int) {
        let x = distance + 3
        var top = 0
        while (x >> (top + 1)) > 0 { top += 1 }
        let bits = top - 1
        let bit = (x >> bits) & 1
        return (16 + 2 * (bits - 1) + bit, bits, x - ((2 + bit) << bits))
    }

    /// Code lengths for these frequencies, none longer than `maxLength` (0 = unused symbol).
    static func huffmanLengths(_ freqs: [Int], maxLength: Int) -> [Int] {
        var lengths = [Int](repeating: 0, count: freqs.count)
        let used = freqs.indices.filter { freqs[$0] > 0 }
        if used.isEmpty { return lengths }
        if used.count == 1 {
            lengths[used[0]] = 1
            return lengths
        }
        var floor = 1
        while true {
            // Nodes: leaves first, then merged nodes; parent links give the depths.
            var weights: [Int] = used.map { max(freqs[$0], floor) }
            var parent = [Int](repeating: -1, count: used.count * 2)
            var active = Array(0..<used.count)
            while active.count > 1 {
                active.sort { weights[$0] != weights[$1] ? weights[$0] > weights[$1] : $0 > $1 }
                let a = active.removeLast(), b = active.removeLast()
                let node = weights.count
                weights.append(weights[a] + weights[b])
                parent[a] = node
                parent[b] = node
                active.append(node)
            }
            var deepest = 0
            var depths = [Int](repeating: 0, count: used.count)
            for k in 0..<used.count {
                var d = 0
                var n = k
                while parent[n] >= 0 { n = parent[n]; d += 1 }
                depths[k] = d
                deepest = max(deepest, d)
            }
            if deepest <= maxLength {
                for (k, s) in used.enumerated() { lengths[s] = depths[k] }
                return lengths
            }
            floor *= 2
        }
    }

    /// Canonical codes for these lengths, bit-reversed so they can be written LSB first.
    static func canonicalCodes(_ lengths: [Int]) -> [UInt64] {
        let maxLength = lengths.max() ?? 0
        var counts = [Int](repeating: 0, count: maxLength + 1)
        for l in lengths where l > 0 { counts[l] += 1 }
        var next = [Int](repeating: 0, count: maxLength + 2)
        var code = 0
        if maxLength >= 1 {
            for bits in 1...maxLength {
                code = (code + counts[bits - 1]) << 1
                next[bits] = code
            }
        }
        var out = [UInt64](repeating: 0, count: lengths.count)
        for (s, l) in lengths.enumerated() where l > 0 {
            var c = next[l]
            next[l] += 1
            var r: UInt64 = 0
            for _ in 0..<l {
                r = (r << 1) | UInt64(c & 1)
                c >>= 1
            }
            out[s] = r
        }
        return out
    }

    /// Writes the prefix code for these frequencies and returns (lengths, codes) to write symbols with.
    static func writePrefixCode(_ freqs: [Int], alphabetBits: Int, into w: inout BitWriter) -> ([Int], [UInt64]) {
        var used = freqs.indices.filter { freqs[$0] > 0 }
        if used.isEmpty { used = [0] }
        var lengths = [Int](repeating: 0, count: freqs.count)
        if used.count <= 4 {
            w.write(1, 2) // simple prefix code
            w.write(UInt64(used.count - 1), 2)
            switch used.count {
            case 1:
                w.write(UInt64(used[0]), alphabetBits)
                return (lengths, [UInt64](repeating: 0, count: freqs.count))
            case 2:
                for s in used { w.write(UInt64(s), alphabetBits); lengths[s] = 1 }
            case 3:
                // The first symbol listed gets the 1-bit code: list the most frequent first.
                let order = used.sorted { freqs[$0] != freqs[$1] ? freqs[$0] > freqs[$1] : $0 < $1 }
                for s in order { w.write(UInt64(s), alphabetBits) }
                lengths[order[0]] = 1
                lengths[order[1]] = 2
                lengths[order[2]] = 2
            default:
                for s in used { w.write(UInt64(s), alphabetBits); lengths[s] = 2 }
                w.write(0, 1) // tree-select: four 2-bit codes
            }
            return (lengths, canonicalCodes(lengths))
        }

        lengths = huffmanLengths(freqs, maxLength: 15)
        let last = lengths.lastIndex { $0 > 0 } ?? 0
        let sequence = Array(lengths[0...last])
        var codeLengthFreqs = [Int](repeating: 0, count: 18)
        for l in sequence { codeLengthFreqs[l] += 1 }
        let codeLengthLengths = huffmanLengths(codeLengthFreqs, maxLength: 5)
        let single = codeLengthLengths.filter { $0 > 0 }.count == 1
        w.write(0, 2) // HSKIP 0: a complex prefix code
        var space = 32
        for s in codeLengthOrder {
            let l = codeLengthLengths[s]
            let (bits, count) = codeLengthStatic[l]
            w.write(bits, count)
            if l > 0 {
                space -= 32 >> l
                if space <= 0 { break }
            }
        }
        if !single {
            let codeLengthCodes = canonicalCodes(codeLengthLengths)
            for l in sequence { w.write(codeLengthCodes[l], codeLengthLengths[l]) }
        }
        return (lengths, canonicalCodes(lengths))
    }

    // MARK: Meta-blocks

    static func writeMetaBlock(_ commands: [Command], data: [UInt8], length: Int, last: Bool, into w: inout BitWriter) {
        w.write(last ? 1 : 0, 1)
        if last { w.write(0, 1) } // ISLASTEMPTY
        var nibbles = 4
        while nibbles < 6 && ((length - 1) >> (nibbles * 4)) != 0 { nibbles += 1 }
        w.write(UInt64(nibbles - 4), 2)
        w.write(UInt64(length - 1), nibbles * 4)
        if !last { w.write(0, 1) } // ISUNCOMPRESSED
        w.write(0, 1) // one literal block type
        w.write(0, 1) // one command block type
        w.write(0, 1) // one distance block type
        w.write(0, 2) // NPOSTFIX
        w.write(0, 4) // NDIRECT
        w.write(0, 2) // literal context mode
        w.write(0, 1) // one literal prefix code
        w.write(0, 1) // one distance prefix code

        struct Coded {
            var command: Command
            var insertCode: Int
            var copy: Int
            var copyCode: Int
            var symbol: Int
            var distance: (symbol: Int, bits: Int, extra: Int)?
        }
        var literalFreqs = [Int](repeating: 0, count: 256)
        var commandFreqs = [Int](repeating: 0, count: 704)
        var distanceFreqs = [Int](repeating: 0, count: 64)
        var coded: [Coded] = []
        coded.reserveCapacity(commands.count)
        for c in commands {
            let ic = codeIndex(insertBase, c.literalCount)
            let copy = c.copyLength >= 2 ? c.copyLength : 4
            let cc = codeIndex(copyBase, copy)
            let symbol = commandSymbol(insertCode: ic, copyCode: cc)
            commandFreqs[symbol] += 1
            for k in c.literalStart..<(c.literalStart + c.literalCount) { literalFreqs[Int(data[k])] += 1 }
            var d: (symbol: Int, bits: Int, extra: Int)?
            if c.copyLength > 0 {
                let ds = distanceSymbol(c.distance)
                distanceFreqs[ds.symbol] += 1
                d = ds
            }
            coded.append(Coded(command: c, insertCode: ic, copy: copy, copyCode: cc, symbol: symbol, distance: d))
        }
        let (literalLengths, literalCodes) = writePrefixCode(literalFreqs, alphabetBits: 8, into: &w)
        let (commandLengths, commandCodes) = writePrefixCode(commandFreqs, alphabetBits: 10, into: &w)
        let (distanceLengths, distanceCodes) = writePrefixCode(distanceFreqs, alphabetBits: 6, into: &w)
        for c in coded {
            w.write(commandCodes[c.symbol], commandLengths[c.symbol])
            w.write(UInt64(c.command.literalCount - insertBase[c.insertCode]), insertExtra[c.insertCode])
            w.write(UInt64(c.copy - copyBase[c.copyCode]), copyExtra[c.copyCode])
            for k in c.command.literalStart..<(c.command.literalStart + c.command.literalCount) {
                let b = Int(data[k])
                w.write(literalCodes[b], literalLengths[b])
            }
            if let d = c.distance {
                w.write(distanceCodes[d.symbol], distanceLengths[d.symbol])
                w.write(UInt64(d.extra), d.bits)
            }
        }
    }
}
