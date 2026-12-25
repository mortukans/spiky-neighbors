import UIKit

/// The view controller now on top. Ad and consent SDKs need one to present from.
@MainActor
enum TopViewController {
    /// Something (an ad, Google's form) is open over the game.
    static var isGameCovered: Bool {
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
            .contains { $0.rootViewController?.presentedViewController != nil }
    }

    static func find() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed {
            top = next
        }
        return top
    }
}
