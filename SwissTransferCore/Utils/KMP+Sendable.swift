/*
 Infomaniak SwissTransfer - iOS App
 Copyright (C) 2024 Infomaniak Network SA

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

import Foundation
import STCore

// The following objects should be Sendable as discussed with the KMP team.
extension TransferUi: @retroactive @unchecked Sendable {}
extension FileUi: @retroactive @unchecked Sendable {}

extension TransferManager: @retroactive @unchecked Sendable {}
extension SharedApiUrlCreator: @retroactive @unchecked Sendable {}
extension STCore.AccountManager: @retroactive @unchecked Sendable {}
extension STNChunkEtag: @retroactive @unchecked Sendable {}
extension UploadSessionRequest: @retroactive @unchecked Sendable {}

@frozen public struct SendableUploadSession {
    public let uuid: String
    public let authorEmail: String
    public let files: [SendableUploadFileSession]
    public let organizationAccountId: Int64?

    enum DomainError: Error {
        case noLocalPathMatchingRemotePath(localPath: String, remotePath: String)
    }

    /// - Parameter localFilePathsByRemotePath: Local file paths keyed by the remote path sent when creating the transfer
    init(transfer: STNTransferApi,
         authorEmail: String,
         organizationAccountId: Int64?,
         localFilePathsByRemotePath: [String: [String]]) throws {
        uuid = transfer.id
        self.authorEmail = authorEmail
        self.organizationAccountId = organizationAccountId

        var remainingLocalPaths = localFilePathsByRemotePath
        files = try transfer.files.map { remoteFile in
            let remotePath = remoteFile.path
            guard let localPath = Self.popLocalPath(matching: remotePath, in: &remainingLocalPaths) else {
                throw DomainError.noLocalPathMatchingRemotePath(
                    localPath: remainingLocalPaths.values.joined().joined(separator: ", "),
                    remotePath: remotePath
                )
            }
            return SendableUploadFileSession(transferFile: remoteFile, localPath: localPath)
        }
    }

    private static func popLocalPath(matching remotePath: String,
                                     in localPathsByRemotePath: inout [String: [String]]) -> String? {
        if let localPath = localPathsByRemotePath[remotePath]?.popLast() {
            return localPath
        }

        // Fallback in case the backend normalized the path: match whole path components only
        let normalizedRemotePath = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        for (key, localPaths) in localPathsByRemotePath {
            guard let index = localPaths.firstIndex(where: { $0.hasSuffix("/\(normalizedRemotePath)") }) else { continue }
            return localPathsByRemotePath[key]?.remove(at: index)
        }
        return nil
    }
}

@frozen public struct SendableUploadFileSession {
    public let localPath: String
    public let remoteUploadFile: SendableRemoteUploadFile?
    public let size: Int64

    init(transferFile: STNFileApi, localPath: String) {
        self.localPath = localPath
        size = transferFile.size

        remoteUploadFile = SendableRemoteUploadFile(uuid: transferFile.id)
    }
}

@frozen public struct SendableRemoteUploadFile {
    public let uuid: String
}
