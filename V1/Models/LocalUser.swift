import Foundation

/// v1 is single-user, but user identity stays a concept in the model so walls
/// and routes already carry an ownerId when multi-user sync arrives (DESIGN 2.5).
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
