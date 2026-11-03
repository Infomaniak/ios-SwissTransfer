/*
 Infomaniak SwissTransfer - iOS App
 Copyright (C) 2026 Infomaniak Network SA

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

import Combine
import Foundation
import InfomaniakChunking
import InfomaniakConcurrency
import InfomaniakCore
import InfomaniakDI
import OSLog
import Sentry
import STCore
import STNetwork

public actor TransferManagerWorkerV2: TransferManagerWorker {
    private static let maxParallelUploads = 4
    private static let maxPresignedUrlsPerBatch = 10

    private let appStateObserver = AppStateObserver()
    let uploadSession: SendableUploadSession
    let uploadBackendRouter: UploadBackendRouter
    private weak var delegate: TransferManagerWorkerDelegate?

    private var uploadingFiles = [WorkerFileV2]()
    var uploadedFiles = [WorkerFileV2]()

    private var doneUploading: Bool {
        uploadingFiles.count == uploadedFiles.count
    }

    private var uploadingChunks = [WorkerChunkInFileV2]()
    private var uploadedChunks = [WorkerChunkInFileV2]()

    private var chunkProgress = [WorkerChunkV2: UploadTaskProgressTracker]()
    private var fileProgress = [String: UploadTaskProgressTracker]()

    private var suspendedUploads = false

    private var uploadTask: Task<Void, Never>?
    private var activeUploadRunID: UUID?
    private var finalizationTask: Task<Void, Never>?

    let rangeProviderConfig = RangeProvider.Config(
        chunkMinSize: 50 * 1024 * 1024,
        chunkMaxSizeClient: 50 * 1024 * 1024,
        chunkMaxSizeServer: 50 * 1024 * 1024,
        optimalChunkCount: 200,
        maxTotalChunks: 10000,
        minTotalChunks: 1
    )

    let overallProgress: Progress
    let uploadURLSession: URLSession = .sharedSwissTransfer

    public init(overallProgress: Progress,
                uploadSession: SendableUploadSession,
                uploadBackendRouter: UploadBackendRouter,
                delegate: TransferManagerWorkerDelegate) {
        self.overallProgress = overallProgress
        self.uploadSession = uploadSession
        self.uploadBackendRouter = uploadBackendRouter
        self.delegate = delegate
        appStateObserver.delegate = self
    }

    deinit {
        uploadTask?.cancel()
        finalizationTask?.cancel()
        uploadingChunks.compactMap(\.task).forEach { $0.cancel() }
    }

    public func uploadFiles(for uploadSession: SendableUploadSession,
                            remoteUploadFiles: [SendableRemoteUploadFile],
                            useExpiringActivity: Bool) async throws {
        try await remoteUploadFiles.enumerated()
            .map { (uploadSession.files[$0.offset], $0.element) }
            .asyncForEach { localFile, remoteUploadFile in
                try await self.buildAllUploadTasks(forFileAtPath: localFile.localPath,
                                                   remoteUploadFileUUID: remoteUploadFile.uuid,
                                                   uploadUUID: uploadSession.uuid)
            }

        await uploadAllFiles(useExpiringActivity: useExpiringActivity)
    }

    public func suspendAllTasks() {
        suspendedUploads = true
        activeUploadRunID = nil

        uploadTask?.cancel()
        uploadTask = nil

        uploadingChunks.compactMap(\.task).forEach { $0.cancel() }
        uploadingChunks.removeAll()
    }

    private func buildAllUploadTasks(forFileAtPath path: String, remoteUploadFileUUID: String, uploadUUID: String) async throws {
        let fileURL = URL(filePath: path)
        let rangeProvider = RangeProvider(fileURL: fileURL, config: rangeProviderConfig)

        let ranges = try rangeProvider.allRanges
        let indexedRanges = ranges.enumerated().map { ($0, $1) }
        guard indexedRanges.count > 1 else {
            let uploadingFile = WorkerFileV2(fileURL: fileURL,
                                             uploadUUID: uploadUUID,
                                             remoteUploadFileUUID: remoteUploadFileUUID,
                                             uploadChunks: [])
            uploadingFiles.append(uploadingFile)
            return
        }
        let chunks = indexedRanges.map { index, range in
            let uploadingChunk = WorkerChunkV2(fileURL: fileURL,
                                               remoteUploadFileUUID: remoteUploadFileUUID,
                                               uploadUUID: uploadUUID,
                                               range: range,
                                               index: index + 1)
            return uploadingChunk
        }

        let uploadingFile = WorkerFileV2(fileURL: fileURL,
                                         uploadUUID: uploadUUID,
                                         remoteUploadFileUUID: remoteUploadFileUUID,
                                         uploadChunks: chunks)
        uploadingFiles.append(uploadingFile)
    }

    private func uploadAllFiles(useExpiringActivity: Bool = false) async {
        guard activeUploadRunID == nil else { return }

        let runID = UUID()
        activeUploadRunID = runID

        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await performUploadAllFiles(runID: runID, useExpiringActivity: useExpiringActivity)
        }

        uploadTask = task
        await task.value

        if activeUploadRunID == runID {
            activeUploadRunID = nil
            uploadTask = nil
        }
    }

    private func performUploadAllFiles(runID: UUID, useExpiringActivity: Bool) async {
        let expiringActivity: ExpiringActivity? = useExpiringActivity
            ? ExpiringActivity(id: "upload-\(UUID().uuidString)", delegate: self)
            : nil
        do {
            expiringActivity?.start()
            defer { expiringActivity?.endAll() }

            try checkUploadRunIsActive(runID)

            let allFiles = uploadingFiles.filter { !uploadedFiles.contains($0) }

            let chunkedFiles = allFiles.filter { !$0.uploadChunks.isEmpty }
            let directFiles = allFiles.filter { $0.uploadChunks.isEmpty }

            try await uploadFiles(forFiles: directFiles, runID: runID)

            try await chunkedFiles.asyncForEach { uploadFile in
                try await self.uploadAllChunks(forFile: uploadFile, runID: runID)
            }

            try checkUploadRunIsActive(runID)

            await finalizeTransferIfNeeded()
        } catch is CancellationError {
            // Suspension or superseded upload run.
        } catch let error as URLError where error.code == .cancelled {
            // silent catching, uploads are suspending
        } catch {
            guard activeUploadRunID == runID, !Task.isCancelled else {
                return
            }

            await delegate?.uploadDidComplete(result: .failure(error as NSError))
        }
    }

    private func finalizeTransferIfNeeded() async {
        if let existing = finalizationTask {
            await existing.value
            return
        }

        let task = Task { [weak self] in
            guard let self else { return }
            await finalizeTransfer()
        }
        finalizationTask = task
        await task.value
    }

    private func finalizeTransfer() async {
        do {
            let linkId = try await uploadBackendRouter.finishUploadSession(
                uuid: uploadSession.uuid,
                organizationAccountId: uploadSession.organizationAccountId
            )
            await delegate?.uploadDidComplete(result: .success(TransferCompletedResult(
                transferUUID: uploadSession.uuid,
                transferLinkId: linkId
            )))
        } catch is CancellationError {
            // Worker deallocated, no one left to notify.
        } catch let error as URLError where error.code == .cancelled {
            // Worker deallocated, no one left to notify.
        } catch {
            await delegate?.uploadDidComplete(result: .failure(error as NSError))
        }
    }

    private func retryRemainingFiles() async throws {
        guard suspendedUploads, !doneUploading else {
            return
        }

        uploadingChunks.removeAll()
        guard !doneUploading else {
            suspendedUploads = false
            await finalizeTransferIfNeeded()
            return
        }

        suspendedUploads = false
        await uploadAllFiles()
    }

    private func setStartUploading(chunk: WorkerChunkV2, inFile file: WorkerFileV2, task: Task<STNChunkEtag, Error>) {
        uploadingChunks.append(WorkerChunkInFileV2(file: file, chunk: chunk, task: task))
    }

    private func setDoneUploading(chunk: WorkerChunkV2, inFile file: WorkerFileV2) {
        let chunkInFile = WorkerChunkInFileV2(file: file, chunk: chunk)
        uploadedChunks.append(chunkInFile)
        uploadingChunks.removeAll { chunkInFile in
            chunkInFile.chunk == chunk
        }
    }

    private func uploadAllChunks(forFile uploadFile: WorkerFileV2, runID: UUID) async throws {
        let uploadedChunksInFile = uploadedChunks.filter { chunkInFile in
            chunkInFile.file == uploadFile
        }.map(\.chunk)

        let chunksToUpload = uploadFile.uploadChunks.filter { !uploadedChunksInFile.contains($0) }

        var uploadedChunkEtags = [STNChunkEtag]()

        for batch in chunksToUpload.batched(ofCount: Self.maxPresignedUrlsPerBatch) {
            let batchEtags = try await uploadChunkBatch(batch, forFile: uploadFile, runID: runID)
            uploadedChunkEtags.append(contentsOf: batchEtags)
        }

        try checkUploadRunIsActive(runID)

        try await uploadBackendRouter.swissTransferManager.uploadV2Manager.finalizeFileUploadedInChunks(
            transferId: uploadSession.uuid,
            fileId: uploadFile.remoteUploadFileUUID,
            etags: uploadedChunkEtags.sorted { $0.chunkIndex < $1.chunkIndex }
        )

        try checkUploadRunIsActive(runID)
        uploadedFiles.append(uploadFile)
    }

    private func uploadChunkBatch(
        _ chunks: [WorkerChunkV2],
        forFile uploadFile: WorkerFileV2,
        runID: UUID
    ) async throws -> [STNChunkEtag] {
        let urlRequests = chunks.map { chunk in
            STNBatchPresignedUrlRequest(
                file: uploadFile.remoteUploadFileUUID,
                chunk: KotlinInt(int: Int32(chunk.index))
            )
        }

        try checkUploadRunIsActive(runID)

        let uploadURLs = try await uploadBackendRouter.swissTransferManager.uploadV2Manager.getBatchPresignedUploadUrls(
            transferId: uploadSession.uuid,
            uploadUrlRequests: urlRequests
        )

        try checkUploadRunIsActive(runID)

        let uploadURLByChunkIndex: [Int: String] = Dictionary(
            uniqueKeysWithValues: uploadURLs.compactMap { response in
                guard let chunkIndex = response.chunk else {
                    return nil
                }

                return (Int(chunkIndex.intValue), response.url)
            }
        )

        return try await chunks.concurrentMap(customConcurrency: Self.maxParallelUploads) { [weak self] chunk in
            guard let self else {
                throw TransferManagerWorkerError.invalidChunk
            }

            guard let presignedURL = uploadURLByChunkIndex[chunk.index] else {
                throw TransferManagerWorkerError.missingPresignedURL(
                    fileId: uploadFile.remoteUploadFileUUID
                )
            }

            return try await trackAndPerformUploadTask(
                withChunk: chunk,
                inFile: uploadFile,
                presignedURL: presignedURL,
                runID: runID
            )
        }
    }

    private func trackAndPerformUploadTask(withChunk chunk: WorkerChunkV2,
                                           inFile uploadFile: WorkerFileV2,
                                           presignedURL: String,
                                           runID: UUID) async throws -> STNChunkEtag {
        try checkUploadRunIsActive(runID)

        let task = getTask(withChunk: chunk, presignedURL: presignedURL)
        setStartUploading(chunk: chunk, inFile: uploadFile, task: task)

        let chunkEtag = try await task.value

        try checkUploadRunIsActive(runID)
        setDoneUploading(chunk: chunk, inFile: uploadFile)

        return chunkEtag
    }

    private func getTask(withChunk chunk: WorkerChunkV2, presignedURL: String) -> Task<STNChunkEtag, Error> {
        let progressTracker = getProgressTracker(withChunk: chunk)
        return Task { [weak self] in
            guard let self else {
                throw TransferManagerWorkerError.invalidChunk
            }

            try Task.checkCancellation()

            guard let chunkReader = ChunkReader(fileURL: chunk.fileURL) else {
                throw TransferManagerWorkerError.invalidURL(rawURL: chunk.fileURL.path)
            }

            guard let chunkData = try chunkReader.readChunk(range: chunk.range) else {
                throw TransferManagerWorkerError.invalidChunk
            }

            return try await uploadChunk(chunkData: chunkData,
                                         chunk: chunk,
                                         presignedURL: presignedURL,
                                         progressTracker: progressTracker)
        }
    }

    private func getProgressTracker(withChunk chunk: WorkerChunkV2) -> UploadTaskProgressTracker {
        guard let progress = chunkProgress[chunk] else {
            let chunkSize = chunk.range.count
            let progress = UploadTaskProgressTracker(totalBytesExpectedToSend: chunkSize)
            overallProgress.addChild(progress.taskProgress, withPendingUnitCount: Int64(chunkSize))
            chunkProgress[chunk] = progress
            return progress
        }

        return progress
    }

    func getProgressTracker(forFile uploadFile: WorkerFileV2, fileSize: Int) -> UploadTaskProgressTracker {
        guard let progress = fileProgress[uploadFile.remoteUploadFileUUID] else {
            let progress = UploadTaskProgressTracker(totalBytesExpectedToSend: fileSize)
            overallProgress.addChild(progress.taskProgress, withPendingUnitCount: Int64(fileSize))
            fileProgress[uploadFile.remoteUploadFileUUID] = progress
            return progress
        }

        progress.taskProgress.completedUnitCount = 0
        return progress
    }

    func checkUploadRunIsActive(_ runID: UUID) throws {
        try Task.checkCancellation()

        guard activeUploadRunID == runID else {
            throw CancellationError()
        }
    }
}

extension TransferManagerWorkerV2: @preconcurrency ExpiringActivityDelegate {
    public func backgroundActivityExpiring() {
        suspendAllTasks()
    }
}

extension TransferManagerWorkerV2: AppStateObserverDelegate {
    public nonisolated func appDidBecomeActive() {
        Task {
            try await retryRemainingFiles()
        }
    }
}
