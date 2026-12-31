import Flutter
import UIKit

/// Saves and prints a file that the app has written.
///
/// `exported_file.dart` sends the calls. The answer to a save says whether the
/// system stored the copy, so the app never claims one that was canceled.
final class DocumentBridge: NSObject, FlutterPlugin {
  private var registrar: FlutterPluginRegistrar?
  private var saveResult: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "parkiwell/documents",
      binaryMessenger: registrar.messenger()
    )
    let instance = DocumentBridge()
    instance.registrar = registrar
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "save":
      save(arguments, result: result)
    case "print":
      print(arguments, result: result)
    case "canPrint":
      result(UIPrintInteractionController.isPrintingAvailable)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The view controller in front, which is the only one that can present.
  private var presenter: UIViewController? {
    var controller = registrar?.viewController
    while let next = controller?.presentedViewController, !next.isBeingDismissed {
      controller = next
    }
    return controller
  }

  private static func failure(_ message: String) -> FlutterError {
    FlutterError(code: "document_failed", message: message, details: nil)
  }

  private func save(_ arguments: [String: Any], result: @escaping FlutterResult) {
    guard saveResult == nil, let path = arguments["path"] as? String, let presenter else {
      result(Self.failure("The save dialog cannot open"))
      return
    }
    saveResult = result
    let picker = UIDocumentPickerViewController(
      forExporting: [URL(fileURLWithPath: path)],
      asCopy: true
    )
    picker.delegate = self
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  /// Answers once. A swipe that closes the dialog can reach both delegates.
  private func finishSave(_ isSaved: Bool) {
    saveResult?(isSaved)
    saveResult = nil
  }

  private func print(_ arguments: [String: Any], result: @escaping FlutterResult) {
    // The print system reads the data and not the file, because the app deletes
    // the file as soon as this call is answered.
    guard let path = arguments["path"] as? String,
      let name = arguments["name"] as? String,
      let data = FileManager.default.contents(atPath: path),
      UIPrintInteractionController.canPrint(data)
    else {
      result(Self.failure("The file cannot be printed"))
      return
    }
    let info = UIPrintInfo(dictionary: nil)
    info.jobName = (name as NSString).deletingPathExtension
    info.outputType = .general
    let controller = UIPrintInteractionController.shared
    controller.printInfo = info
    controller.printingItem = data

    let done: UIPrintInteractionController.CompletionHandler = { controller, _, error in
      Self.clear(controller)
      result(error.map { Self.failure($0.localizedDescription) })
    }
    let isShown: Bool
    if UIDevice.current.userInterfaceIdiom == .pad, let view = presenter?.view {
      // An iPad attaches the dialog to the row that was tapped.
      let origin = arguments["origin"] as? [Double] ?? []
      let rect =
        origin.count == 4
        ? CGRect(x: origin[0], y: origin[1], width: origin[2], height: origin[3])
        : CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
      isShown = controller.present(from: rect, in: view, animated: true, completionHandler: done)
    } else {
      isShown = controller.present(animated: true, completionHandler: done)
    }
    // The handler does not run for a dialog that never opened.
    if !isShown {
      Self.clear(controller)
      result(Self.failure("The print dialog cannot open"))
    }
  }

  /// The controller is shared and would keep the health records in memory until
  /// the next print.
  private static func clear(_ controller: UIPrintInteractionController) {
    controller.printingItem = nil
    controller.printInfo = nil
  }
}

extension DocumentBridge: UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    finishSave(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishSave(false)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finishSave(false)
  }
}
