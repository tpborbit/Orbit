import Foundation
import UIKit
import Photos
import Capacitor

/// Orbit's own iPad features.
///  - Apple Pencil double-tap → "pencilDoubleTap" event (with the user's system setting)
///  - recentPhotos / photo → the Goodnotes-style photo strip in the image tool
@objc(OrbitNativePlugin)
public class OrbitNativePlugin: CAPPlugin, CAPBridgedPlugin, UIPencilInteractionDelegate {
    public let identifier = "OrbitNativePlugin"
    public let jsName = "OrbitNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "photoAccess", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "recentPhotos", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "photo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pencilAction", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "beginBackground", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "endBackground", returnType: CAPPluginReturnPromise)
    ]

    private var pencil: UIPencilInteraction?

    override public func load() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let view = self.bridge?.viewController?.view else { return }
            let p = UIPencilInteraction()
            p.delegate = self
            view.addInteraction(p)
            self.pencil = p
        }
    }

    // MARK: Apple Pencil double-tap

    private static func actionName() -> String {
        switch UIPencilInteraction.preferredTapAction {
        case .ignore: return "ignore"
        case .switchEraser: return "switchEraser"
        case .switchPrevious: return "switchPrevious"
        case .showColorPalette: return "showColorPalette"
        default: return "other"
        }
    }

    public func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        notifyListeners("pencilDoubleTap", data: ["action": OrbitNativePlugin.actionName()])
    }

    @objc func pencilAction(_ call: CAPPluginCall) {
        call.resolve(["action": OrbitNativePlugin.actionName()])
    }

    // MARK: Photos

    private static func statusName(_ s: PHAuthorizationStatus) -> String {
        switch s {
        case .authorized: return "granted"
        case .limited: return "limited"
        case .denied, .restricted: return "denied"
        default: return "prompt"
        }
    }

    /// current permission; with { ask: true } shows the system prompt the first time
    @objc func photoAccess(_ call: CAPPluginCall) {
        let now = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if now == .notDetermined && call.getBool("ask", false) {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
                call.resolve(["status": OrbitNativePlugin.statusName(s)])
            }
            return
        }
        call.resolve(["status": OrbitNativePlugin.statusName(now)])
    }

    /// newest photos first: [{ id, thumb (data: URL), width, height }]
    @objc func recentPhotos(_ call: CAPPluginCall) {
        let limit = max(1, min(call.getInt("limit", 60), 300))
        let side = CGFloat(max(60, min(call.getInt("size", 200), 600)))
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            call.resolve(["status": OrbitNativePlugin.statusName(status), "photos": []])
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let opts = PHFetchOptions()
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            opts.fetchLimit = limit
            let assets = PHAsset.fetchAssets(with: .image, options: opts)
            let req = PHImageRequestOptions()
            req.isSynchronous = true
            req.deliveryMode = .opportunistic
            req.resizeMode = .fast
            req.isNetworkAccessAllowed = false
            var out: [[String: Any]] = []
            assets.enumerateObjects { asset, _, _ in
                var thumb = ""
                PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: req) { img, _ in
                    if let data = img?.jpegData(compressionQuality: 0.7) {
                        thumb = "data:image/jpeg;base64," + data.base64EncodedString()
                    }
                }
                out.append(["id": asset.localIdentifier, "thumb": thumb, "width": asset.pixelWidth, "height": asset.pixelHeight])
            }
            call.resolve(["status": OrbitNativePlugin.statusName(status), "photos": out])
        }
    }

    /// one photo at full quality (max side `maxSize`, default 2400 px), saved as a temp JPEG: { path, name }
    @objc func photo(_ call: CAPPluginCall) {
        guard let id = call.getString("id"),
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            call.reject("Photo not found")
            return
        }
        let maxSide = CGFloat(call.getInt("maxSize", 2400))
        let req = PHImageRequestOptions()
        req.isSynchronous = false
        req.deliveryMode = .highQualityFormat
        req.resizeMode = .exact
        req.isNetworkAccessAllowed = true // iCloud photos download on demand
        let w = CGFloat(asset.pixelWidth), h = CGFloat(asset.pixelHeight)
        let k = min(1, maxSide / max(w, h, 1))
        let target = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
        PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: req) { [weak self] img, info in
            if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
            guard let img = img, let data = img.jpegData(compressionQuality: 0.9) else {
                call.reject("Couldn’t load the photo")
                return
            }
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("orbit-photo-\(UUID().uuidString).jpg")
            do {
                try data.write(to: url)
            } catch {
                call.reject("Couldn’t save the photo")
                return
            }
            let path = self?.bridge?.portablePath(fromLocalURL: url)?.absoluteString ?? url.absoluteString
            call.resolve(["path": path, "name": "Photo.jpg"])
        }
    }

    // MARK: Finish syncing after leaving the app
    // iPadOS gives an app ~30 s after it leaves the screen when it asks for it; Orbit uses that to
    // upload the last changes. The JS side ends the task as soon as the upload is done.

    @objc func beginBackground(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            var id: UIBackgroundTaskIdentifier = .invalid
            id = UIApplication.shared.beginBackgroundTask(withName: "Orbit sync") {
                UIApplication.shared.endBackgroundTask(id)
            }
            call.resolve(["id": id.rawValue])
        }
    }

    @objc func endBackground(_ call: CAPPluginCall) {
        let raw = call.getInt("id") ?? UIBackgroundTaskIdentifier.invalid.rawValue
        DispatchQueue.main.async {
            let id = UIBackgroundTaskIdentifier(rawValue: raw)
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
            call.resolve()
        }
    }
}
