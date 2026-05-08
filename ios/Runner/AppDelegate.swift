import Flutter
import UIKit
import ImageIO
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(name: "cie/jpeg2000", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { call, result in
        guard call.method == "decodeToPng" else {
          result(FlutterMethodNotImplemented)
          return
        }

        guard let data = call.arguments as? FlutterStandardTypedData else {
          result(
            FlutterError(
              code: "invalid_arguments",
              message: "Attesi bytes JPEG2000",
              details: nil
            )
          )
          return
        }

        do {
          let pngData = try Self.decodeJpeg2000ToPng(data.data)
          result(FlutterStandardTypedData(bytes: pngData))
        } catch {
          result(
            FlutterError(
              code: "decode_failed",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private static func decodeJpeg2000ToPng(_ data: Data) throws -> Data {
    let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
    guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else {
      throw NSError(domain: "cie.jpeg2000", code: 1, userInfo: [NSLocalizedDescriptionKey: "CGImageSource non creato"])
    }

    guard let image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else {
      throw NSError(domain: "cie.jpeg2000", code: 2, userInfo: [NSLocalizedDescriptionKey: "Immagine JPEG2000 non decodificabile"])
    }

    let mutableData = NSMutableData()
    let destinationType: CFString
    if #available(iOS 14.0, *) {
      destinationType = UTType.png.identifier as CFString
    } else {
      destinationType = "public.png" as CFString
    }

    guard let destination = CGImageDestinationCreateWithData(mutableData, destinationType, 1, nil) else {
      throw NSError(domain: "cie.jpeg2000", code: 3, userInfo: [NSLocalizedDescriptionKey: "CGImageDestination non creato"])
    }

    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
      throw NSError(domain: "cie.jpeg2000", code: 4, userInfo: [NSLocalizedDescriptionKey: "Finalizzazione PNG fallita"])
    }

    return mutableData as Data
  }
}
