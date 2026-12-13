import AppKit
import Combine
import Darwin
import Foundation

/// The socket each `ssh` child should find in `SSH_AUTH_SOCK`.
///
/// The app's ssh processes inherit the app's environment, so applying the
/// choice here reaches every connection started afterwards. The launchd value
/// is remembered once, so returning to System restores what the system gave
/// the app. A socket path is never printed.
public enum SSHAgentEnvironment {
    public static let variable = "SSH_AUTH_SOCK"
    public static let maxSocketBytes = 1_024

    /// The value launchd gave the app, captured before the first change.
    nonisolated(unsafe) private static var capturedSystemValue: String??

    public static var systemValue: String? {
        if let capturedSystemValue { return capturedSystemValue }
        let value = ProcessInfo.processInfo.environment[variable]
        capturedSystemValue = value
        return value
    }

    /// A custom socket must be one absolute path. A relative value could name
    /// a different file after a working-directory change, and a control
    /// character never belongs in a path.
    public static func isValidSocketPath(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count <= maxSocketBytes else { return false }
        guard path.hasPrefix("/") else { return false }
        return !path.unicodeScalars.contains {
            $0.value < 0x20 || $0.value == 0x7F
        }
    }

    /// The value the child environment should carry. `nil` removes the
    /// variable so `ssh` uses key files only.
    public static func value(
        for choice: SSHAgentChoice,
        socket: String,
        systemValue: String?
    ) -> String? {
        switch choice {
        case .system: systemValue
        case .none: nil
        case .custom: isValidSocketPath(socket) ? socket : nil
        }
    }

    /// The environment one ssh child receives. It is also the seam the checks
    /// use, so the construction never needs a live agent.
    public static func environment(
        _ base: [String: String],
        choice: SSHAgentChoice,
        socket: String,
        systemValue: String?
    ) -> [String: String] {
        var next = base
        if let value = value(for: choice, socket: socket, systemValue: systemValue) {
            next[variable] = value
        } else {
            next.removeValue(forKey: variable)
        }
        return next
    }

    /// Applies the choice to the app's own environment. New ssh children read
    /// it at spawn; children already running keep their own copy.
    @MainActor
    public static func apply(_ choice: SSHAgentChoice, socket: String) {
        let target = value(for: choice, socket: socket, systemValue: systemValue)
        if let target {
            setenv(variable, target, 1)
        } else {
            unsetenv(variable)
        }
    }

    /// Asks for a custom socket with the system open panel. The completion
    /// runs on the main actor only when the user picks a file.
    @MainActor
    public static func chooseSocket(
        startingAt current: String,
        completion: @escaping @MainActor (String) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.title = "Choose SSH Agent Socket"
        panel.prompt = "Choose"
        if isValidSocketPath(current) {
            panel.directoryURL = URL(fileURLWithPath: current).deletingLastPathComponent()
        }
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let path = url.path
            guard isValidSocketPath(path) else { return }
            Task { @MainActor in
                completion(path)
            }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }
}

/// What `ssh-add -l` reported for one socket, without any key material.
public enum SSHAgentProbeResult: Equatable, Sendable {
    case keys(Int)
    case noKeys
    case unreachable
}

/// Runs `ssh-add -l` off the main thread with a deadline. The output is only
/// counted; no key line, fingerprint or comment is kept or logged.
public enum SSHAgentProbe {
    public static let timeout: TimeInterval = 2

    public static func run(
        socket: String?,
        executable: String = "/usr/bin/ssh-add"
    ) async -> SSHAgentProbeResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: probe(socket: socket, executable: executable))
            }
        }
    }

    private static func probe(socket: String?, executable: String) -> SSHAgentProbeResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-l"]
        var environment = ProcessInfo.processInfo.environment
        if let socket {
            environment[SSHAgentEnvironment.variable] = socket
        } else {
            environment.removeValue(forKey: SSHAgentEnvironment.variable)
        }
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return .unreachable
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline {
            usleep(20_000)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            return .unreachable
        }

        switch process.terminationStatus {
        case 0:
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let count = String(data: data, encoding: .utf8)?
                .split(separator: "\n", omittingEmptySubsequences: true)
                .count ?? 0
            return .keys(count)
        case 1:
            return .noKeys
        default:
            return .unreachable
        }
    }
}

/// The SSH section's live footnote. The pane keeps one and refreshes it when
/// the choice, the socket or the pane appears.
@MainActor
public final class SSHAgentStatusModel: ObservableObject {
    public enum State: Equatable, Sendable {
        case checking
        case keys(Int)
        case noKeys
        case unreachable
        case disabled
        case noSystemAgent
        case needsSocket
    }

    @Published public private(set) var state: State = .checking
    private var generation = 0

    public init() {}

    public var footnote: String {
        switch state {
        case .checking:
            "Checking the SSH agent\u{2026}"
        case .keys(1):
            "The SSH agent has one key."
        case .keys(let count):
            "The SSH agent has \(count) keys."
        case .noKeys:
            "The SSH agent has no keys. ssh uses your key files."
        case .unreachable:
            "The SSH agent could not be reached. ssh uses your key files."
        case .disabled:
            "ssh uses key files only."
        case .noSystemAgent:
            "No system SSH agent is set. ssh uses your key files."
        case .needsSocket:
            "Choose a socket for the SSH agent."
        }
    }

    public func refresh(choice: SSHAgentChoice, socket: String) async {
        generation += 1
        let current = generation
        let resolved: String?
        switch choice {
        case .none:
            state = .disabled
            return
        case .system:
            resolved = SSHAgentEnvironment.systemValue
            if resolved == nil {
                state = .noSystemAgent
                return
            }
        case .custom:
            guard SSHAgentEnvironment.isValidSocketPath(socket) else {
                state = .needsSocket
                return
            }
            resolved = socket
        }

        state = .checking
        let result = await SSHAgentProbe.run(socket: resolved)
        guard current == generation else { return }
        switch result {
        case .keys(let count) where count > 0: state = .keys(count)
        case .keys: state = .noKeys
        case .noKeys: state = .noKeys
        case .unreachable: state = .unreachable
        }
    }
}
