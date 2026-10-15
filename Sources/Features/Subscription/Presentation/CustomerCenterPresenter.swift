import Combine
import Foundation

@MainActor
final class CustomerCenterPresenter: ObservableObject {
    static let shared = CustomerCenterPresenter()

    @Published var isPresented = false
    private(set) var restoredPlus = false

    func present() {
        restoredPlus = false
        isPresented = true
    }

    func restoreCompleted(hasPlus: Bool) {
        if hasPlus { restoredPlus = true }
    }
}
