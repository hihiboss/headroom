import AppKit
import Combine
import Sparkle

@MainActor
final class Updates: NSObject, ObservableObject, @preconcurrency SPUStandardUserDriverDelegate {
    static let shared = Updates()
    private var controller: SPUStandardUpdaterController?
    @Published private(set) var canCheck = false
    @Published private(set) var automaticChecks = false
    @Published private(set) var automaticInstall = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var availableVersion: String?
    @Published private(set) var problem: String?

    func start() {
        guard controller == nil else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") is String,
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") is String else {
            problem = "수동 설치용 버전입니다. 새 버전은 배포 링크에서 받아 교체하세요."
            return
        }
        let driver = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
        let updater = driver.updater
        do {
            try updater.start()
        } catch {
            problem = "업데이트를 시작할 수 없습니다. 설치 위치와 배포 설정을 확인하세요."
            return
        }
        controller = driver
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticChecks)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticInstall)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
    }

    func setAutomaticChecks(_ value: Bool) {
        controller?.updater.automaticallyChecksForUpdates = value
    }

    func setAutomaticInstall(_ value: Bool) {
        controller?.updater.automaticallyDownloadsUpdates = value
    }

    func check() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }

    // Let a scheduled update wait in the menu instead of stealing focus.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                             andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
        availableVersion = handleShowingUpdate ? nil : update.displayVersionString
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }
}
