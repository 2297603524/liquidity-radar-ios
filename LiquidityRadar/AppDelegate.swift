import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let win = UIWindow(frame: UIScreen.main.bounds)
        win.backgroundColor = UIColor(red: 6.0 / 255.0, green: 8.0 / 255.0, blue: 13.0 / 255.0, alpha: 1.0)
        win.rootViewController = WebViewController()
        win.makeKeyAndVisible()
        self.window = win
        return true
    }
}
