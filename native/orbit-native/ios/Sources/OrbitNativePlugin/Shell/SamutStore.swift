import StoreKit
import UIKit

/// What was bought on the App Store (StoreKit 2). Apple keeps the record: this asks it at every start, when something
/// changes, and after a purchase, and remembers the last answer so that Samut knows it offline too.
@MainActor
final class SamutStore {
    static let shared = SamutStore()

    enum Item: String, CaseIterable {
        case yearly = "com.samutnotes.app.yearly"
        case monthly = "com.samutnotes.app.monthly"
        case lifetime = "com.samutnotes.app.lifetime"
        case cloud = "com.samutnotes.app.cloud.yearly"
        /// shown until the App Store has told its prices
        var price: String { self == .yearly ? "฿499" : self == .monthly ? "฿59" : self == .lifetime ? "฿790" : "฿299" }
    }

    private(set) var products: [Item: Product] = [:]
    private var listening: Task<Void, Never>?
    private static let kept = "samut-owned", ended = "samut-paid-until"
    static let changed = Notification.Name("samut-store-changed")

    /// what is owned now (the last answer until a new one comes)
    nonisolated static var owned: Set<Item> { Set((UserDefaults.standard.stringArray(forKey: kept) ?? []).compactMap(Item.init)) }
    /// the last moment a plan was seen working
    nonisolated static var lastPaid: Date? { UserDefaults.standard.object(forKey: ended) as? Date }

    func begin() {
        guard listening == nil else { return }
        listening = Task { [weak self] in
            await self?.refresh()
            // renewals, refunds, a purchase approved by a parent, one made on another device
            for await r in Transaction.updates {
                if case .verified(let t) = r { await t.finish() }
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        var now: Set<Item> = []
        for await r in Transaction.currentEntitlements {
            guard case .verified(let t) = r, t.revocationDate == nil, let i = Item(rawValue: t.productID) else { continue }
            now.insert(i)
            proofs[i] = r.jwsRepresentation
        }
        let d = UserDefaults.standard
        let before = SamutStore.owned
        if !now.isDisjoint(with: [.yearly, .monthly, .lifetime]) { d.set(Date(), forKey: SamutStore.ended) }
        d.set(now.map { $0.rawValue }.sorted(), forKey: SamutStore.kept)
        if before != now { NotificationCenter.default.post(name: SamutStore.changed, object: nil) }
        tellServer()
    }

    /// Apple's signed words for each thing owned
    private var proofs: [Item: String] = [:]
    private var told = ""
    /// Samut's server gives room in its cloud by these (it checks Apple's signature itself)
    func tellServer(again: Bool = false) {
        let email = OrbitShell.state.account.str("email")
        let list = proofs.filter { SamutStore.owned.contains($0.key) }.map { $0.value }.sorted()
        guard !list.isEmpty, !email.isEmpty else { return }
        let key = email + list.joined()
        guard again || key != told else { return }
        told = key
        OrbitShell.command("planProof", ["proofs": list])
    }

    func loadProducts() async {
        guard products.count < Item.allCases.count, let list = try? await Product.products(for: Item.allCases.map { $0.rawValue }) else { return }
        for p in list { if let i = Item(rawValue: p.id) { products[i] = p } }
    }

    func price(_ i: Item) -> String { products[i]?.displayPrice ?? i.price }

    /// "7 days free" for someone who hasn't had it (Apple knows)
    func trialDays(_ i: Item) async -> Int {
        guard let s = products[i]?.subscription, let o = s.introductoryOffer, o.paymentMode == .freeTrial, await s.isEligibleForIntroOffer else { return 0 }
        return o.period.unit == .day ? o.period.value : o.period.unit == .week ? o.period.value * 7 : 30
    }

    enum Outcome { case bought, waiting, cancelled, failed(String) }

    func buy(_ i: Item) async -> Outcome {
        await loadProducts()
        guard let p = products[i] else { return .failed("The App Store can’t be reached right now. Nothing was charged.") }
        var options: Set<Product.PurchaseOption> = []
        if let id = UUID(uuidString: OrbitShell.state.account.str("id")) { options.insert(.appAccountToken(id)) }
        do {
            switch try await p.purchase(options: options) {
            case .success(let r):
                guard case .verified(let t) = r else { return .failed("The App Store’s answer couldn’t be checked. Try Restore purchase.") }
                await t.finish()
                await refresh()
                return .bought
            case .pending: return .waiting
            case .userCancelled: return .cancelled
            @unknown default: return .cancelled
            }
        } catch { return .failed(error.localizedDescription) }
    }

    /// → is there anything now?
    func restore() async -> Bool {
        try? await AppStore.sync()
        await refresh()
        return !SamutStore.owned.isEmpty
    }
}
