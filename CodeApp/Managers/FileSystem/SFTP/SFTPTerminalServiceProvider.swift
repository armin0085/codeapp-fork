//
//  SFTPTerminalServiceProvider.swift
//  Code
//
//  Created by Ken Chung on 3/5/2022.
//

import Foundation
import NMSSH

class SFTPTerminalServiceProvider: NSObject, TerminalServiceProvider {
    private var session: NMSSHSession!
    private let baseURL: URL
    private let username: String
    private(set) var storedAuthentication: RemoteAuthenticationMode?
    static let tmuxSessionName = "codeapp"
    private var didDisconnect: (() -> Void)? = nil

    private var onStdout: ((Data) -> Void)? = nil
    private var onStderr: ((Data) -> Void)? = nil
    private var onRequestInteractiveKeyboard: ((String) async -> String)
    private let queue = DispatchQueue(label: "terminal.serial.queue")

    init?(
        baseURL: URL, username: String,
        onRequestInteractiveKeyboard: @escaping ((String) async -> String)
    ) {
        guard baseURL.scheme == "sftp",
            let host = baseURL.host,
            let port = baseURL.port
        else {
            return nil
        }
        self.baseURL = baseURL
        self.username = username
        self.onRequestInteractiveKeyboard = onRequestInteractiveKeyboard
        super.init()

        queue.async {
            self.session = NMSSHSession(host: host, port: port, andUsername: username)
            self.session.delegate = self
            self.session.channel.delegate = self
        }
    }

    deinit {
        if let session = session {
            queue.async {
                session.channel.closeShell()
                session.disconnect()
            }
        }
        didDisconnect?()
    }

    func connect(
        authentication: RemoteAuthenticationMode
    ) async throws {
        storedAuthentication = authentication
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                self.session.connect()
                self.session.timeout = 10

                if self.session.isConnected {
                    switch authentication {
                    case .plainUsernamePassword(let credentials):
                        self.session.authenticate(byPassword: credentials.password ?? "")

                    case .inMemorySSHKey(let credentials, let privateKeyContent):
                        self.session.authenticateBy(
                            inMemoryPublicKey: nil, privateKey: privateKeyContent,
                            andPassword: credentials.password)

                    case .inFileSSHKey(let credentials, let _privateKeyURL):
                        let privateKeyURL =
                            _privateKeyURL
                            ?? getRootDirectory().appendingPathComponent(".ssh/id_rsa")
                        if let privateKeyContent = try? String(contentsOf: privateKeyURL) {
                            self.session.authenticateBy(
                                inMemoryPublicKey: nil, privateKey: privateKeyContent,
                                andPassword: credentials.password)
                        }
                    }
                }

                if !self.session.isAuthorized {
                    self.session.authenticateByKeyboardInteractive()
                }

                guard self.session.isConnected && self.session.isAuthorized else {
                    continuation.resume(throwing: SFTPError.AuthFailure)
                    return
                }

                do {
                    self.session.channel.requestPty = true
                    self.session.channel.ptyTerminalType = .xterm
                    try self.session.channel.startShell()
                } catch {
                    print("Unable to start shell,", error)
                    continuation.resume(throwing: SFTPError.UnableToStartShell)
                    return
                }

                // Auto-attach tmux when present; silent no-op otherwise.
                let tmuxCommand =
                    "command -v tmux >/dev/null 2>&1 && { tmux attach -t \(Self.tmuxSessionName) 2>/dev/null || tmux new -s \(Self.tmuxSessionName); }\n"
                var tmuxError: NSError?
                self.session.channel.write(
                    Data(tmuxCommand.utf8), error: &tmuxError, timeout: 2)

                continuation.resume()
            }
        }
    }

    func disconnect() {
        queue.async {
            guard self.session != nil else { return }
            self.session.channel.closeShell()
            self.session.disconnect()
        }
        didDisconnect?()
    }

    public func kill() {
        // Write Ctrl-D
    }

    public func setWindowsSize(cols: Int, rows: Int) {
        guard let session = session else { return }
        session.channel.requestSizeWidth(UInt(cols), height: UInt(rows))
    }

    public func write(data: Data) {
        queue.async {
            var err: NSError?
            self.session.channel.write(data, error: &err, timeout: 1)
        }
    }

    /// Creates an additional provider (own NMSSHSession) cloning this
    /// provider's connection target and authentication.
    func makeSiblingProvider() -> SFTPTerminalServiceProvider? {
        guard storedAuthentication != nil else { return nil }
        guard
            let sibling = SFTPTerminalServiceProvider(
                baseURL: baseURL, username: username,
                onRequestInteractiveKeyboard: onRequestInteractiveKeyboard)
        else { return nil }
        sibling.storedAuthentication = storedAuthentication
        return sibling
    }

    func connectWithStoredAuthentication() async throws {
        guard let authentication = storedAuthentication else {
            throw SFTPError.AuthFailure
        }
        try await connect(authentication: authentication)
    }

    /// Runs commands on the server by typing them into the PTY shell.
    /// NMSSH headers are unavailable in-repo and its channel is already in
    /// shell mode, so a dedicated exec request is not usable here; typed
    /// input streams straight back through the normal stdout delegate.
    func executeOnServer(commands: [String], workingDirectory: String?) {
        var parts: [String] = []
        if let workingDirectory = workingDirectory, !workingDirectory.isEmpty {
            parts.append("cd " + Self.shellQuoted(workingDirectory))
        }
        parts.append(contentsOf: commands)
        write(data: Data((parts.joined(separator: " && ") + "\n").utf8))
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public func onStdout(callback: @escaping (Data) -> Void) {
        self.onStdout = callback
    }

    public func onStderr(callback: @escaping (Data) -> Void) {
        self.onStderr = callback
    }

    public func onDisconnect(callback: @escaping () -> Void) {
        self.didDisconnect = callback
    }
}

extension SFTPTerminalServiceProvider: NMSSHSessionDelegate {
    func session(_ session: NMSSHSession, didDisconnectWithError error: Error) {
        didDisconnect?()
    }

    func session(_ session: NMSSHSession, keyboardInteractiveRequest request: String) -> String {
        return UnsafeTask {
            await self.onRequestInteractiveKeyboard(request)
        }.get()
    }
}

extension SFTPTerminalServiceProvider: NMSSHChannelDelegate {

    // func session(_ session: NMSSHSession, keyboardInteractiveRequest request: String) -> String {
    //     print("request received: \(request)")
    //     return ""
    // }

    // func channel(_ channel: NMSSHChannel, didReadError error: String) {
    //     print("didReadError", error)
    // }

    // func channel(_ channel: NMSSHChannel, didReadData message: String) {

    //     print("didReadData", message)
    // }

    func channel(_ channel: NMSSHChannel, didReadRawData data: Data) {
        onStdout?(data)
    }

    func channel(_ channel: NMSSHChannel, didReadRawError error: Data) {
        onStderr?(error)
    }
}
