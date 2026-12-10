import Foundation

/// Frees purgeable space the way macOS does when a disk runs low: it thins local Time Machine
/// snapshots, then reserves free space so the system purges iCloud copies and caches, and
/// releases the reservation. Nothing of the user's is deleted directly.
///
/// The reservation is blocks preallocated past the end of an empty, already-unlinked file:
/// - never extend the file over them (no ftruncate, no writes): blocks inside the file's size
///   that were never written must be zero-filled by APFS when the file is closed. That is what
///   froze the Mac in 1.5 — tens of GB of zeros written in the kernel, holding a file-system lock;
/// - the file is unlinked right after opening, so closing it (or the app dying) just drops the
///   blocks, instantly, and nothing is ever left on disk.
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
        var seconds: Double = 0
        var gained: Int64 { max(freeAfter - freeBefore, 0) }
    }

    final class Cancel: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var isOn: Bool { lock.withLock { on } }
        func set() { lock.withLock { on = true } }
    }

    /// Free space never goes below this while we press: room for swap and apps that write.
    static let floor: Int64 = 6_000_000_000
    /// Reserved per step; smaller close to the floor so each kernel call stays short.
    static let chunk: Int64 = 2_000_000_000
    static let smallChunk: Int64 = 256_000_000
    /// Below this, what's left is not worth pressing for.
    static let enough: Int64 = 300_000_000

    static var folder: URL {
        Scanner.home.appendingPathComponent("Library/Caches/marketing.gui.folga")
    }
    /// 1.5 kept a real file here; remove it if a run of that version was interrupted.
    static var legacyFile: URL { folder.appendingPathComponent("pressure.tmp") }

    static func removeLeftover() {
        try? FileManager.default.removeItem(at: legacyFile)
    }

    /// `limit` caps the reservation and `force` presses even with nothing purgeable (tests).
    static func run(limit: Int64? = nil, force: Bool = false, maxSeconds: Double = 180,
                    cancel: Cancel = Cancel(), report: @Sendable (Progress) -> Void = { _ in }) -> Result {
        let started = Date.now
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let start = DiskInfo.current(at: folder) else {
            return Result(freeBefore: 0, freeAfter: 0, purgeableLeft: 0, failed: true)
        }

        if !Scanner.isSandboxedHome {
            // Local snapshots are the cheapest part of purgeable space; this needs no admin rights.
            _ = Shell.run("tmutil", ["thinlocalsnapshots", "/", "999999999999999", "4"], timeout: 120)
        }

        let path = folder.appendingPathComponent("pressure-\(getpid()).tmp").path
        let fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else {
            return Result(freeBefore: start.free, freeAfter: start.free, purgeableLeft: start.purgeable, failed: true)
        }
        unlink(path)   // from here on the space lives only as long as `fd`

        var reserved: Int64 = 0
        var waited = 0
        var cancelled = false
        var failed = false
        let deadline = started.addingTimeInterval(maxSeconds)

        while Date.now < deadline {
            if cancel.isOn { cancelled = true; break }
            guard let now = DiskInfo.current(at: folder) else { break }
            report(Progress(free: now.free, purgeable: now.purgeable, startPurgeable: start.purgeable))
            if !force && now.purgeable < enough { break }
            if let limit, reserved >= limit { break }

            let room = now.free - floor
            if room > smallChunk {
                var n = min(room > 4 * chunk ? chunk : smallChunk, room)
                if let limit { n = min(n, limit - reserved) }
                guard reserve(fd, n) else { failed = reserved == 0; break }
                reserved += n
                waited = 0
                continue
            }
            // At the floor: give macOS time to purge. Stop after 20s without new room.
            waited += 1
            if waited > 40 { break }
            Thread.sleep(forTimeInterval: 0.5)
        }

        close(fd)   // unlinked and never written: the blocks are dropped, no zero-fill
        Thread.sleep(forTimeInterval: 1)
        let end = DiskInfo.current(at: folder)
        return Result(freeBefore: start.free, freeAfter: end?.free ?? start.free,
                      purgeableLeft: end?.purgeable ?? start.purgeable,
                      cancelled: cancelled, failed: failed, seconds: Date.now.timeIntervalSince(started))
    }

    /// Preallocates `length` more bytes past the physical end of the file, without touching its size.
    private static func reserve(_ fd: Int32, _ length: Int64) -> Bool {
        var store = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: Int32(F_PEOFPOSMODE),
                             fst_offset: 0, fst_length: off_t(length), fst_bytesalloc: 0)
        return fcntl(fd, F_PREALLOCATE, &store) != -1
    }
}
