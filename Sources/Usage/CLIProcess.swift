import Darwin
import Foundation

// Headroom polls its CLI synchronously on a worker without a running event loop.
// Own the pipes and reap the child here, independent of Foundation termination notifications.
struct CLIProcess: ~Copyable {
    private let pid: pid_t
    private let input: Int32?
    let output: Int32
    let errors: Int32

    init(_ executable: URL, arguments: [String], environment: [String: String], rpc: Bool) throws {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw QueryError.unavailable }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else { throw QueryError.unavailable }
        defer { posix_spawnattr_destroy(&attributes) }

        // Inherit only the descriptors explicitly mapped to stdin, stdout and stderr.
        var mask = sigset_t()
        let flags = POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK
        guard let home = environment["HOME"], Self.changeDirectory(&actions, home) == 0,
              posix_spawnattr_setflags(&attributes, Int16(flags)) == 0,
              posix_spawnattr_setsigmask(&attributes, &mask) == 0 else { throw QueryError.unavailable }

        var childEnds = [Int32](), parentEnds = [Int32]()
        defer {
            for fd in childEnds { close(fd) }
            for fd in parentEnds { close(fd) }
        }
        func connect(_ stream: Int32) throws -> Int32 {
            var pair: [Int32] = [-1, -1]
            guard pipe(&pair) == 0 else { throw QueryError.unavailable }
            let reader = pair[0], writer = pair[1]
            let (parent, child) = stream == STDIN_FILENO ? (writer, reader) : (reader, writer)
            parentEnds.append(parent)
            childEnds.append(child)
            guard posix_spawn_file_actions_adddup2(&actions, child, stream) == 0 else { throw QueryError.unavailable }
            return parent
        }
        let input: Int32?
        if rpc {
            let fd = try connect(STDIN_FILENO)
            guard fcntl(fd, F_SETNOSIGPIPE, 1) == 0 else { throw QueryError.unavailable }
            input = fd
        } else {
            guard posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0 else {
                throw QueryError.unavailable
            }
            input = nil
        }
        let output = try connect(STDOUT_FILENO)
        let errors = try connect(STDERR_FILENO)

        let path = executable.path
        let argv = ([path] + arguments).map { strdup($0) }
        let envp = environment.map { strdup("\($0.key)=\($0.value)") }
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var child: pid_t = 0
        guard !argv.contains(nil), !envp.contains(nil),
              posix_spawn(&child, path, &actions, &attributes, argv + [nil], envp + [nil]) == 0 else {
            throw QueryError.unavailable
        }
        pid = child
        self.input = input
        self.output = output
        self.errors = errors
        parentEnds.removeAll() // The process now owns these ends, including on a query error.
    }

    private static func changeDirectory(_ actions: inout posix_spawn_file_actions_t?, _ path: String) -> Int32 {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            return posix_spawn_file_actions_addchdir(&actions, path)
        } else {
            return posix_spawn_file_actions_addchdir_np(&actions, path)
        }
        #else
        return posix_spawn_file_actions_addchdir_np(&actions, path)
        #endif
    }

    func send(_ message: String) throws {
        guard let input else { throw QueryError.unavailable }
        // All three RPC messages fit in a single atomic pipe write.
        let line = message + "\n"
        let size = line.utf8.count
        var sent: Int
        repeat { sent = line.withCString { write(input, $0, size) } } while sent < 0 && errno == EINTR
        guard sent == size else { throw QueryError.unavailable }
    }

    private func reap(_ flags: Int32) -> Bool {
        var result: pid_t
        repeat { result = waitpid(pid, nil, flags) } while result < 0 && errno == EINTR
        return result != 0
    }

    deinit {
        if let input { close(input) }
        close(output)
        close(errors)
        guard !reap(WNOHANG) else { return }

        // An app-server can outlive its response. Give this child one second to
        // exit on SIGTERM, without spinning or waiting forever for an ignored signal.
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        kill(pid, SIGTERM)
        let queue = kqueue()
        if queue >= 0 {
            var watch = kevent(ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
                               fflags: NOTE_EXIT, data: 0, udata: nil)
            var event = kevent()
            var timeout = timespec(tv_sec: 1, tv_nsec: 0)
            let count = kevent(queue, &watch, 1, &event, 1, &timeout)
            // A fast exit can race registration. kevent reports ESRCH either
            // through errno or as the data of an EV_ERROR receipt.
            let failed = event.flags & UInt16(EV_ERROR) != 0
            let exited = count == 1 && !failed && event.fflags & NOTE_EXIT != 0
            let gone = (count < 0 && errno == ESRCH) || (count == 1 && failed && event.data == ESRCH)
            close(queue)
            // NOTE_EXIT can arrive just before the exit status becomes waitable.
            if exited || gone {
                _ = reap(0)
                return
            }
        }
        while !reap(WNOHANG) {
            // A failed or interrupted event registration must not shorten the grace period.
            if ProcessInfo.processInfo.systemUptime < deadline {
                usleep(10_000)
                continue
            }
            kill(pid, SIGKILL)
            _ = reap(0)
            break
        }
    }
}
