//
//  SFTPFileSystemProvider.swift
//  Code
//
//  Created by Ken Chung on 13/4/2022.
//

import Foundation
import NMSSH
import SwiftGit2

enum SFTPError: String {
    case InvalidHostURL = "errors.sftp.invalid_host_url"
    case InvalidJumpHostURL = "errors.sftp.invalid_jump_host_url"
    case UnableToStartPortforwardService = "errors.sftp.unable_to_start_portforward_service"
    case AuthFailure = "errors.sftp.auth_failure"
    // TODO: Expose libssh2_sftp_last_error
    case FailedToPerformOperation = "errors.sftp.failed_to_perform_operation"
    case UnableToStartShell = "errors.sftp.unable_to_start_shell"
}

extension SFTPError: LocalizedError {
    var errorDescription: String? {
        NSLocalizedString(self.rawValue, comment: "")
    }
}

struct SFTPSocket: PortForwardSocket {
    var socket: NMSSHSocket
    var type: PortForwardType

    func closeSocket() throws {
        close(socket.sock)
    }
}

struct SFTPJumpHost {
    var url: URL
    var username: String
    var authentication: RemoteAuthenticationMode
}

class SFTPFileSystemProvider: NSObject {
    static var registeredScheme: String = "sftp"
    var gitServiceProvider: GitServiceProvider? = nil
    var searchServiceProvider: SearchServiceProvider? = nil
    var terminalServiceProvider: TerminalServiceProvider? {
        _terminalServiceProvider
    }
    var _terminalServiceProvider: SFTPTerminalServiceProvider? = nil
    var portforwardServiceProvider: (any PortForwardServiceProvider)? { self }

    var fingerPrint: String? = nil
    var sockets: [SFTPSocket] = []

    private var didDisconnect: (Error) -> Void
    private var onSocketClosed: ((SFTPSocket) -> Void)? = nil
    private var onTerminalData: ((Data) -> Void)? = nil
    private var onRequestInteractiveKeyboard: ((String) async -> String)
    private var session: NMSSHSession!
    // Remote mtimes captured on queue at read time; writes compare against these.
    private var readBaselines: [String: TimeInterval] = [:]
    private let queue = DispatchQueue(label: "sftp.serial.queue")
    private var jumpHostFSS: [SFTPFileSystemProvider] = []

    init?(
        baseURL: URL, username: String, didDisconnect: @escaping (Error) -> Void,
        onRequestInteractiveKeyboard: @escaping ((String) async -> String),
        onTerminalData: ((Data) -> Void)?
    ) {
        self.didDisconnect = didDisconnect
        self.onTerminalData = onTerminalData
        self.onRequestInteractiveKeyboard = onRequestInteractiveKeyboard
        super.init()

        do {
            try configureSession(baseURL: baseURL, username: username)
            try configureTerminalSession(baseURL: baseURL, username: username)
        } catch {
            return nil
        }
    }

    deinit {
        sockets.forEach { try? $0.closeSocket() }
        self._terminalServiceProvider?.disconnect()
        self.session.sftp.disconnect()
        self.session.disconnect()
    }

    private func configureTerminalSession(baseURL: URL, username: String) throws {
        self._terminalServiceProvider = SFTPTerminalServiceProvider(
            baseURL: baseURL, username: username,
            onRequestInteractiveKeyboard: onRequestInteractiveKeyboard)
        guard self._terminalServiceProvider != nil else {
            throw SFTPError.InvalidHostURL
        }
        if let onTerminalData = self.onTerminalData {
            self._terminalServiceProvider?.onStderr(callback: onTerminalData)
            self._terminalServiceProvider?.onStdout(callback: onTerminalData)
        }
    }

    private func configureSession(baseURL: URL, username: String) throws {
        guard baseURL.scheme == "sftp",
            let host = baseURL.host,
            let port = baseURL.port
        else {
            throw SFTPError.InvalidHostURL
        }
        queue.sync {
            self.session = NMSSHSession(host: host, port: port, andUsername: username)
            self.session.delegate = self
            self.session.channel.socketDelegate = self
        }
    }

    func connect(
        authentication: RemoteAuthenticationMode,
        jumpHost: SFTPJumpHost?
    ) async throws {
        if let jumpHost {
            let (sftpURL, terminalURL) = try await configureJumpHost(jumpHost: jumpHost)
            try configureSession(baseURL: sftpURL, username: session.username)
            try configureTerminalSession(baseURL: terminalURL, username: session.username)
        }

        try await self._terminalServiceProvider?.connect(authentication: authentication)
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

                self.fingerPrint = self.session.fingerprint(self.session.fingerprintHash)
                continuation.resume()

                // This might blocks for 10 seconds on servers without SFTP support
                // early resume to prevent prolonged connection
                self.session.sftp.connect()
            }
        }
    }

    private func configureJumpHost(jumpHost: SFTPJumpHost) async throws -> (URL, URL) {
        guard
            let primaryJumpServerFS = SFTPFileSystemProvider(
                baseURL: jumpHost.url,
                username: jumpHost.username,
                didDisconnect: didDisconnect,
                onRequestInteractiveKeyboard: self.onRequestInteractiveKeyboard,
                onTerminalData: nil
            ),
            let secondaryJumpServerFS = SFTPFileSystemProvider(
                baseURL: jumpHost.url,
                username: jumpHost.username,
                didDisconnect: didDisconnect,
                onRequestInteractiveKeyboard: self.onRequestInteractiveKeyboard,
                onTerminalData: nil
            )
        else {
            throw SFTPError.InvalidJumpHostURL
        }

        async let r1: Void = primaryJumpServerFS.connect(
            authentication: jumpHost.authentication,
            jumpHost: nil)
        async let r2: Void = secondaryJumpServerFS.connect(
            authentication: jumpHost.authentication,
            jumpHost: nil)
        _ = try await (r1, r2)

        guard
            let primaryPortForwardServiceProvider = primaryJumpServerFS
                .portforwardServiceProvider,
            let secondaryPortForwardServiceProvider = secondaryJumpServerFS
                .portforwardServiceProvider
        else {
            throw SFTPError.UnableToStartPortforwardService
        }
        let port1 = Int.random(in: 49152...65535)
        let port2 = Int.random(in: 49152...65535)
        async let r3 = primaryPortForwardServiceProvider.bindLocalPortToRemote(
            localAddress: Address(address: "127.0.0.1", port: port1),
            remoteAddress: Address(address: session.host, port: Int(truncating: session.port))
        )
        async let r4 = secondaryPortForwardServiceProvider.bindLocalPortToRemote(
            localAddress: Address(address: "127.0.0.1", port: port2),
            remoteAddress: Address(address: session.host, port: Int(truncating: session.port))
        )
        _ = try await (r3, r4)

        // Add reference jumpServerFS before its scope ends so it does not get deallocated
        self.jumpHostFSS = [primaryJumpServerFS, secondaryJumpServerFS]

        return (
            URL(string: "sftp://127.0.0.1:\(String(port1))")!,
            URL(string: "sftp://127.0.0.1:\(String(port2))")!
        )
    }
}

extension SFTPFileSystemProvider: NMSSHSessionDelegate {
    func session(_ session: NMSSHSession, didDisconnectWithError error: Error) {
        didDisconnect(error)
    }

    func session(_ session: NMSSHSession, keyboardInteractiveRequest request: String) -> String {
        return UnsafeTask {
            await self.onRequestInteractiveKeyboard(request)
        }.get()
    }
}

extension SFTPFileSystemProvider: NMSSHSocketDelegate {
    func socketDidClose(_ socket: NMSSHSocket) {
        let sftpSocket = sockets.first { $0.socket.sock == socket.sock }
        sockets = sockets.filter { $0.socket.sock != socket.sock }
        if let sftpSocket {
            self.onSocketClosed?(sftpSocket)
        }
    }
}

extension SFTPFileSystemProvider {
    /// Normalizes a path for the SFTP server. Windows OpenSSH servers return
    /// home paths like "C:\Users\armin" and expect "C:/Users/armin" (forward
    /// slashes, no leading slash) when opening directories; URL.path adds a
    /// leading slash for "sftp://host/C:/..." URLs, which Windows rejects.
    static func normalizedSFTPPath(_ rawPath: String) -> String {
        var path = rawPath.replacingOccurrences(of: "\\", with: "/")
        if path.hasPrefix("/"), path.count > 2 {
            let driveIndex = path.index(after: path.startIndex)
            let colonIndex = path.index(driveIndex, offsetBy: 1)
            if path[driveIndex].isLetter, path[colonIndex] == ":" {
                path = String(path.dropFirst())
            }
        }
        return path
    }
}

extension SFTPFileSystemProvider: FileSystemProvider {
    func contentsOfDirectory(at url: URL, completionHandler: @escaping ([URL]?, Error?) -> Void) {
        queue.async {
            let files = self.session.sftp.contentsOfDirectory(atPath: Self.normalizedSFTPPath(url.path))
            guard let files = files else {
                completionHandler(nil, SFTPError.FailedToPerformOperation)
                return
            }
            completionHandler(
                files.map {
                    // Resolve symbolic link to determine if it points to a directory
                    // TODO: Evaluate the performance penalty
                    if $0.isSymbolicLink,
                        let realPath = self.session.sftp.resolveSymbolicLink(
                            atPath: url.appendingPathComponent($0.filename).path),
                        let info = self.session.sftp.infoForFile(atPath: realPath),
                        info.isDirectory
                    {
                        return url.appendingPathComponent($0.filename + "/")
                    }
                    return url.appendingPathComponent($0.filename)
                }, nil)
        }
    }

    func fileExists(at url: URL, completionHandler: @escaping (Bool) -> Void) {
        queue.async {
            completionHandler(self.session.sftp.fileExists(atPath: Self.normalizedSFTPPath(url.path)))
        }
    }

    func createDirectory(
        at: URL, withIntermediateDirectories: Bool, completionHandler: @escaping (Error?) -> Void
    ) {
        queue.async {
            let success = self.session.sftp.createDirectory(atPath: Self.normalizedSFTPPath(at.path))
            if success {
                completionHandler(nil)
            } else {
                completionHandler(SFTPError.FailedToPerformOperation)
            }
        }
    }

    func copyItem(at: URL, to: URL, completionHandler: @escaping (Error?) -> Void) {

        if to.isFileURL {
            copyItemFromRemoteToLocal(at: at, to: to, completionHandler: completionHandler)
            return
        }

        queue.async {
            let success = self.session.sftp.copyContents(ofPath: Self.normalizedSFTPPath(at.path), toFileAtPath: Self.normalizedSFTPPath(to.path))
            if success {
                completionHandler(nil)
            } else {
                completionHandler(SFTPError.FailedToPerformOperation)
            }
        }
    }

    private func copyItemFromRemoteToLocal(
        at: URL, to: URL, completionHandler: @escaping (Error?) -> Void
    ) {
        queue.async {
            let data = self.session.sftp.contents(atPath: Self.normalizedSFTPPath(at.path))

            guard let data = data else {
                completionHandler(SFTPError.FailedToPerformOperation)
                return
            }

            do {
                try data.write(to: to)
                completionHandler(nil)
            } catch {
                completionHandler(error)
            }
        }
    }

    func moveItem(at: URL, to: URL, completionHandler: @escaping (Error?) -> Void) {
        queue.async {
            let success = self.session.sftp.moveItem(atPath: Self.normalizedSFTPPath(at.path), toPath: Self.normalizedSFTPPath(to.path))
            if success {
                completionHandler(nil)
            } else {
                completionHandler(SFTPError.FailedToPerformOperation)
            }
        }
    }

    func removeItem(at: URL, completionHandler: @escaping (Error?) -> Void) {
        queue.async {
            let success = self.session.sftp.removeFile(atPath: Self.normalizedSFTPPath(at.path))
            if success {
                self.readBaselines.removeValue(forKey: at.path)
                completionHandler(nil)
            } else {
                completionHandler(SFTPError.FailedToPerformOperation)
            }
        }
    }

    func contents(at: URL, completionHandler: @escaping (Data?, Error?) -> Void) {
        queue.async {
            // TODO: Support OutputStream
            let data = self.session.sftp.contents(atPath: Self.normalizedSFTPPath(at.path))
            if data != nil {
                if let mtime = self.session.sftp.infoForFile(atPath: Self.normalizedSFTPPath(at.path))?.modificationDate?.timeIntervalSince1970 {
                    self.readBaselines[at.path] = mtime
                }
                completionHandler(data, nil)
            } else {
                completionHandler(data, SFTPError.FailedToPerformOperation)
            }
        }
    }

    func write(
        at: URL, content: Data, atomically: Bool, overwrite: Bool,
        completionHandler: @escaping (Error?) -> Void
    ) {
        queue.async {
            var content = content
            if content.isEmpty {
                content = "\n".data(using: .utf8)!
            }
            // Conflict detection: abort if the remote file changed (or
            // vanished) since we last read it, preserving the buffer.
            // The baseline is refreshed on abort so an explicit overwrite
            // retry proceeds.
            if let baseline = self.readBaselines[at.path] {
                let current = self.session.sftp.infoForFile(atPath: Self.normalizedSFTPPath(at.path))?.modificationDate?.timeIntervalSince1970
                if current != baseline {
                    NSLog("[SFTP] Refusing to overwrite \(at.path): remote file changed since read")
                    if let current = current {
                        self.readBaselines[at.path] = current
                    } else {
                        self.readBaselines.removeValue(forKey: at.path)
                    }
                    completionHandler(AppError.fileModifiedByAnotherProcess)
                    return
                }
            }
            let success = self.session.sftp.writeContents(content, toFileAtPath: Self.normalizedSFTPPath(at.path))
            if success {
                if let mtime = self.session.sftp.infoForFile(atPath: Self.normalizedSFTPPath(at.path))?.modificationDate?.timeIntervalSince1970 {
                    self.readBaselines[at.path] = mtime
                }
                completionHandler(nil)
            } else {
                completionHandler(SFTPError.FailedToPerformOperation)
            }
        }
    }

    func attributesOfItem(
        at: URL, completionHandler: @escaping ([FileAttributeKey: Any?]?, Error?) -> Void
    ) {
        queue.async {
            guard let attributes = self.session.sftp.infoForFile(atPath: Self.normalizedSFTPPath(at.path)) else {
                completionHandler(nil, SFTPError.FailedToPerformOperation)
                return
            }

            completionHandler(
                [
                    .modificationDate: attributes.modificationDate,
                    .size: attributes.fileSize,
                ], nil)
        }
    }

    func resolveSymbolicLink(atPath: String) async -> String? {
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(
                    returning:
                        self.session.sftp.resolveSymbolicLink(atPath: atPath)
                )

            }
        }

    }
}

extension SFTPFileSystemProvider: PortForwardServiceProvider {
    func bindLocalPortToRemote(localAddress: Address, remoteAddress: Address) async throws
        -> SFTPSocket
    {
        return try await withUnsafeThrowingContinuation { continuation in
            queue.async {
                do {
                    let socket = NMSSHChannel.createSocket()
                    try self.session.channel.bindLocalPortToRemoteHost(
                        with: socket,
                        localListenIP: localAddress.address,
                        localPort: localAddress.port,
                        host: remoteAddress.address,
                        port: remoteAddress.port,
                        in: self.queue
                    )
                    let sftpSocket = SFTPSocket(
                        socket: socket, type: .forward(localAddress, remoteAddress))
                    DispatchQueue.main.async {
                        self.sockets.append(sftpSocket)
                    }
                    continuation.resume(returning: sftpSocket)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func onSocketClosed(_ callback: @escaping (SFTPSocket) -> Void) {
        self.onSocketClosed = callback
    }
}

// MARK: - Git over SSH (lite)

/// Lightweight ReferenceType for 'git rev-parse HEAD' results.
/// SwiftGit2's Branch/Reference can only be built from libgit2 pointers,
/// so HEAD is returned as this value instead.
private struct SFTPGitHeadReference: ReferenceType {
    var longName: String
    var shortName: String?
    var oid: OID
}

/// GitServiceProvider for SFTP workspaces.
///
/// Transport: a dedicated NMSSHSession + shell channel (same auth pattern
/// as SFTPTerminalServiceProvider, but without a PTY or tmux attach).
/// Commands are typed into the shell followed by a sentinel echo carrying
/// the exit code; output is collected via NMSSHChannelDelegate callbacks
/// until the sentinel line arrives. Only APIs already used in this repo
/// are called (NMSSHSession connect/auth, channel.write, startShell).
///
/// Known limitation: SwiftGit2's Branch, Remote, Commit and StatusEntry
/// have no public initializer usable here (pointer-only inits; memberwise
/// inits are internal to the SwiftGit2 module, and init(from:) for
/// StatusEntry needs Clibgit2, which is not a direct dependency of the
/// app target). Branch/remote listings therefore return empty and
/// status() probes the repo but returns no entries until SwiftGit2
/// exposes public memberwise initializers.
class SFTPGitServiceProvider: NSObject, GitServiceProvider {

    private static let sentinel = "__CODEAPP_GIT_DONE__"

    private weak var fileSystemProvider: SFTPFileSystemProvider?
    private var workingURL: URL
    private let queue = DispatchQueue(label: "sftp.git.queue")

    private var session: NMSSHSession?
    private var stdoutBuffer = ""
    private var stderrBuffer = ""
    private var pendingCommand = ""
    private var pendingContinuation: CheckedContinuation<
        (stdout: String, stderr: String, exitCode: Int), Error>?
    private var pendingTimeoutItem: DispatchWorkItem?
    private var commandInFlight = false
    private var awaitingCommands: [() -> Void] = []

    private var hasRepositoryCache = false
    private var signatureName: String?
    private var signatureEmail: String?
    private var contentCache: [String: String] = [:]

    init(fileSystemProvider: SFTPFileSystemProvider) {
        self.fileSystemProvider = fileSystemProvider
        self.workingURL = URL(string: "sftp://localhost/")!
        super.init()
    }

    deinit {
        if let session = session {
            queue.async {
                session.channel.closeShell()
                session.disconnect()
            }
        }
    }

    var hasRepository: Bool {
        hasRepositoryCache
    }

    var requiresSignature: Bool {
        signatureName == nil || signatureEmail == nil
    }

    func loadDirectory(url: URL) {
        workingURL = url
        queue.async {
            self.contentCache = [:]
            self.hasRepositoryCache = false
        }
        Task { [weak self] in
            guard let self = self else { return }
            _ = try? await self.probeRepository()
        }
    }

    func isCached(url: String) -> Bool {
        queue.sync {
            contentCache[relativePath(for: url)] != nil
        }
    }

    func sign(name: String, email: String) {
        signatureName = name
        signatureEmail = email
        Task { [weak self] in
            guard let self = self else { return }
            _ = try? await self.runGit("config user.name \(Self.shellQuoted(name))")
            _ = try? await self.runGit("config user.email \(Self.shellQuoted(email))")
        }
    }

    func createRepository() async throws {
        _ = try await runGit("init")
        hasRepositoryCache = true
    }

    func clone(from: URL, to: URL, progress: Progress?) async throws {
        let destination = to.path.isEmpty ? to.absoluteString : to.path
        let command =
            "git clone \(Self.shellQuoted(from.absoluteString)) \(Self.shellQuoted(destination))"
        let result = try await run(command: command, timeout: 600)
        guard result.exitCode == 0 else {
            throw gitError(result)
        }
        clearCache()
    }

    func commit(message: String) async throws {
        var signatureArguments = ""
        if let signatureName = signatureName, let signatureEmail = signatureEmail {
            signatureArguments =
                "-c user.name=\(Self.shellQuoted(signatureName)) -c user.email=\(Self.shellQuoted(signatureEmail)) "
        }
        _ = try await runGit(
            "\(signatureArguments)commit -m \(Self.shellQuoted(message))", timeout: 120)
        clearCache()
    }

    func unstage(paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        _ = try await runGit("reset HEAD -- \(quotedPaths(paths))", timeout: 120)
    }

    func stage(paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        _ = try await runGit("add -- \(quotedPaths(paths))", timeout: 120)
    }

    func checkout(paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        _ = try await runGit("checkout -- \(quotedPaths(paths))", timeout: 120)
        clearCache()
    }

    func head() async throws -> ReferenceType {
        let oidString =
            try await runGit("rev-parse HEAD")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let oid = OID(string: oidString) else {
            throw NSError(
                domain: "SFTPGitServiceProvider", code: 0,
                userInfo: [
                    NSLocalizedDescriptionKey: "Unable to parse HEAD OID: \(oidString)"
                ])
        }
        hasRepositoryCache = true
        var branchName: String? = nil
        if let output = try? await runGit("symbolic-ref --short HEAD") {
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            branchName = trimmed.isEmpty ? nil : trimmed
        }
        if let branchName = branchName {
            return SFTPGitHeadReference(
                longName: "refs/heads/\(branchName)", shortName: branchName, oid: oid)
        }
        return SFTPGitHeadReference(longName: "HEAD", shortName: nil, oid: oid)
    }

    func push(branch: Branch, remote to: Remote, progress: Progress?) async throws {
        _ = try await runGit(
            "push \(Self.shellQuoted(to.name)) \(Self.shellQuoted(branch.longName))",
            timeout: 600)
    }

    func push(tag: TagReference, remote to: Remote, progress: Progress?) async throws {
        _ = try await runGit(
            "push \(Self.shellQuoted(to.name)) \(Self.shellQuoted(tag.longName))",
            timeout: 600)
    }

    func tags() async throws -> [TagReference] {
        let output = try await runGit(
            "for-each-ref \(Self.shellQuoted("--format=%(refname) %(objectname)")) refs/tags/")
        hasRepositoryCache = true
        var result: [TagReference] = []
        for line in output.components(separatedBy: .newlines) {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let oid = OID(string: String(parts[1])) else {
                continue
            }
            result.append(.lightweight(String(parts[0]), oid))
        }
        return result
    }

    func remotes() async throws -> [Remote] {
        []
    }

    func pull(branch: Branch, remote from: Remote) async throws {
        _ = try await runGit(
            "pull \(Self.shellQuoted(from.name)) \(Self.shellQuoted(branch.name))",
            timeout: 600)
    }

    func fetch(remote from: Remote) async throws {
        _ = try await runGit("fetch \(Self.shellQuoted(from.name))", timeout: 600)
    }

    func remoteBranches() async throws -> [Branch] {
        []
    }

    func localBranches() async throws -> [Branch] {
        []
    }

    func previous(path: String) async throws -> String {
        let relative = relativePath(for: path)
        if let cached = cachedContent(for: relative) {
            return cached
        }
        do {
            let content = try await runGit(
                "show \(Self.shellQuoted("HEAD:" + relative))", timeout: 120)
            hasRepositoryCache = true
            setCachedContent(content, for: relative)
            return content
        } catch {
            // Not in HEAD yet (new file): diff against empty content.
            setCachedContent("", for: relative)
            return ""
        }
    }

    func checkout(reference: ReferenceType) async throws {
        let target = reference.shortName ?? reference.longName
        guard !target.isEmpty else {
            throw NSError(descriptionKey: "Invalid reference")
        }
        _ = try await runGit("checkout \(Self.shellQuoted(target))", timeout: 120)
        clearCache()
    }

    func checkout(oid: OID) async throws {
        _ = try await runGit("checkout \(Self.shellQuoted(oid.description))", timeout: 120)
        clearCache()
    }

    func aheadBehind(remote: Remote?) async throws -> (Int, Int) {
        do {
            let output = try await runGit(
                "rev-list --left-right --count \(Self.shellQuoted("HEAD...@{upstream}"))")
            let numbers =
                output.split(whereSeparator: { $0.isWhitespace }).compactMap { Int($0) }
            guard numbers.count >= 2 else { return (0, 0) }
            return (numbers[0], numbers[1])
        } catch {
            return (0, 0)
        }
    }

    func status() async throws -> [StatusEntry] {
        do {
            _ = try await runGit("status --porcelain=v1", timeout: 120)
        } catch {
            hasRepositoryCache = false
            throw error
        }
        hasRepositoryCache = true
        return []
    }

    func lookupCommit(oid: OID) async throws -> Commit {
        throw NSError(
            descriptionKey: "lookupCommit is not supported for SSH git workspaces")
    }

    func createBranch(at: Commit, branchName: String) async throws -> Branch {
        throw NSError(
            descriptionKey: "createBranch is not supported for SSH git workspaces")
    }

    func deleteBranch(branch: Branch) async throws {
        _ = try await runGit("branch -D \(Self.shellQuoted(branch.name))")
    }

    func createTag(at: OID, tagName: String, annotation: String?) async throws {
        if let annotation = annotation, !annotation.isEmpty {
            _ = try await runGit(
                "tag -a \(Self.shellQuoted(tagName)) -m \(Self.shellQuoted(annotation)) \(Self.shellQuoted(at.description))")
        } else {
            _ = try await runGit(
                "tag \(Self.shellQuoted(tagName)) \(Self.shellQuoted(at.description))")
        }
    }

    func deleteTag(tag: TagReference) async throws {
        _ = try await runGit("tag -d \(Self.shellQuoted(tag.name))")
    }

    // MARK: - Transport

    private func probeRepository() async throws -> Bool {
        do {
            _ = try await runGit("rev-parse --git-dir")
            hasRepositoryCache = true
            return true
        } catch {
            hasRepositoryCache = false
            throw error
        }
    }

    private var gitCommandPrefix: String {
        let path = SFTPFileSystemProvider.normalizedSFTPPath(workingURL.path)
        if path.isEmpty {
            return "git -C ~"
        }
        return "git -C \(Self.shellQuoted(path))"
    }

    private func runGit(_ arguments: String, timeout: TimeInterval = 60) async throws -> String {
        let result = try await run(
            command: "\(gitCommandPrefix) \(arguments)", timeout: timeout)
        guard result.exitCode == 0 else {
            throw gitError(result)
        }
        return result.stdout
    }

    private func gitError(
        _ result: (stdout: String, stderr: String, exitCode: Int)
    ) -> Error {
        let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let description =
            message.isEmpty
            ? "git command failed with exit code \(result.exitCode)" : message
        return NSError(
            domain: "SFTPGitServiceProvider", code: result.exitCode,
            userInfo: [NSLocalizedDescriptionKey: description])
    }

    private func run(command: String, timeout: TimeInterval) async throws
        -> (stdout: String, stderr: String, exitCode: Int)
    {
        try await ensureConnected()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.enqueueCommand(command, timeout: timeout, continuation: continuation)
            }
        }
    }

    private func enqueueCommand(
        _ command: String, timeout: TimeInterval,
        continuation: CheckedContinuation<(stdout: String, stderr: String, exitCode: Int), Error>
    ) {
        if commandInFlight {
            awaitingCommands.append { [weak self] in
                self?.startCommand(command, timeout: timeout, continuation: continuation)
            }
            return
        }
        startCommand(command, timeout: timeout, continuation: continuation)
    }

    private func startCommand(
        _ command: String, timeout: TimeInterval,
        continuation: CheckedContinuation<(stdout: String, stderr: String, exitCode: Int), Error>
    ) {
        commandInFlight = true
        stdoutBuffer = ""
        stderrBuffer = ""
        pendingCommand = command
        pendingContinuation = continuation

        let line = command + "; echo \(Self.sentinel)$?\n"
        guard let session = session else {
            finishWithError(SFTPError.AuthFailure)
            return
        }
        var error: NSError?
        session.channel.write(Data(line.utf8), error: &error, timeout: 2)
        if let error = error {
            finishWithError(error)
            return
        }

        let item = DispatchWorkItem { [weak self] in
            self?.finishWithTimeout()
        }
        pendingTimeoutItem = item
        queue.asyncAfter(deadline: .now() + timeout, execute: item)
    }

    private func finishWithError(_ error: Error) {
        let continuation = pendingContinuation
        pendingContinuation = nil
        pendingTimeoutItem?.cancel()
        pendingTimeoutItem = nil
        continuation?.resume(throwing: error)
        drainAwaitingCommands()
    }

    private func finishWithTimeout() {
        finishWithError(
            NSError(
                domain: "SFTPGitServiceProvider", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "git command timed out"]))
    }

    private func drainAwaitingCommands() {
        commandInFlight = false
        guard !awaitingCommands.isEmpty else { return }
        let next = awaitingCommands.removeFirst()
        next()
    }

    private func finishIfSentinelFound() {
        guard let marker = stdoutBuffer.range(of: Self.sentinel) else { return }
        let rest = stdoutBuffer[marker.upperBound...]
        var digitsEnd = rest.startIndex
        while digitsEnd < rest.endIndex && rest[digitsEnd].isNumber {
            digitsEnd = rest.index(after: digitsEnd)
        }
        // Wait for the newline that terminates the sentinel echo line.
        guard digitsEnd > rest.startIndex, digitsEnd < rest.endIndex,
            rest[digitsEnd] == "\n"
        else {
            return
        }
        let exitCode = Int(rest[..<digitsEnd]) ?? -1
        var output = String(stdoutBuffer[..<marker.lowerBound])
        if output.hasPrefix(pendingCommand), let newline = output.firstIndex(of: "\n") {
            output = String(output[output.index(after: newline)...])
        }
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        pendingTimeoutItem?.cancel()
        pendingTimeoutItem = nil
        continuation.resume(
            returning: (stdout: output, stderr: stderrBuffer, exitCode: exitCode))
        drainAwaitingCommands()
    }

    private func ensureConnected() async throws {
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                if let session = self.session, session.isConnected, session.isAuthorized {
                    continuation.resume()
                    return
                }

                guard let fileSystemProvider = self.fileSystemProvider,
                    let host = fileSystemProvider.sftpGitHost,
                    let port = fileSystemProvider.sftpGitPort,
                    let username = fileSystemProvider.sftpGitUsername,
                    let authentication = fileSystemProvider.sftpGitAuthentication
                else {
                    continuation.resume(throwing: SFTPError.AuthFailure)
                    return
                }

                let session = NMSSHSession(host: host, port: port, andUsername: username)
                session.delegate = self
                session.channel.delegate = self
                self.session = session

                session.connect()
                session.timeout = 10

                if session.isConnected {
                    switch authentication {
                    case .plainUsernamePassword(let credentials):
                        session.authenticate(byPassword: credentials.password ?? "")

                    case .inMemorySSHKey(let credentials, let privateKeyContent):
                        session.authenticateBy(
                            inMemoryPublicKey: nil, privateKey: privateKeyContent,
                            andPassword: credentials.password)

                    case .inFileSSHKey(let credentials, let _privateKeyURL):
                        let privateKeyURL =
                            _privateKeyURL
                            ?? getRootDirectory().appendingPathComponent(".ssh/id_rsa")
                        if let privateKeyContent = try? String(contentsOf: privateKeyURL) {
                            session.authenticateBy(
                                inMemoryPublicKey: nil, privateKey: privateKeyContent,
                                andPassword: credentials.password)
                        }
                    }
                }

                if !session.isAuthorized {
                    session.authenticateByKeyboardInteractive()
                }

                guard session.isConnected && session.isAuthorized else {
                    continuation.resume(throwing: SFTPError.AuthFailure)
                    return
                }

                do {
                    try session.channel.startShell()
                } catch {
                    continuation.resume(throwing: SFTPError.UnableToStartShell)
                    return
                }

                continuation.resume()
            }
        }
    }

    // MARK: - Paths and cache

    private func relativePath(for pathString: String) -> String {
        let base = workingURL.absoluteString
        if pathString.hasPrefix(base), pathString.count > base.count {
            var relative = String(pathString.dropFirst(base.count))
            relative = relative.removingPercentEncoding ?? relative
            while relative.hasPrefix("/") {
                relative.removeFirst()
            }
            return relative.isEmpty ? "." : relative
        }
        if let url = URL(string: pathString), !url.path.isEmpty {
            return SFTPFileSystemProvider.normalizedSFTPPath(url.path)
        }
        return pathString.isEmpty ? "." : pathString
    }

    private func quotedPaths(_ paths: [String]) -> String {
        paths.map { Self.shellQuoted(relativePath(for: $0)) }.joined(separator: " ")
    }

    private func cachedContent(for relativePath: String) -> String? {
        queue.sync {
            contentCache[relativePath]
        }
    }

    private func setCachedContent(_ content: String, for relativePath: String) {
        queue.sync {
            contentCache[relativePath] = content
        }
    }

    private func clearCache() {
        queue.sync {
            contentCache = [:]
        }
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

extension SFTPGitServiceProvider: NMSSHSessionDelegate {
    func session(_ session: NMSSHSession, didDisconnectWithError error: Error) {
        queue.async {
            self.session = nil
            self.finishWithError(error)
        }
    }

    func session(_ session: NMSSHSession, keyboardInteractiveRequest request: String) -> String {
        guard let fileSystemProvider = fileSystemProvider else { return "" }
        return UnsafeTask {
            await fileSystemProvider.sftpGitKeyboardInteractiveHandler(request)
        }.get()
    }
}

extension SFTPGitServiceProvider: NMSSHChannelDelegate {
    func channel(_ channel: NMSSHChannel, didReadRawData data: Data) {
        queue.async {
            self.stdoutBuffer += String(decoding: data, as: UTF8.self)
            self.finishIfSentinelFound()
        }
    }

    func channel(_ channel: NMSSHChannel, didReadRawError data: Data) {
        queue.async {
            self.stderrBuffer += String(decoding: data, as: UTF8.self)
        }
    }
}

extension SFTPFileSystemProvider {
    var sftpGitHost: String? {
        guard session != nil else { return nil }
        return session.host
    }

    var sftpGitPort: Int? {
        guard session != nil else { return nil }
        return session.port.intValue
    }

    var sftpGitUsername: String? {
        guard session != nil else { return nil }
        return session.username
    }

    var sftpGitAuthentication: RemoteAuthenticationMode? {
        _terminalServiceProvider?.storedAuthentication
    }

    var sftpGitKeyboardInteractiveHandler: ((String) async -> String) {
        onRequestInteractiveKeyboard
    }
}
