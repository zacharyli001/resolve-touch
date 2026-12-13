import Combine
import Foundation
import ResolveTouchCore

@MainActor
final class SettingsModel: ObservableObject {
    @Published private(set) var settings: AppSettings

    let store: SettingsStore
    private var saveWorkItem: DispatchWorkItem?
    var onChange: ((AppSettings) -> Void)?

    init(store: SettingsStore) {
        self.store = store
        self.settings = store.load()
    }

    func update(_ block: (inout AppSettings) -> Void) {
        var next = settings
        block(&next)
        next.sanitize()
        guard next != settings else { return }
        settings = next
        scheduleSave()
        onChange?(next)
    }

    func replace(with next: AppSettings) {
        var value = next
        value.sanitize()
        guard value != settings else { return }
        settings = value
        scheduleSave()
        onChange?(value)
    }

    func resetToDefaults() {
        var value = AppSettings()
        value.editRegion = settings.editRegion
        value.cutRegion = settings.cutRegion
        value.fairlightRegion = settings.fairlightRegion
        replace(with: value)
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            try? self.store.save(self.settings)
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func saveNow() {
        saveWorkItem?.cancel()
        try? store.save(settings)
    }
}
