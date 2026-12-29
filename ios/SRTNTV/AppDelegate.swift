import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: scene)
        w.overrideUserInterfaceStyle = .dark
        w.tintColor = .accent
        w.rootViewController = WebViewController()
        w.makeKeyAndVisible()
        window = w
    }
}

extension UIColor {
    static let accent = UIColor(red: 0xC6 / 255, green: 1, blue: 0, alpha: 1)
    static let live = UIColor(red: 1, green: 0x2D / 255, blue: 0x55 / 255, alpha: 1)
    static let base = UIColor(red: 0x0A / 255, green: 0x0B / 255, blue: 0x10 / 255, alpha: 1)
}
