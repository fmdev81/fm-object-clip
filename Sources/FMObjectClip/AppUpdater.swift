import AppKit
import Combine
import Sparkle

/// App updates with Sparkle. Sparkle reads the feed (`SUFeedURL` in Info.plist) at the launch and once a day,
/// and checks the EdDSA signature of the zip with `SUPublicEDKey` before it installs anything.
///
/// - fm-object-clip > Check for Updates… starts a check and shows each step in Sparkle's window.
/// - A background check that finds an update shows Sparkle's window when the app was just launched. At other times
///   the window stays closed and an "Update" button shows in the toolbar (a gentle reminder). Click it to open the
///   window. Only a click on Install Update downloads the update, and Install and Relaunch restarts the app.
/// - Settings > General shows the version, the state of the updates, and the automatic-check setting.
///
/// The updater is off in a build with no app bundle (`swift run`) and in a bundle with no feed or no key.
@MainActor
final class AppUpdater: NSObject, ObservableObject {
    /// The version of a found update that is not installed, for the toolbar button and the settings page.
    @Published private(set) var available: String?
    /// False while a check or an update is in progress: the menu item is then disabled.
    @Published private(set) var canCheck = false
    /// Why this copy of the app cannot update itself, in one line. Nil when it can.
    let off: String?

    private var controller: SPUStandardUpdaterController?

    override init() {
        off = Self.offReason(bundle: .main)
        super.init()
        guard off == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        controller.startUpdater()
    }

    /// The running version, from Info.plist.
    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// fm-object-clip > Check for Updates…, the toolbar button and the settings page. Sparkle's window shows each
    /// step, and brings a found update back to the front.
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// Settings > General > Check for updates automatically. Sparkle keeps the value in the app's user defaults.
    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set {
            objectWillChange.send()
            controller?.updater.automaticallyChecksForUpdates = newValue
        }
    }

    /// The date of the last check, for the settings page.
    var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }

    /// Nil when the bundle can update itself. Apart from the running app, so that tests reach it.
    nonisolated static func offReason(bundle: Bundle) -> String? {
        guard bundle.bundleURL.pathExtension == "app" else {
            return "A build with no app bundle (swift run) does not update itself."
        }
        let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        if feed.isEmpty || key.isEmpty { return "This build has no update feed or no update key." }
        return nil
    }
}

// Sparkle calls its delegates on the main thread, but its delegate protocols are not marked @MainActor:
// the methods are nonisolated, and they set the published state on the main actor.
extension AppUpdater: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        setAvailable(item.displayVersionString)
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        setAvailable(nil)
    }

    nonisolated private func setAvailable(_ version: String?) {
        Task { @MainActor [weak self] in self?.available = version }
    }
}

extension AppUpdater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Sparkle shows the window only when it proposes immediate focus (the app was just launched, or the Mac was
    /// idle). At other times the toolbar button is the reminder, so the window does not open over your work.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        setAvailable(update.displayVersionString)
    }

    /// Later, Skip This Version or an error ends the session: the toolbar button goes away.
    /// A new check (the menu, the settings page, or the next daily check) finds the update again.
    nonisolated func standardUserDriverWillFinishUpdateSession() {
        setAvailable(nil)
    }
}
