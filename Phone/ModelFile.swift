import CryptoKit
import Foundation
import Observation

/// The model for translating on the iPhone: its file, and the download of it. This is the model that Gloss recommends
/// on the Mac, but smaller: the graphics chip of a phone with 8 GB cannot hold that file and its working memory.
@MainActor @Observable
final class ModelFile {
    static let shared = ModelFile()

    nonisolated static let name = "Hy-MT3 7B"
    nonisolated static let bytes: Int64 = 4_167_996_000
    private nonisolated static let digest = "217302865cf1af3aef334c039802a1a38e6e3311fb81d12c22797d2da6485912"
    private nonisolated static let source = URL(string: """
        https://huggingface.co/mradermacher/Hy-MT3-7B-i1-GGUF/resolve/9426810141f5ab1052a4e623bb12f4f30879c83d/Hy-MT3-7B.i1-IQ4_XS.gguf
        """)!
    nonisolated static let place = URL.applicationSupportDirectory.appending(path: "hy-mt3-7b-iq4xs.gguf")
    /// What the system needs to go on with a download that stopped.
    private nonisolated static let rest = URL.applicationSupportDirectory.appending(path: "download.resume")

    enum State: Equatable {
        case missing, downloading(Int64), checking, ready
    }

    private(set) var state = State.missing
    private(set) var problem: String?
    /// Called when the system has told a woken app everything about the download.
    var finishedInBackground: (() -> Void)?

    private let downloads = Downloads()
    private var task: URLSessionDownloadTask?

    /// The model takes most of the memory of a phone with 8 GB. iOS does not let an app use enough of it on smaller ones.
    static let fits = ProcessInfo.processInfo.physicalMemory > 7_500_000_000

    var isPartlyHere: Bool { FileManager.default.fileExists(atPath: Self.rest.path) }

    private init() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        let size = try? FileManager.default.attributesOfItem(atPath: Self.place.path)[.size] as? Int64
        if size == Self.bytes {
            state = .ready
            Self.leaveOutOfBackups()
        }
        downloads.owner = self
        // The system can have gone on with a download while Gloss was closed.
        downloads.session.getAllTasks { tasks in
            guard let running = tasks.first as? URLSessionDownloadTask, running.state == .running else { return }
            Task { @MainActor in
                self.task = running
                self.state = .downloading(running.countOfBytesReceived)
            }
        }
    }

    func download() {
        problem = nil
        let free = (try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        guard free > Self.bytes + 1_000_000_000 else {
            problem = "Make some space first. The model needs \(Self.bytes.formatted(.byteCount(style: .file)))."
            return
        }
        let new = (try? Data(contentsOf: Self.rest)).map(downloads.session.downloadTask(withResumeData:))
            ?? downloads.session.downloadTask(with: Self.source)
        try? FileManager.default.removeItem(at: Self.rest)
        new.countOfBytesClientExpectsToReceive = Self.bytes
        task = new
        state = .downloading(0)
        new.resume()
    }

    func pause() {
        task?.cancel { Self.keep($0) }
        task = nil
        state = .missing
    }

    func remove() {
        try? FileManager.default.removeItem(at: Self.place)
        try? FileManager.default.removeItem(at: Self.rest)
        state = .missing
    }

    fileprivate func received(_ bytes: Int64) {
        if case .downloading = state { state = .downloading(bytes) }
    }

    fileprivate func stopped(_ message: String?) {
        guard case .downloading = state else { return }
        task = nil
        state = .missing
        problem = message
    }

    fileprivate func arrived() {
        task = nil
        state = .checking
        Task {
            if await Self.isComplete() {
                state = .ready
                Self.leaveOutOfBackups()
            } else {
                remove()
                problem = "The download was damaged. Download the model again."
            }
        }
    }

    fileprivate nonisolated static func keep(_ data: Data?) {
        if let data { try? data.write(to: rest) }
    }

    @concurrent
    private nonisolated static func isComplete() async -> Bool {
        guard let file = try? FileHandle(forReadingFrom: place) else { return false }
        var hash = SHA256()
        while let part = try? file.read(upToCount: 8 << 20), !part.isEmpty { hash.update(data: part) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == digest
    }

    private static func leaveOutOfBackups() {
        var place = place
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
    }
}

/// Tells the model file how its download goes. The download goes on when Gloss is not open.
private final class Downloads: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    @MainActor weak var owner: ModelFile?

    private(set) lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: "com.sysi.gloss.phone.model")
        configuration.isDiscretionary = false
        // Four gigabytes are not for mobile data.
        configuration.allowsExpensiveNetworkAccess = false
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData new: Int64,
                    totalBytesWritten bytes: Int64, totalBytesExpectedToWrite: Int64) {
        Task { @MainActor in owner?.received(bytes) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo file: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            Task { @MainActor in owner?.stopped("The model can't be downloaded now (error \(status)). Try again later.") }
            return
        }
        // The system removes the file when this function ends.
        do {
            try? FileManager.default.removeItem(at: ModelFile.place)
            try FileManager.default.moveItem(at: file, to: ModelFile.place)
            Task { @MainActor in owner?.arrived() }
        } catch {
            Task { @MainActor in owner?.stopped(error.localizedDescription) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as? URLError else { return }
        ModelFile.keep(error.downloadTaskResumeData)
        guard error.code != .cancelled else { return }
        Task { @MainActor in owner?.stopped("The download stopped: \(error.localizedDescription)") }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            owner?.finishedInBackground?()
            owner?.finishedInBackground = nil
        }
    }
}
