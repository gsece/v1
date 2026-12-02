import Foundation

/// The app is single-user for now, but walls and routes already carry an
/// ownerId so multi-user sync can be added later (decision D10).
enum LocalUser {
    private static let idKey = "v1.localUserId"
    private static let setterKey = "v1.defaultSetter"

    static let id: UUID = {
        if let stored = UserDefaults.standard.string(forKey: idKey),
           let uuid = UUID(uuidString: stored) {
            return uuid
        }
        let uuid = UUID()
        UserDefaults.standard.set(uuid.uuidString, forKey: idKey)
        return uuid
    }()

    static var defaultSetterName: String {
        get { UserDefaults.standard.string(forKey: setterKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: setterKey) }
    }
}
