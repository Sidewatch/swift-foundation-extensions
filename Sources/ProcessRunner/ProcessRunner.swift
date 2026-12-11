//
//  ProcessRunner.swift
//  ProcessRunner
//
//  Run a command-line tool and collect its output, without the deadlock.
//
//  Created by David Sherlock on 8/5/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation
import FoundationExtensions

/// Runs external tools and returns what they printed.
///
/// A `Pipe` that is never drained deadlocks once the child writes more than the pipe buffer
/// (~64 KB): the child blocks in `write(2)` while the parent blocks in `waitUntilExit()`.
/// Draining both streams concurrently, always, is the only shape that cannot deadlock, so it is
/// the only shape this type offers.
public enum ProcessRunner {

    /// What a finished process produced.
    public struct Result: Equatable, Sendable {
        /// Exit status, or -1 when the tool could not be launched at all.
        public let status: Int32
        /// Everything the process wrote to standard output.
        public let stdout: Data
        /// Everything the process wrote to standard error.
        public let stderr: Data
        /// True when the process outlived its `timeout` and was terminated.
        public var timedOut = false
        /// True when standard output passed `outputLimit`: `stdout` holds the first `outputLimit`
        /// bytes and the process was terminated.
        public var truncated = false

        /// `stdout` as UTF-8 with surrounding whitespace trimmed — the common case for
        /// tools whose output is one line (`which`, `git rev-parse`).
        public var trimmedOutput: String {
            stdout.utf8String?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        /// `stdout` as UTF-8, untrimmed; empty when it is not valid UTF-8.
        public var outputText: String { stdout.utf8String ?? "" }
        /// `stderr` as UTF-8, untrimmed; empty when it is not valid UTF-8.
        public var errorText: String { stderr.utf8String ?? "" }
        /// False when the tool could not be started at all (`status == -1`).
        public var launched: Bool { status != -1 }
        /// True when the process exited with status 0.
        public var succeeded: Bool { status == 0 }
    }

    /// Directories appended to `PATH` for GUI-launched apps.
    ///
    /// An app started from Finder inherits a minimal `PATH` that contains neither Homebrew
    /// nor `/usr/local` — so tools the user certainly has installed are simply not found.
    /// Every caller here needs the same augmentation, so it is the default rather than a
    /// thing each one remembers.
    public static let guiPathSupplement = "/opt/homebrew/bin:/usr/local/bin:/usr/bin"

    /// How long a timed-out tool is given to exit on `SIGTERM` before it is sent `SIGKILL`
    /// and its pipes are abandoned.
    public static let killGrace: TimeInterval = 0.5

    /// Run `executable` with `args` and collect both streams.
    ///
    /// - Parameters:
    ///   - executable: Absolute path to the tool.
    ///   - args: Arguments, not shell-parsed — no quoting rules, no injection surface.
    ///   - directory: Working directory, or nil to inherit. One that does not exist (or is a file) launches nothing:
    ///     the result is `status == -1` and no failure is reported.
    ///   - input: Written to the child's stdin and closed; nil leaves stdin inherited.
    ///   - environment: Extra variables layered over the process environment (after
    ///     `removing`, so a variable named in both is set to this value).
    ///   - removing: Inherited variables the child must NOT see — the way to undo an
    ///     environment the launching shell left behind.
    ///   - augmentPATH: Append ``guiPathSupplement`` to `PATH` (default true).
    ///   - timeout: Seconds after which a still-running process is terminated, so a wedged
    ///     tool cannot hold the caller; nil waits for as long as it takes. The caller is released
    ///     within `timeout` + ``killGrace`` even when a grandchild keeps the pipes open.
    ///   - outputLimit: Bytes of standard output kept; past them the process is terminated as a
    ///     timed-out one is, so a tool printing without end cannot fill memory. Nil keeps all.
    /// - Returns: The result; `status == -1` when the tool could not be launched, `timedOut` set
    ///   when it was terminated for running past `timeout`, `truncated` when for `outputLimit`.
    public static func run(
        _ executable: String,
        _ args: [String],
        directory: URL? = nil,
        input: Data? = nil,
        environment: [String: String] = [:],
        removing: Set<String> = [],
        augmentPATH: Bool = true,
        timeout: TimeInterval? = nil,
        outputLimit: Int? = nil
    ) -> Result {
        // A folder that is gone (a deleted checkout a poll still names) is not a tool failing: nothing is launched
        // and nothing reported, so a host's diagnostics keep to real failures.
        if let directory, !isExistingFolder(directory) { return Result(status: -1, stdout: Data(), stderr: Data()) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        if let directory { process.currentDirectoryURL = directory }
        process.environment = childEnvironment(adding: environment, removing: removing, augmentPATH: augmentPATH)

        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        let inPipe: Pipe? = input == nil ? nil : Pipe()
        if let inPipe { process.standardInput = inPipe }

        // Raised when the child itself is gone. A descendant it left behind (a hook's `watch &`)
        // can hold the pipes open for as long as it lives; once the child has exited and a pipe
        // has nothing more to read, its drain stops waiting for an end that is not coming.
        let watchdog = Watchdog()
        do { try process.run() } catch {
            let cause = error as NSError
            reportFailure(of: executable, "could not launch (\(cause.domain) \(cause.code))")
            return Result(status: -1, stdout: Data(), stderr: Data())
        }
        // Set only once the child runs: Foundation keeps the handler of a process that never
        // launched, and with it the watchdog it holds (a launch refused at the descriptor limit leaked
        // one per call). A child that exited before the handler was set is caught by the check after it.
        process.terminationHandler = { _ in watchdog.exited.set() }
        if !process.isRunning { watchdog.exited.set() }

        if let inPipe, let input { feed(input, into: inPipe) }

        if let timeout { watchdog.arm(for: process, after: timeout) }

        // Drain BOTH streams concurrently, then wait: this ordering is the whole point of the
        // type. The reads land in a locked box rather than captured `var`s, so strict
        // concurrency can check it.
        let sink = StreamSink()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            sink.setOut(
                drain(outPipe.fileHandleForReading, until: watchdog.abandoned, exited: watchdog.exited, limit: outputLimit) {
                    watchdog.overflowed.set()
                    watchdog.stop(process)
                })
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            sink.setErr(drain(errPipe.fileHandleForReading, until: watchdog.abandoned, exited: watchdog.exited))
            group.leave()
        }
        group.wait()
        process.waitUntilExit()
        if watchdog.fired.value, let timeout { reportFailure(of: executable, "timed out after \(Int(timeout)) s") }
        // Close the read ends now rather than when the pipes are freed: the watchdog's deadline,
        // an autorelease pool or a caller's reference can keep them alive long after the tool
        // exited, and a process that runs tools often then reaches its descriptor limit, where
        // every `open(2)` it makes (reading a file, launching the next tool) fails.
        try? outPipe.fileHandleForReading.close()
        try? errPipe.fileHandleForReading.close()
        return Result(
            status: process.terminationStatus, stdout: sink.out, stderr: sink.err,
            timedOut: watchdog.fired.value, truncated: watchdog.overflowed.value)
    }

    /// Whether `url` names a folder that exists now (a link to one counts).
    private static func isExistingFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// Sets who hears of a run that could not launch or was ended at its timeout — a host's
    /// diagnostics. The handler gets the tool's NAME (never its path or arguments) and the reason,
    /// on whichever thread the run was made from. Nil stops the reports.
    public static func observeFailures(_ handler: (@Sendable (_ tool: String, _ reason: String) -> Void)?) {
        failureLock.lock()
        failureHandler = handler
        failureLock.unlock()
    }

    private static let failureLock = NSLock()
    nonisolated(unsafe) private static var failureHandler: (@Sendable (String, String) -> Void)?

    private static func reportFailure(of executable: String, _ reason: String) {
        failureLock.lock()
        let handler = failureHandler
        failureLock.unlock()
        handler?((executable as NSString).lastPathComponent, reason)
    }

    /// The inherited environment minus `removing`, plus `adding`, with `PATH` augmented on request.
    private static func childEnvironment(
        adding: [String: String], removing: Set<String>, augmentPATH: Bool
    ) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for name in removing { env.removeValue(forKey: name) }
        if augmentPATH {
            env["PATH"] = env["PATH"].map { "\($0):\(guiPathSupplement)" } ?? guiPathSupplement
        }
        for (k, v) in adding { env[k] = v }
        return env
    }

    /// Writes `input` to the child's stdin on a background hop and closes it: a child that
    /// never reads stdin would otherwise block this thread before draining of its output starts.
    ///
    /// A child that exits without reading it all leaves a pipe nobody reads. Writing to one sends
    /// `SIGPIPE`, which ends the whole process unless the descriptor opts out, and Foundation's
    /// non-throwing `write(_:)` raises an exception for the error that follows: the descriptor
    /// opts out and the throwing write is used, so the rest of the input is simply dropped.
    private static func feed(_ input: Data, into pipe: Pipe) {
        DispatchQueue.global(qos: .utility).async {
            _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? pipe.fileHandleForWriting.write(contentsOf: input)
            try? pipe.fileHandleForWriting.close()
        }
    }

    /// Reads `handle` to EOF, or until `abandoned` is raised — the pipe may be held open by a
    /// grandchild that outlives the timed-out child, and reading to EOF would wait for it — or
    /// until more than `limit` bytes came: then the first `limit` are kept and `onLimit` runs.
    ///
    /// Polls in short ticks so the abandon flag is noticed; a stream that reaches EOF (the
    /// normal case) returns at once. Once `exited` is raised (the child itself is gone) a tick
    /// with nothing to read ends the drain: whatever the child wrote is already in the pipe, and
    /// what still holds it open is a descendant nobody is waiting for.
    private static func drain(
        _ handle: FileHandle, until abandoned: Flag, exited: Flag, limit: Int? = nil, onLimit: () -> Void = {}
    ) -> Data {
        let fd = handle.fileDescriptor
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var pollee = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        while !abandoned.value {
            pollee.revents = 0
            let ready = poll(&pollee, 1, 200)
            if ready < 0 { if errno == EINTR { continue } else { break } }
            if ready == 0 {
                if exited.value { break }
                continue
            }
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                data.append(contentsOf: buffer[0..<count])
                if let limit, data.count > limit {
                    data = data.prefix(limit)
                    onLimit()
                    break
                }
            } else if count == 0 || (errno != EINTR && errno != EAGAIN) {
                break  // EOF, or a read error that will not clear
            }
        }
        return data
    }

    /// A boolean raised once, readable from any thread.
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var raised = false
        func set() { lock.lock(); raised = true; lock.unlock() }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return raised }
    }

    /// Terminates a process that outlives its timeout: `SIGTERM` at the deadline, `SIGKILL`
    /// after ``killGrace``, then `abandoned` so the drains stop waiting on pipes a grandchild
    /// may still hold open.
    ///
    /// `Process` launches the child as the leader of its own process group, and `terminate()`
    /// signals that group, so ordinary grandchildren die with the child. One that ignores
    /// `SIGTERM` (an ignore disposition survives `exec`) does not, hence the group `SIGKILL`;
    /// one that moved to its own session survives even that, hence the abandon flag.
    private final class Watchdog: @unchecked Sendable {
        let fired = Flag()
        let abandoned = Flag()
        /// Raised when the child has exited, however it did.
        let exited = Flag()
        /// Raised when standard output passed its limit.
        let overflowed = Flag()

        /// Holds `process` weakly: a run that finished long before its deadline must not keep the
        /// `Process`, and the pipes it holds, alive until then.
        func arm(for process: Process, after timeout: TimeInterval) {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { [self, weak process] in
                guard let process, process.isRunning else { return }
                fired.set()
                stop(process)
            }
        }

        /// Ends `process` now: `SIGTERM`, then `SIGKILL` after ``killGrace``, then `abandoned`.
        func stop(_ process: Process) {
            if process.isRunning { process.terminate() }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + killGrace) { [self] in
                if process.isRunning { killHard(process) }
                abandoned.set()
            }
        }

        /// `SIGKILL` to the child's whole process group when it leads one, else to the child alone.
        private func killHard(_ process: Process) {
            let pid = process.processIdentifier
            kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
        }
    }

    /// Collects the two drained streams from the queues that read them.
    ///
    /// Locked even though the `DispatchGroup` join already orders the writes before the read, so
    /// it stays correct if the drain logic is reshaped; the lock is uncontended and costs nothing.
    private final class StreamSink: @unchecked Sendable {
        private let lock = NSLock()
        private var outStorage = Data()
        private var errStorage = Data()

        func setOut(_ d: Data) { lock.lock(); outStorage = d; lock.unlock() }
        func setErr(_ d: Data) { lock.lock(); errStorage = d; lock.unlock() }
        var out: Data { lock.lock(); defer { lock.unlock() }; return outStorage }
        var err: Data { lock.lock(); defer { lock.unlock() }; return errStorage }
    }

    /// Absolute path of `tool` on `PATH`, or nil when it is not installed.
    public static func which(_ tool: String) -> String? {
        let result = run("/usr/bin/which", [tool])
        guard result.succeeded else { return nil }
        let path = result.trimmedOutput
        return path.isEmpty ? nil : path
    }
}
