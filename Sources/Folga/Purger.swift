import Foundation

/// Frees purgeable space the way macOS does when a disk runs low: it thins local Time Machine
/// snapshots, then fills the disk with a temporary file so the system purges iCloud copies and
/// caches, and deletes the file. Nothing of the user's is deleted directly.
enum Purger {
    struct Progress: Sendable {
        var free: Int64
        var purgeable: Int64
        var startPurgeable: Int64
        var fraction: Double {
            guard startPurgeable > 0 else { return 1 }
            return min(max(1 - Double(purgeable) / Double(startPurgeable), 0), 1)
        }
    }

    struct Result: Sendable {
        var freeBefore: Int64
        var freeAfter: Int64
        var purgeableLeft: Int64
        var cancelled = false
        var failed = false
        var gained: Int64 { max(freeAfter - freeBefore, 0) }
    }

    final class Cancel: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var isOn: Bool { lock.withLock { on } }
        func set() { lock.withLock { on = true } }
    }

    /// Free space never goes below this while we press, so other apps can still write.
    static let floor: Int64 = 2_000_000_000
    static let chunk: Int64 = 1_000_000_000
    /// Below this, what's left is not worth pressing for.
    static let enough: Int64 = 300_000_000

    static var pressureFile: URL {
        Scanner.home.appendingPathComponent("Library/Caches/marketing.gui.folga/pressure.tmp")
    }

    /// A crash mid-run would leave the file behind; the app calls this on launch.
    static func removeLeftover() {
        try? FileManager.default.removeItem(at: pressureFile)
    }

    /// `limit` caps how much is allocated (tests). `maxSeconds` bounds the whole run.
    static func run(limit: Int64? = nil, maxSeconds: Double = 300, cancel: Cancel = Cancel(),
                    report: @Sendable (Progress) -> Void = { _ in }) -> Result {
        let dir = pressureFile.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let start = DiskInfo.current(at: dir) else {
            return Result(freeBefore: 0, freeAfter: 0, purgeableLeft: 0, failed: true)
        }

        if !Scanner.isSandboxedHome {
            // Local snapshots are the cheapest part of purgeable space; this needs no admin rights.
            _ = Shell.run("tmutil", ["thinlocalsnapshots", "/", "999999999999999", "4"], timeout: 120)
        }

        let fd = open(pressureFile.path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
        guard fd >= 0 else {
            return Result(freeBefore: start.free, freeAfter: start.free, purgeableLeft: start.purgeable, failed: true)
        }
        var allocated: Int64 = 0
        var waited = 0
        var cancelled = false
        let deadline = Date.now.addingTimeInterval(maxSeconds)

        while Date.now < deadline {
            if cancel.isOn { cancelled = true; break }
            guard let now = DiskInfo.current(at: dir) else { break }
            report(Progress(free: now.free, purgeable: now.purgeable, startPurgeable: start.purgeable))
            if limit == nil && now.purgeable < enough { break }   // tests press up to the limit
            if let limit, allocated >= limit { break }

            let room = now.free - floor
            if room > 64_000_000 {
                let n = min(chunk, room, limit.map { $0 - allocated } ?? .max)
                guard grow(fd, from: allocated, by: n) else { break }
                allocated += n
                waited = 0
                continue
            }
            // Near the floor: give macOS time to purge. Stop after 20s without new room.
            waited += 1
            if waited > 40 { break }
            Thread.sleep(forTimeInterval: 0.5)
        }

        close(fd)
        removeLeftover()
        Thread.sleep(forTimeInterval: 1)
        let end = DiskInfo.current(at: dir)
        return Result(freeBefore: start.free, freeAfter: end?.free ?? start.free,
                      purgeableLeft: end?.purgeable ?? start.purgeable, cancelled: cancelled)
    }

    /// Reserves real blocks: preallocation when the file system supports it, zeros otherwise.
    private static func grow(_ fd: Int32, from offset: Int64, by length: Int64) -> Bool {
        var store = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: Int32(F_PEOFPOSMODE),
                             fst_offset: 0, fst_length: off_t(length), fst_bytesalloc: 0)
        if fcntl(fd, F_PREALLOCATE, &store) != -1 {
            return ftruncate(fd, off_t(offset + length)) == 0
        }
        let block = 8 << 20
        let zeros = [UInt8](repeating: 0, count: block)
        var written: Int64 = 0
        while written < length {
            let n = Int(min(Int64(block), length - written))
            let r = zeros.withUnsafeBytes { pwrite(fd, $0.baseAddress, n, off_t(offset + written)) }
            if r <= 0 { return false }
            written += Int64(r)
        }
        return true
    }
}
