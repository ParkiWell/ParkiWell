import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var accessibilityBridge: AccessibilityBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Tells the reminders plugin about a tap on a notification.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "MotionPoseBridge"
    ) {
      MotionPoseBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "DocumentBridge"
    ) {
      DocumentBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AccessibilityBridge"
    ) {
      accessibilityBridge = AccessibilityBridge(messenger: registrar.messenger())
    }
  }
}

/// Tells the app whether Reduce Transparency is on, which Flutter does not report.
///
/// `accessibility_scope.dart` asks once after its first frame. Later changes are
/// sent to it.
private final class AccessibilityBridge {
  private static let method = "reduceTransparency"
  private let channel: FlutterMethodChannel
  private var observer: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "parkiwell/accessibility",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == AccessibilityBridge.method else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(UIAccessibility.isReduceTransparencyEnabled)
    }
    observer = NotificationCenter.default.addObserver(
      forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.channel.invokeMethod(
        AccessibilityBridge.method,
        arguments: UIAccessibility.isReduceTransparencyEnabled
      )
    }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }
}
