import UIKit
import Capacitor

/// Library notebooks dragged with the iPad's own drag and drop: hold a notebook, drag it to the left or right edge
/// of the screen and iPadOS opens it in a new Orbit window on that side (Split View). Dropped on a folder inside
/// Orbit, it moves there (the web app does the move). The web app tells us where its notebook cards are.
extension OrbitNativePlugin {
    @objc func setDragTargets(_ call: CAPPluginCall) {
        let items = (call.getArray("items") as? [[String: Any]]) ?? []
        DispatchQueue.main.async { [weak self] in
            self?.docDrag?.targets = items.compactMap { d in
                guard let id = d["id"] as? String else { return nil }
                return DocDragHelper.Target(id: id, title: d["title"] as? String ?? "", rect: CGRect(x: num(d["x"]), y: num(d["y"]), width: num(d["w"]), height: num(d["h"])))
            }
        }
        call.resolve()
    }

    func installDocDrag() {
        guard UIApplication.shared.supportsMultipleScenes, let web = bridge?.webView, docDrag == nil else { return }
        let h = DocDragHelper()
        h.web = web
        h.dropped = { [weak self] id, p in self?.notifyListeners("docDropped", data: ["id": id, "x": Double(p.x), "y": Double(p.y)]) }
        web.addInteraction(UIDragInteraction(delegate: h))
        web.addInteraction(UIDropInteraction(delegate: h))
        docDrag = h
    }
}

final class DocDragHelper: NSObject, UIDragInteractionDelegate, UIDropInteractionDelegate {
    struct Target { let id: String; let title: String; let rect: CGRect }
    weak var web: UIView?
    var targets: [Target] = []
    var dropped: ((String, CGPoint) -> Void)?

    private func target(at p: CGPoint) -> Target? { targets.first { $0.rect.contains(p) } }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let web = web, let t = target(at: session.location(in: web)) else { return [] }
        let provider = NSItemProvider()
        provider.registerObject(OrbitWindows.activity(t.id, title: t.title), visibility: .all)
        provider.suggestedName = t.title
        let item = UIDragItem(itemProvider: provider)
        item.localObject = t.id
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession) -> UITargetedDragPreview? {
        guard let web = web, let id = item.localObject as? String, let t = targets.first(where: { $0.id == id }),
              let snap = web.resizableSnapshotView(from: t.rect, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
        snap.frame = t.rect
        let p = UIDragPreviewParameters()
        p.visiblePath = UIBezierPath(roundedRect: snap.bounds, cornerRadius: 12)
        return UITargetedDragPreview(view: snap, parameters: p, target: UIDragPreviewTarget(container: web, center: CGPoint(x: t.rect.midX, y: t.rect.midY)))
    }

    // back inside Orbit: a drop on a folder moves the notebook there
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.localDragSession?.items.contains { $0.localObject is String } ?? false
    }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: session.localDragSession == nil ? .cancel : .move)
    }
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let web = web, let id = session.localDragSession?.items.first?.localObject as? String else { return }
        dropped?(id, session.location(in: web))
    }
}
