import CommonCrypto
import CryptoKit
import Foundation
import Security
import SQLite3

/// A temporary Netscape `cookies.txt` file created with `0600` permissions inside a `0700` directory.
/// Always call `cleanup()` immediately after the download subprocess exits.
nonisolated final class TemporaryCookieFile: Sendable {
    let fileURL: URL
    private let directoryURL: URL

    init(fileURL: URL, directoryURL: URL) {
        self.fileURL = fileURL
        self.directoryURL = directoryURL
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: directoryURL)
    }
}

/// Domain-scoped cookie export from Nous Browser's own Chromium profile (pure Swift, zero Keychain popups
/// on local-key profiles, never mutates or locks Chromium's live SQLite database).
nonisolated enum NousCookieExporter {
    private static let chromeEpochOffsetSeconds: Int64 = 11_644_473_600
    private static let v10Prefix = Data("v10".utf8)
    private static let macOSSalt = Data("saltysalt".utf8)
    private static let macOSIterations: UInt32 = 1003
    private static let macOSKeyLength = 16
    private static let aesIV = Data(repeating: 0x20, count: 16) // 16 ASCII spaces

    struct CookieRow: Equatable, Sendable {
        let hostKey: String
        let name: String
        let value: String
        let path: String
        let isSecure: Bool
        let expiresUnix: Int64
    }

    enum ExportError: Error, LocalizedError, Sendable {
        case profileUnavailable
        case passwordUnavailable
        case databaseOpenFailed
        case noMatchingCookies

        var errorDescription: String? {
            switch self {
            case .profileUnavailable: L10n.string("Nous Browser cookie storage was not found.")
            case .passwordUnavailable: L10n.string("Could not access Nous Browser cookie encryption key.")
            case .databaseOpenFailed: L10n.string("Could not read Nous Browser cookies.")
            case .noMatchingCookies: L10n.string("No signed-in session cookies were found for this site in Nous Browser.")
            }
        }
    }

    /// Exports decrypted cookies for the target site's domain family to a temporary `0600` Netscape file.
    static func exportForURL(_ target: CanonicalVideoURL) throws -> TemporaryCookieFile {
        guard let identity = ChromiumStorageIdentity.current() else {
            throw ExportError.profileUnavailable
        }
        let cookiesDB = identity.profile
            .appendingPathComponent("Default", isDirectory: true)
            .appendingPathComponent("Cookies")
        guard FileManager.default.fileExists(atPath: cookiesDB.path) else {
            throw ExportError.profileUnavailable
        }
        let password = try resolveSafeStoragePassword(identity: identity)
        let suffixes = target.platform.cookieDomainSuffixes(fallbackHost: target.host)
        guard !suffixes.isEmpty else { throw ExportError.noMatchingCookies }

        return try export(cookiesDatabaseURL: cookiesDB, safeStoragePassword: password, domainSuffixes: suffixes)
    }

    /// Testable entry point that reads a Chromium SQLite Cookies database snapshot and writes a Netscape file.
    static func export(
        cookiesDatabaseURL: URL,
        safeStoragePassword: String,
        domainSuffixes: [String],
        now: Date = Date()
    ) throws -> TemporaryCookieFile {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("nous-video-cookies-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        do {
            // Snapshot Cookies + WAL/SHM files so Chromium's live database is never locked.
            let dbCopy = stagingDir.appendingPathComponent("Cookies")
            try fm.copyItem(at: cookiesDatabaseURL, to: dbCopy)
            for suffix in ["-wal", "-shm"] {
                let sidecar = URL(fileURLWithPath: cookiesDatabaseURL.path + suffix)
                if fm.fileExists(atPath: sidecar.path) {
                    try? fm.copyItem(at: sidecar, to: URL(fileURLWithPath: dbCopy.path + suffix))
                }
            }

            let rows = try readCookies(
                from: dbCopy,
                password: safeStoragePassword,
                domainSuffixes: domainSuffixes,
                nowUnix: Int64(now.timeIntervalSince1970)
            )
            // Remove DB snapshot immediately so only the minimal domain-scoped cookies.txt remains during download.
            try? fm.removeItem(at: dbCopy)
            try? fm.removeItem(atPath: dbCopy.path + "-wal")
            try? fm.removeItem(atPath: dbCopy.path + "-shm")

            guard !rows.isEmpty else {
                throw ExportError.noMatchingCookies
            }

            let content = formatNetscapeFile(rows: rows)
            let outFile = stagingDir.appendingPathComponent("cookies.txt")
            let created = fm.createFile(atPath: outFile.path, contents: Data(content.utf8),
                                        attributes: [.posixPermissions: 0o600])
            guard created else { throw ExportError.databaseOpenFailed }
            return TemporaryCookieFile(fileURL: outFile, directoryURL: stagingDir)
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    private static func resolveSafeStoragePassword(identity: ChromiumStorageIdentity) throws -> String {
        if let localPassword = identity.safeStoragePassword {
            return localPassword
        }
        // Keychain-backed team-signed profile.
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: identity.keychainService,
            kSecAttrAccount: identity.keychainAccount,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let password = String(data: data, encoding: .utf8), !password.isEmpty else {
            throw ExportError.passwordUnavailable
        }
        return password
    }

    private static func readCookies(
        from databaseURL: URL,
        password: String,
        domainSuffixes: [String],
        nowUnix: Int64
    ) throws -> [CookieRow] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            throw ExportError.databaseOpenFailed
        }
        defer { sqlite3_close(db) }

        let metaVersion = readMetaVersion(db: db)
        let key = deriveKey(password: password)
        let normalizedSuffixes = domainSuffixes.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }

        let sql = """
            SELECT host_key, name, value, encrypted_value, path, is_secure, expires_utc
            FROM cookies
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ExportError.databaseOpenFailed
        }
        defer { sqlite3_finalize(stmt) }

        var results: [CookieRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let hostPtr = sqlite3_column_text(stmt, 0),
                  let namePtr = sqlite3_column_text(stmt, 1),
                  let pathPtr = sqlite3_column_text(stmt, 4) else { continue }

            let hostKey = String(cString: hostPtr)
            guard hostMatches(hostKey: hostKey, suffixes: normalizedSuffixes) else { continue }

            let name = String(cString: namePtr)
            let path = String(cString: pathPtr)
            let isSecure = sqlite3_column_int(stmt, 5) != 0
            let expiresUTC = sqlite3_column_int64(stmt, 6)
            let expiresUnix = chromeTimestampToUnix(expiresUTC)
            if expiresUnix > 0 && expiresUnix < nowUnix { continue }

            let plainValue = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            var resolvedValue = plainValue
            if resolvedValue.isEmpty,
               let blobPtr = sqlite3_column_blob(stmt, 3) {
                let blobLen = Int(sqlite3_column_bytes(stmt, 3))
                if blobLen > 0 {
                    let encrypted = Data(bytes: blobPtr, count: blobLen)
                    if let decrypted = decryptV10CookieValue(
                        encrypted: encrypted,
                        key: key,
                        hostKey: hostKey,
                        dbVersion: metaVersion
                    ) {
                        resolvedValue = decrypted
                    }
                }
            }

            guard !name.isEmpty, !resolvedValue.isEmpty,
                  !resolvedValue.contains("\n"), !resolvedValue.contains("\r"), !resolvedValue.contains("\t") else {
                continue
            }

            results.append(CookieRow(
                hostKey: hostKey,
                name: name,
                value: resolvedValue,
                path: path.isEmpty ? "/" : path,
                isSecure: isSecure,
                expiresUnix: expiresUnix
            ))
        }
        return results
    }

    private static func readMetaVersion(db: OpaquePointer) -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM meta WHERE key = 'version'", -1, &stmt, nil) == SQLITE_OK,
              let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else { return 0 }
        return Int(String(cString: ptr)) ?? 0
    }

    static func hostMatches(hostKey: String, suffixes: [String]) -> Bool {
        let cleaned = hostKey.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return suffixes.contains { suffix in
            cleaned == suffix || cleaned.hasSuffix("." + suffix)
        }
    }

    static func chromeTimestampToUnix(_ expiresUTC: Int64) -> Int64 {
        guard expiresUTC > 0 else { return 0 }
        let seconds = expiresUTC / 1_000_000
        guard seconds > chromeEpochOffsetSeconds else { return 0 }
        return seconds - chromeEpochOffsetSeconds
    }

    static func deriveKey(password: String) -> Data {
        let passwordData = Data(password.utf8)
        var derived = Data(count: macOSKeyLength)
        let status = derived.withUnsafeMutableBytes { derivedBuf in
            macOSSalt.withUnsafeBytes { saltBuf in
                passwordData.withUnsafeBytes { passBuf in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passBuf.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltBuf.bindMemory(to: UInt8.self).baseAddress,
                        macOSSalt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        macOSIterations,
                        derivedBuf.bindMemory(to: UInt8.self).baseAddress,
                        macOSKeyLength
                    )
                }
            }
        }
        return status == kCCSuccess ? derived : Data()
    }

    /// Decrypts a macOS Chromium `v10` encrypted cookie blob.
    /// For DB schema version >= 24 (Chromium 130+), validates and strips the 32-byte `SHA256(host_key)` prefix.
    static func decryptV10CookieValue(
        encrypted: Data,
        key: Data,
        hostKey: String,
        dbVersion: Int
    ) -> String? {
        guard key.count == macOSKeyLength,
              encrypted.count > v10Prefix.count,
              encrypted.prefix(v10Prefix.count) == v10Prefix else {
            return nil
        }
        let ciphertext = encrypted.dropFirst(v10Prefix.count)
        guard !ciphertext.isEmpty, ciphertext.count % kCCBlockSizeAES128 == 0 else { return nil }

        var output = Data(count: ciphertext.count + kCCBlockSizeAES128)
        var outLength: size_t = 0

        let status = output.withUnsafeMutableBytes { outBuf in
            ciphertext.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    aesIV.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress,
                            key.count,
                            ivBuf.baseAddress,
                            inBuf.baseAddress,
                            ciphertext.count,
                            outBuf.baseAddress,
                            outBuf.count,
                            &outLength
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var plaintext = output.prefix(outLength)

        if dbVersion >= 24, plaintext.count >= 32 {
            let expectedHash = Data(SHA256.hash(data: Data(hostKey.utf8)))
            if plaintext.prefix(32) == expectedHash {
                plaintext = plaintext.dropFirst(32)
            }
        }
        return String(data: plaintext, encoding: .utf8)
    }

    /// Test helper: encrypts a cookie value in macOS Chromium `v10` format (for unit test round-tripping).
    static func encryptV10CookieValue(
        plaintextValue: String,
        key: Data,
        hostKey: String,
        dbVersion: Int
    ) -> Data? {
        guard key.count == macOSKeyLength else { return nil }
        var payload = Data()
        if dbVersion >= 24 {
            payload.append(contentsOf: SHA256.hash(data: Data(hostKey.utf8)))
        }
        payload.append(Data(plaintextValue.utf8))

        var output = Data(count: payload.count + kCCBlockSizeAES128)
        var outLength: size_t = 0

        let status = output.withUnsafeMutableBytes { outBuf in
            payload.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    aesIV.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress,
                            key.count,
                            ivBuf.baseAddress,
                            inBuf.baseAddress,
                            payload.count,
                            outBuf.baseAddress,
                            outBuf.count,
                            &outLength
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var blob = v10Prefix
        blob.append(output.prefix(outLength))
        return blob
    }

    static func formatNetscapeFile(rows: [CookieRow]) -> String {
        var lines: [String] = [
            "# Netscape HTTP Cookie File",
            "# Generated temporarily by Nous Browser for media download"
        ]
        lines.reserveCapacity(rows.count + 2)
        for row in rows {
            let includeSubdomains = row.hostKey.hasPrefix(".") ? "TRUE" : "FALSE"
            let secure = row.isSecure ? "TRUE" : "FALSE"
            lines.append("\(row.hostKey)\t\(includeSubdomains)\t\(row.path)\t\(secure)\t\(row.expiresUnix)\t\(row.name)\t\(row.value)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
