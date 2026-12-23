import Foundation
import Network
import os

private let log = Logger(subsystem: "kz.pult", category: "finder")

struct Box: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var host: String
    var port: Int

    var address: String { "\(host):\(port)" }
}

/// Wi-Fi желісінен Mi Box-ты табады: алдымен соңғы белгілі мекенжайы, қатар Bonjour,
/// ал роутер Bonjour-ды өткізбесе, желідегі мекенжайларды бір-бірлеп тексереді.
@MainActor
final class Finder: ObservableObject {
    static let port = 8765

    @Published private(set) var current: Box?
    @Published private(set) var found: [Box] = []
    @Published private(set) var searching = false
    @Published private(set) var denied = false      // «Локальная сеть» рұқсаты жоқ

    private var browser: NWBrowser?
    private var job: Task<Void, Never>?
    private var autoOpen = true
    private let store = UserDefaults.standard

    // MARK: Сақталғандар

    private var last: Box? {
        get { store.data(forKey: "last").flatMap { try? JSONDecoder().decode(Box.self, from: $0) } }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "last") }
    }

    func pin(for box: Box) -> String? { store.string(forKey: "pin." + box.id) }
    func savePin(_ pin: String, for box: Box) { store.set(pin, forKey: "pin." + box.id) }

    // MARK: Іздеу

    func search() {
        guard current == nil else { return }
        job?.cancel()
        found = []
        searching = true
        startBrowser()
        let known = last
        job = Task { [weak self] in
            if let known, let box = await Finder.ping(known.host, known.port, timeout: 1.5), box.id == known.id {
                self?.add(box)
            }
            for round in 0..<4 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                self?.settle()
                if self?.current != nil { return }
                // Рұқсат терезесі шыққанда алғашқы сұраныстар өтпейді, сондықтан қайталаймыз
                if round > 0, self?.found.isEmpty == true { await self?.sweep(for: nil) }
                if Task.isCancelled { return }
                self?.settle()
                if self?.current != nil { return }
            }
            self?.searching = false
        }
    }

    func open(_ box: Box) {
        autoOpen = true
        job?.cancel()
        searching = false
        stopBrowser()
        last = box
        current = box
    }

    /// Пульт бетінде атауын басқанда: тізімге қайту.
    func chooseAnother() {
        autoOpen = false
        current = nil
        search()
    }

    /// Байланыс үзілді. Mi Box жаңа IP алған болса, сол жерден жалғастырамыз.
    func recover() {
        guard let box = current, !searching else { return }
        searching = true
        found = []
        startBrowser()
        job?.cancel()
        job = Task { [weak self] in
            defer {
                if !Task.isCancelled {              // әйтпесе жаңадан басталған іздеуді тоқтатып тастаймыз
                    self?.searching = false
                    self?.stopBrowser()
                }
            }
            if await Finder.ping(box.host, box.port, timeout: 2)?.id == box.id { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if Task.isCancelled { return }
            if self?.found.contains(where: { $0.id == box.id }) != true { await self?.sweep(for: box.id) }
            if Task.isCancelled { return }
            if let moved = self?.found.first(where: { $0.id == box.id }), moved.address != box.address {
                self?.last = moved
                self?.current = moved
            }
        }
    }

    private func add(_ box: Box) {
        if let i = found.firstIndex(where: { $0.id == box.id }) { found[i] = box } else { found.append(box) }
        if current == nil, autoOpen, box.id == last?.id { open(box) }
    }

    /// Жалғыз Mi Box табылса, сұрамай-ақ ашамыз.
    private func settle() {
        if current == nil, autoOpen, found.count == 1, let only = found.first { open(only) }
    }

    // MARK: Bonjour

    private func startBrowser() {
        stopBrowser()
        denied = false
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_miboxpult._tcp", domain: nil), using: NWParameters())
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let hosts: [String] = results.compactMap { result in
                guard case let .bonjour(txt) = result.metadata else { return nil }
                return txt["ip"]
            }
            log.notice("bonjour: \(results.count) табылды, ip: \(hosts.joined(separator: ","), privacy: .public)")
            Task { @MainActor [weak self] in
                for host in hosts {
                    if let box = await Finder.ping(host, Finder.port, timeout: 3) { self?.add(box) }
                }
            }
        }
        b.stateUpdateHandler = { [weak self] state in
            log.notice("bonjour күйі: \(String(describing: state), privacy: .public)")
            var refused = false
            if case let .waiting(error) = state, case let .dns(code) = error, code == -65570 { refused = true }
            if case let .failed(error) = state, case let .dns(code) = error, code == -65570 { refused = true }
            let value = refused
            Task { @MainActor [weak self] in self?.denied = value }
        }
        b.start(queue: .main)
        browser = b
    }

    private func stopBrowser() {
        browser?.cancel()
        browser = nil
    }

    // MARK: Желіні аралау

    /// id берілсе, дәл сол құрылғы табылғанша; берілмесе, біріншісі табылғанша.
    private func sweep(for id: String?) async {
        let hosts = Finder.neighbours()
        log.notice("аралау: \(hosts.count) мекенжай, \(hosts.first ?? "-", privacy: .public)")
        await withTaskGroup(of: Box?.self) { group in
            var next = hosts.makeIterator()
            for _ in 0..<48 {
                guard let host = next.next() else { break }
                group.addTask { await Finder.ping(host, Finder.port, timeout: 1.5) }
            }
            for await box in group {
                if let box { add(box) }
                if Task.isCancelled || (box != nil && (id == nil || box?.id == id)) { group.cancelAll(); return }
                if let host = next.next() {
                    group.addTask { await Finder.ping(host, Finder.port, timeout: 1.5) }
                }
            }
        }
    }

    /// Айфонның Wi-Fi мекенжайымен бір /24 желідегі барлық мекенжай.
    nonisolated static func neighbours() -> [String] {
        #if targetEnvironment(simulator)
        if let net = ProcessInfo.processInfo.environment["PULT_NET"] { return (1...254).map { "\(net).\($0)" } }
        #endif
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var item = list
        while let entry = item {
            defer { item = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.pointee.ifa_name) == "en0" else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let own = String(cString: text)
            let parts = own.split(separator: ".")
            guard parts.count == 4 else { continue }
            let prefix = parts.prefix(3).joined(separator: ".")
            return (1...254).map { "\(prefix).\($0)" }.filter { $0 != own }
        }
        return []
    }

    nonisolated private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.waitsForConnectivity = false
        c.allowsCellularAccess = false
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c)
    }()

    nonisolated static func ping(_ host: String, _ port: Int, timeout: TimeInterval) async -> Box? {
        guard let url = URL(string: "http://\(host):\(port)/ping") else { return nil }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        let answer: (Data, URLResponse)?
        do { answer = try await session.data(for: request) } catch {
            let code = (error as NSError).code
            if code != NSURLErrorTimedOut, code != NSURLErrorCancelled {
                log.debug("\(host, privacy: .public): \(code)")
            }
            answer = nil
        }
        guard let (data, response) = answer,
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 300,
              let text = String(data: data, encoding: .utf8) else { return nil }
        let parts = text.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, parts[0].allSatisfy(\.isHexDigit) else { return nil }
        log.notice("жауап берді: \(host, privacy: .public)")
        return Box(id: parts[0], name: parts[1], host: host, port: port)
    }
}
