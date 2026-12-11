import Foundation

/// A read-only OLE compound file (MS-CFB), the container Outlook .msg files (and old Office files)
/// use: a little file system of storages (folders) and streams (files) inside one file.
public struct CompoundFile: Sendable {
    public struct Entry: Sendable, Equatable {
        public let index: Int
        public let name: String
        /// 1 storage, 2 stream, 5 root.
        public let type: Int
        let left: Int
        let right: Int
        let child: Int
        let start: Int
        public let size: Int

        public var isStream: Bool { type == 2 }
        public var isStorage: Bool { type == 1 || type == 5 }
    }

    public enum Failure: Error, Equatable {
        case notCompoundFile
        case damaged(String)
    }

    static let signature: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]
    static let endOfChain = 0xFFFF_FFFE
    static let freeSector = 0xFFFF_FFFF
    static let noStream = 0xFFFF_FFFF

    let bytes: [UInt8]
    let sectorSize: Int
    let miniSectorSize: Int
    let miniCutoff: Int
    let fat: [Int]
    let miniFAT: [Int]
    let miniStream: [UInt8]
    public let entries: [Entry]

    public static func isCompoundFile(_ data: Data) -> Bool {
        data.count >= 512 && [UInt8](data.prefix(8)) == signature
    }

    public init(data: Data) throws {
        let b = [UInt8](data)
        guard b.count >= 512, Array(b[0..<8]) == Self.signature else { throw Failure.notCompoundFile }
        let sectorShift = MailBytes.u16(b, 0x1E)
        let miniShift = MailBytes.u16(b, 0x20)
        guard sectorShift == 9 || sectorShift == 12, miniShift == 6 else { throw Failure.damaged("unexpected sector size") }
        let sectorSize = 1 << sectorShift
        let cutoff = MailBytes.u32(b, 0x38)
        let fatCount = MailBytes.u32(b, 0x2C)
        let firstDir = MailBytes.u32(b, 0x30)
        let firstMiniFAT = MailBytes.u32(b, 0x3C)
        let miniFATCount = MailBytes.u32(b, 0x40)
        var difatSector = MailBytes.u32(b, 0x44)
        let difatCount = MailBytes.u32(b, 0x48)

        // Where the FAT lives: 109 sectors listed in the header, then DIFAT sectors for the rest.
        var fatSectors: [Int] = []
        for k in 0..<109 {
            let s = MailBytes.u32(b, 0x4C + 4 * k)
            if s == Self.freeSector || s == Self.endOfChain { continue }
            fatSectors.append(s)
        }
        let perSector = sectorSize / 4
        var seen = Set<Int>()
        for _ in 0..<difatCount {
            guard difatSector != Self.endOfChain, difatSector != Self.freeSector, seen.insert(difatSector).inserted else { break }
            let off = (difatSector + 1) * sectorSize
            guard off + sectorSize <= b.count else { break }
            for k in 0..<(perSector - 1) {
                let s = MailBytes.u32(b, off + 4 * k)
                if s != Self.freeSector && s != Self.endOfChain { fatSectors.append(s) }
            }
            difatSector = MailBytes.u32(b, off + 4 * (perSector - 1))
        }
        guard !fatSectors.isEmpty, fatSectors.count >= min(fatCount, 1) else { throw Failure.damaged("no allocation table") }
        var fat: [Int] = []
        fat.reserveCapacity(fatSectors.count * perSector)
        for s in fatSectors {
            let off = (s + 1) * sectorSize
            guard off + sectorSize <= b.count else { throw Failure.damaged("the allocation table is cut short") }
            for k in 0..<perSector { fat.append(MailBytes.u32(b, off + 4 * k)) }
        }

        func chain(_ start: Int) throws -> [Int] {
            var out: [Int] = []
            var s = start
            var guardCount = 0
            while s != Self.endOfChain && s != Self.freeSector {
                guard s >= 0, s < fat.count else { throw Failure.damaged("a sector chain points outside the file") }
                out.append(s)
                s = fat[s]
                guardCount += 1
                if guardCount > fat.count { throw Failure.damaged("a sector chain loops") }
            }
            return out
        }
        func read(_ start: Int) throws -> [UInt8] {
            var out: [UInt8] = []
            for s in try chain(start) {
                let off = (s + 1) * sectorSize
                guard off < b.count else { throw Failure.damaged("a sector is missing") }
                out += b[off..<min(b.count, off + sectorSize)]
            }
            return out
        }

        // Directory.
        let dir = try read(firstDir)
        var entries: [Entry] = []
        for k in 0..<(dir.count / 128) {
            let o = k * 128
            let nameLength = min(64, MailBytes.u16(dir, o + 64))
            let name = nameLength >= 2 ? MailBytes.utf16(Array(dir[o..<(o + nameLength)])) : ""
            entries.append(Entry(index: k, name: name, type: Int(dir[o + 66]),
                                 left: MailBytes.u32(dir, o + 68), right: MailBytes.u32(dir, o + 72), child: MailBytes.u32(dir, o + 76),
                                 start: MailBytes.u32(dir, o + 116), size: MailBytes.u32(dir, o + 120)))
        }
        guard let root = entries.first, root.type == 5 else { throw Failure.damaged("the root folder is missing") }

        // The mini stream (small streams packed in 64-byte pieces) and its allocation table.
        var miniFAT: [Int] = []
        if miniFATCount > 0, firstMiniFAT != Self.endOfChain {
            let raw = try read(firstMiniFAT)
            for k in 0..<(raw.count / 4) { miniFAT.append(MailBytes.u32(raw, 4 * k)) }
        }
        var miniStream: [UInt8] = []
        if root.start != Self.endOfChain, root.size > 0 {
            miniStream = Array(try read(root.start).prefix(root.size))
        }
        bytes = b
        self.sectorSize = sectorSize
        miniSectorSize = 1 << miniShift
        miniCutoff = cutoff > 0 ? cutoff : 4096
        self.fat = fat
        self.entries = entries
        self.miniFAT = miniFAT
        self.miniStream = miniStream
    }

    public var root: Entry { entries[0] }

    /// The storages and streams directly inside a storage, in no particular order.
    public func children(of storage: Entry) -> [Entry] {
        var out: [Entry] = []
        var stack = [storage.child]
        var seen = Set<Int>()
        while let i = stack.popLast() {
            guard i != Self.noStream, i >= 0, i < entries.count, seen.insert(i).inserted else { continue }
            let e = entries[i]
            out.append(e)
            stack.append(e.left)
            stack.append(e.right)
        }
        return out
    }

    /// A direct child by name (case-insensitive, as the format compares names).
    public func child(_ name: String, of storage: Entry) -> Entry? {
        children(of: storage).first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// A stream's bytes.
    public func data(_ entry: Entry) throws -> Data {
        guard entry.isStream else { return Data() }
        if entry.size == 0 { return Data() }
        if entry.size < miniCutoff {
            var out: [UInt8] = []
            out.reserveCapacity(entry.size)
            var s = entry.start
            var count = 0
            while s != Self.endOfChain && s != Self.freeSector && out.count < entry.size {
                guard s >= 0, s < miniFAT.count else { throw Failure.damaged("a small stream points outside its table") }
                let off = s * miniSectorSize
                guard off < miniStream.count else { throw Failure.damaged("a small stream is cut short") }
                out += miniStream[off..<min(miniStream.count, off + miniSectorSize)]
                s = miniFAT[s]
                count += 1
                if count > miniFAT.count { throw Failure.damaged("a small stream loops") }
            }
            guard out.count >= entry.size else { throw Failure.damaged("a small stream is cut short") }
            return Data(out.prefix(entry.size))
        }
        var out: [UInt8] = []
        out.reserveCapacity(entry.size)
        var s = entry.start
        var count = 0
        while s != Self.endOfChain && s != Self.freeSector && out.count < entry.size {
            guard s >= 0, s < fat.count else { throw Failure.damaged("a stream points outside the file") }
            let off = (s + 1) * sectorSize
            guard off < bytes.count else { throw Failure.damaged("a stream is cut short") }
            out += bytes[off..<min(bytes.count, off + sectorSize)]
            s = fat[s]
            count += 1
            if count > fat.count { throw Failure.damaged("a stream loops") }
        }
        guard out.count >= entry.size else { throw Failure.damaged("a stream is cut short") }
        return Data(out.prefix(entry.size))
    }
}
