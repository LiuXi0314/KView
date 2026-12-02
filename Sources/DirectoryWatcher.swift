import CoreServices
import Darwin
import Foundation

final class DirectoryWatcher {
    private final class CallbackBox {
        let handler: ([String]) -> Void
        init(_ handler: @escaping ([String]) -> Void) {
            self.handler = handler
        }
    }

    private let url: URL
    private let debounceInterval: TimeInterval
    private let onChange: ([String]) -> Void
    private let queue = DispatchQueue(label: "com.kzy.kview.directory-watcher", qos: .utility)

    private var stream: FSEventStreamRef?
    private var rootSource: DispatchSourceFileSystemObject?
    private var rootFD: Int32 = -1
    private var debounceWorkItem: DispatchWorkItem?
    private var pendingPaths = Set<String>()

    private static let ignoredPathComponents: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", ".DS_Store",
        "DerivedData", "Pods", "dist", "build", "__pycache__", ".venv"
    ]

    init(url: URL, debounceInterval: TimeInterval = 0.2, onChange: @escaping ([String]) -> Void) {
        self.url = url.resolvingSymlinksInPath().standardizedFileURL
        self.debounceInterval = debounceInterval
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    func start() {
        stop()
        startRootVNodeWatcher()
        startFSEventStream()
    }

    private func startRootVNodeWatcher() {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        rootFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend, .attrib, .link],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.enqueue(paths: [self.url.path])
        }
        source.setCancelHandler {
            close(fd)
        }
        rootSource = source
        source.resume()
    }

    private func startFSEventStream() {
        let box = CallbackBox { [weak self] paths in
            self?.enqueue(paths: paths)
        }

        let retainedBox = Unmanaged.passRetained(box).toOpaque()
        var context = FSEventStreamContext(
            version: 0,
            info: retainedBox,
            retain: { pointer in
                guard let pointer = pointer else { return nil }
                _ = Unmanaged<CallbackBox>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                guard let pointer = pointer else { return }
                Unmanaged<CallbackBox>.fromOpaque(pointer).release()
            },
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPaths, _, _ in
            guard let info = clientCallBackInfo, numEvents > 0 else { return }
            let callbackBox = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
            let cfArray = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue()
            var paths: [String] = []
            paths.reserveCapacity(numEvents)
            for idx in 0..<numEvents {
                if let ptr = CFArrayGetValueAtIndex(cfArray, idx) {
                    let cfStr = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue()
                    paths.append(cfStr as String)
                }
            }
            callbackBox.handler(paths)
        }

        let pathsToWatch = [url.path] as CFArray
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
        )

        let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.15,
            flags
        )
        Unmanaged<CallbackBox>.fromOpaque(retainedBox).release()

        guard let stream = created else { return }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        pendingPaths.removeAll()

        if let source = rootSource {
            rootSource = nil
            rootFD = -1
            source.cancel()
        } else if rootFD >= 0 {
            close(rootFD)
            rootFD = -1
        }

        if let stream = stream {
            self.stream = nil
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    private func enqueue(paths: [String]) {
        let filtered = paths.filter { !Self.shouldIgnore(path: $0) }
        guard !filtered.isEmpty else { return }

        for path in filtered {
            pendingPaths.insert(path)
        }

        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let batch = Array(self.pendingPaths)
            self.pendingPaths.removeAll()
            DispatchQueue.main.async {
                self.onChange(batch)
            }
        }
        debounceWorkItem = work
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    private static func shouldIgnore(path: String) -> Bool {
        let components = (path as NSString).pathComponents
        for comp in components {
            if ignoredPathComponents.contains(comp) || comp.hasSuffix(".app") {
                return true
            }
        }
        return false
    }
}
