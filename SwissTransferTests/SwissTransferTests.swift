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
@preconcurrency import STCore
@testable import SwissTransferCoreUI
import XCTest

@MainActor
final class SwissTransferTests: XCTestCase {
    func testTransferWithoutValidityPeriodAllowsContinuing() {
        let viewModel = RootTransferViewModel()
        viewModel.transferType = .link

        XCTAssertNil(viewModel.validityPeriod)
        XCTAssertTrue(viewModel.isTransferConfigurationValid(isGuest: false))
    }

    func testNewTransferDoesNotReusePreviousValidityPeriod() {
        let previousTransfer = RootTransferViewModel()
        previousTransfer.validityPeriod = .thirty

        let newTransfer = RootTransferViewModel()
        newTransfer.transferType = .link

        XCTAssertNil(newTransfer.validityPeriod)
        XCTAssertTrue(newTransfer.isTransferConfigurationValid(isGuest: false))
    }

    func testGuestLinkTransferRequiresAuthorEmail() {
        let viewModel = RootTransferViewModel()
        viewModel.transferType = .link
        viewModel.authorEmail = ""

        XCTAssertFalse(viewModel.isTransferConfigurationValid(isGuest: true))

        viewModel.authorEmail = " guest@ik.me "
        XCTAssertTrue(viewModel.isTransferConfigurationValid(isGuest: true))
    }

    override func tearDown() async throws {
        let newTransferManager = NewTransferFileManager(shouldDoInitialClean: true)
        await NewTransferFileManager.cleanTmpDir(type: .all)
    }

    func testDestinationURL() {
        do {
            // GIVEN
            let newTransferManager = NewTransferFileManager()
            let fileName = "my-file.txt"
            let sourcePath = URL(string: "http://my-url.com/\(fileName)")!
            let expectedResult = try URL.tmpUploadDirectory().appendingPathComponent(fileName)

            // WHEN
            let result = try FileManager.destinationURLFor(source: sourcePath, to: URL.tmpUploadDirectory())

            // THEN
            XCTAssertEqual(result, expectedResult)
        } catch {
            XCTFail("Error creating destination URL")
        }
    }

    func testRenameDestinationURL() {
        do {
            // GIVEN
            let newTransferManager = NewTransferFileManager()
            let sourcePath = URL(string: "http://my-url.com/my-file.txt")!
            let tmpDirectory = try URL.tmpUploadDirectory()
            let expectedResult = tmpDirectory.appendingPathComponent("my-file(1).txt")
            let firstURL = tmpDirectory.appendingPathComponent("my-file.txt", conformingTo: .text)
            FileManager.default.createFile(atPath: firstURL.path(), contents: nil)

            // WHEN
            let result = try FileManager.destinationURLFor(source: sourcePath, to: URL.tmpUploadDirectory())

            // THEN
            XCTAssertEqual(result, expectedResult)
        } catch {
            XCTFail("Error creating destination URL")
        }
    }

    func testTmpDirectoryIsExcludedFromBackup() throws {
        let tmpRoot = try URL.appGroupTmpDirectory()
        let values = try tmpRoot.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertTrue(values.isExcludedFromBackup == true)
    }

    func testUnexpectedDeepLinkErrorIsUnknownFailure() {
        XCTAssertEqual(DeepLinkFailure(error: URLError(.notConnectedToInternet)), .unknown)
        XCTAssertEqual(DeepLinkFailure(error: NSError(domain: "test", code: 1)), .unknown)
    }

    func testRecognizedDeepLinkErrorsAreNotUnknownFailure() {
        let passwordError = STNFetchTransferException.PasswordNeededFetchTransferException(requestContextId: "test")
        let notFoundError = STNFetchTransferException.NotFoundFetchTransferException(requestContextId: "test")

        XCTAssertEqual(DeepLinkFailure(error: passwordError.asError()), .passwordNeeded)
        XCTAssertEqual(DeepLinkFailure(error: notFoundError.asError()), .expiredOrNotFound)
    }
}
