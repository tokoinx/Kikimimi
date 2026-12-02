import XCTest
@testable import KikimimiCore

/// 結果をゴミ箱に入れる時に、何が消えて何が残るか (確認の画面と、実際に消す物の決め方)
final class DeletionPlanTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/Users/me/Library/Application Support/Kikimimi/Library/1234", isDirectory: true)
    private let recordings = URL(fileURLWithPath: "/Users/me/Library/Application Support/Kikimimi/Recordings", isDirectory: true)
    private let recordingPath = "/Users/me/Library/Application Support/Kikimimi/Recordings/録音-1.wav"
    private let importedPath = "/Users/me/Music/talk.m4a"

    private func plan(saved: Bool = true, recording: Bool = false, path: String?, shared: Bool = false,
                      working: Bool = false) -> DeletionPlan {
        DeletionPlan.make(isSaved: saved, libraryFolder: folder, isRecording: recording, sourcePath: path,
                          recordingsDirectory: recordings, audioUsedByOtherJobs: shared, isWorking: working)
    }

    func testSavedImportedFileTrashesOnlyTheFolder() {
        let p = plan(path: importedPath)
        XCTAssertEqual(p.libraryFolder, folder)
        XCTAssertNil(p.recording)
        XCTAssertEqual(p.keptAudio?.path, importedPath)
        XCTAssertEqual(p.keptAudioReason, .original)
        XCTAssertFalse(p.isEmpty)
        XCTAssertFalse(p.stopsWork)
    }

    func testSavedRecordingTrashesFolderAndRecording() {
        let p = plan(recording: true, path: recordingPath)
        XCTAssertEqual(p.libraryFolder, folder)
        XCTAssertEqual(p.recording?.path, recordingPath)
        XCTAssertNil(p.keptAudio)
        XCTAssertNil(p.keptAudioReason)
    }

    /// 録音の印を失った結果 (録音を「やり直す」と印が写らなかった古い結果) でも、録音のフォルダの中の音声は録音として扱う
    func testFileInTheRecordingsFolderIsARecordingEvenWithoutTheMark() {
        let p = plan(recording: false, path: recordingPath)
        XCTAssertEqual(p.libraryFolder, folder)
        XCTAssertEqual(p.recording?.path, recordingPath)
        XCTAssertNil(p.keptAudio)
        XCTAssertNil(p.keptAudioReason)
        // ほかの結果も使っていれば残す (録音として)
        let shared = plan(recording: false, path: recordingPath, shared: true)
        XCTAssertNil(shared.recording)
        XCTAssertEqual(shared.keptAudioReason, .sharedRecording)
        // 保存していなければ消さない
        XCTAssertEqual(plan(saved: false, recording: false, path: recordingPath).keptAudioReason, .notSaved)
        // 録音のフォルダの外の、開いたファイルは今までどおり元のファイル
        XCTAssertEqual(plan(recording: false, path: importedPath).keptAudioReason, .original)
    }

    func testRecordingUsedByAnotherJobIsKept() {
        let p = plan(recording: true, path: recordingPath, shared: true)
        XCTAssertEqual(p.libraryFolder, folder)
        XCTAssertNil(p.recording)
        XCTAssertEqual(p.keptAudio?.path, recordingPath)
        XCTAssertEqual(p.keptAudioReason, .sharedRecording)
    }

    func testRecordingOutsideTheAppFolderIsKept() {
        let path = "/Users/me/Desktop/録音-1.wav"
        let p = plan(recording: true, path: path)
        XCTAssertNil(p.recording)
        XCTAssertEqual(p.keptAudio?.path, path)
        XCTAssertEqual(p.keptAudioReason, .recordingOutsideAppFolder)
    }

    func testFolderThatOnlySharesThePrefixIsOutside() {
        let path = "/Users/me/Library/Application Support/Kikimimi/Recordings2/録音-1.wav"
        let p = plan(recording: true, path: path)
        XCTAssertNil(p.recording)
        XCTAssertEqual(p.keptAudioReason, .recordingOutsideAppFolder)
        // 録音フォルダそのもの (末尾の / の無いパス) も、中のファイルではない
        XCTAssertNil(DeletionPlan.recordingInAppFolder(recordings.path, recordingsDirectory: recordings))
    }

    func testPathIsStandardizedBeforeTheCheck() {
        // 「..」で録音フォルダの外へ出るパスは、外と見なす。中へ戻るパスは、中と見なす
        let escaping = recordings.path + "/../Library/1234/document.json"
        XCTAssertNil(DeletionPlan.recordingInAppFolder(escaping, recordingsDirectory: recordings))
        let inside = recordings.path + "/sub/../録音-1.wav"
        XCTAssertEqual(DeletionPlan.recordingInAppFolder(inside, recordingsDirectory: recordings)?.path, recordingPath)
    }

    func testUnsavedResultTrashesNothing() {
        let imported = plan(saved: false, path: importedPath, working: true)
        XCTAssertTrue(imported.isEmpty)
        XCTAssertNil(imported.libraryFolder)
        XCTAssertEqual(imported.keptAudioReason, .original)
        XCTAssertTrue(imported.stopsWork)

        let recorded = plan(saved: false, recording: true, path: recordingPath)
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertNil(recorded.recording)
        XCTAssertEqual(recorded.keptAudio?.path, recordingPath)
        XCTAssertEqual(recorded.keptAudioReason, .notSaved)
    }

    func testNoLibraryFolderMeansNotSaved() {
        let p = DeletionPlan.make(isSaved: true, libraryFolder: nil, isRecording: true, sourcePath: recordingPath,
                                  recordingsDirectory: recordings, audioUsedByOtherJobs: false, isWorking: false)
        XCTAssertTrue(p.isEmpty)
        XCTAssertEqual(p.keptAudioReason, .notSaved)
    }

    func testNoSourcePath() {
        let saved = plan(recording: true, path: nil)
        XCTAssertEqual(saved.libraryFolder, folder)
        XCTAssertNil(saved.recording)
        XCTAssertNil(saved.keptAudio)
        XCTAssertNil(saved.keptAudioReason)
        XCTAssertFalse(saved.isEmpty)

        let unsaved = plan(saved: false, path: nil)
        XCTAssertTrue(unsaved.isEmpty)
        XCTAssertNil(unsaved.keptAudio)
    }

    private struct TrashFailed: Error {}

    /// ゴミ箱に入れられた時: フォルダ、その次に録音の順に入れる
    func testCarryOutTrashesTheFolderThenTheRecording() {
        let p = plan(recording: true, path: recordingPath)
        var trashed: [URL] = []
        let outcome = p.carryOut { trashed.append($0) }
        XCTAssertEqual(outcome, .trashed(recordingLeft: nil))
        XCTAssertEqual(trashed.map { $0.path }, [folder.path, recordingPath])
    }

    /// フォルダをゴミ箱に入れられない時: 消さずに残し (結果は一覧に戻す)、録音にも触れない
    func testCarryOutKeepsEverythingWhenTheFolderCannotBeTrashed() {
        let p = plan(recording: true, path: recordingPath)
        var tried: [URL] = []
        let outcome = p.carryOut { url in
            tried.append(url)
            throw TrashFailed()
        }
        XCTAssertEqual(outcome, .keptBecauseTrashFailed(folder: folder))
        XCTAssertEqual(tried.map { $0.path }, [folder.path])
    }

    /// フォルダは入れられたが、録音を入れられない時: 録音は消さずに残す (その場所を返す)
    func testCarryOutLeavesTheRecordingWhenOnlyItCannotBeTrashed() {
        let p = plan(recording: true, path: recordingPath)
        let outcome = p.carryOut { url in
            if url.path == recordingPath { throw TrashFailed() }
        }
        XCTAssertEqual(outcome, .trashed(recordingLeft: URL(fileURLWithPath: recordingPath)))
    }

    /// 開いたファイルの結果: 元のファイルには触れず、フォルダだけを入れる
    func testCarryOutNeverTouchesTheOriginalFile() {
        let p = plan(path: importedPath)
        var trashed: [URL] = []
        XCTAssertEqual(p.carryOut { trashed.append($0) }, .trashed(recordingLeft: nil))
        XCTAssertEqual(trashed, [folder])
    }
}
