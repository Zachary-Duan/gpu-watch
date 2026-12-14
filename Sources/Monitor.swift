import SwiftUI

final class Monitor: ObservableObject {
    enum Phase { case picker, connecting, live, failed }
    @Published var phase = Phase.picker
    @Published var aliases = SSHConfig.hosts()
    @Published var manual = false
    @Published var selected = ""
    @Published var address = ""
    @Published var port = ""
    @Published var sample = Sample(cards: [])
    @Published var updated = Date()
    @Published var history: [Double] = []
    @Published var problem = ""
    @Published var pinned = false { didSet { onChange?() } }
    @Published var interval = 5 { didSet { schedule() } }
    @Published var refreshing = false
    private var session: Session?
    private var timer: Timer?
    var onChange: (() -> Void)?
    var target: Target? { manual ? Target(address, port: port) : Target(selected) }
    static let cardHeight: CGFloat = 141
    var cardAreaHeight: CGFloat {
        min(449, Self.cardHeight * CGFloat(sample.cards.count))
    }
    var height: CGFloat {
        switch phase {
        case .picker: return manual ? 330 : 176 + 37 * CGFloat(max(1, min(7, aliases.count)))
        case .connecting: return 262
        case .failed: return 338
        case .live: return 237 + cardAreaHeight
        }
    }

    private let makeSession: () -> Session

    init(makeSession: @escaping () -> Session = { Session() }) {
        self.makeSession = makeSession
        manual = aliases.isEmpty
    }

    func reload() {
        aliases = SSHConfig.hosts()
        if !aliases.contains(selected) { selected = "" }
        if aliases.isEmpty { manual = true }
        onChange?()
    }

    func connect() {
        guard let target else { return }
        disconnect()
        phase = .connecting
        let ssh = makeSession()
        session = ssh
        ssh.onSample = { [weak self] result in
            guard let self else { return }
            let first = self.phase != .live
            self.refreshing = false
            self.sample = result
            self.phase = .live
            self.updated = Date()
            if let avg = result.average { self.history = Array((self.history + [avg]).suffix(30)) }
            if first { self.schedule() }
            self.onChange?()
        }
        ssh.onError = { [weak self] error in
            self?.disconnect()
            self?.problem = error.message
            self?.phase = .failed
            self?.onChange?()
        }
        onChange?()
        ssh.start(target)
    }

    func schedule() {
        timer?.invalidate()
        guard phase == .live, session != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        guard let session, !refreshing else { return }
        refreshing = true
        session.request()
    }

    func disconnect() {
        timer?.invalidate()
        session?.stop()
        session = nil
        phase = .picker
        history = []
        sample = Sample(cards: [])
        refreshing = false
        onChange?()
    }
}
