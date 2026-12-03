import AppKit
import XCTest
@testable import FMClipCore
@testable import FMObjectClip

/// The fix from the UI check of the archive: `@Environment(\.undoManager)` was nil when the window appeared, so the
/// model had no undo manager and Edit > Undo could not undo Delete, Move, Archive or Unarchive.
final class WindowUndoTests: XCTestCase {
    func testListKeyViewGivesTheModelTheUndoManagerOfTheWindow() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm-object-clip-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try HistoryStore(folder: folder)
        let model = AppModel(store: store, watch: false)
        XCTAssertNil(model.undoManager)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let view = ListKeyView()
        view.model = model
        window.contentView?.addSubview(view)
        let undo = try XCTUnwrap(window.undoManager)
        XCTAssertTrue(model.undoManager === undo)

        // The settings page removes the view from the window: the model keeps the undo manager.
        view.removeFromSuperview()
        XCTAssertTrue(model.undoManager === undo)
    }
}
