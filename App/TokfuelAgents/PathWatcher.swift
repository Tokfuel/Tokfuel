import CoreServices
import Foundation

/// 履歴に書き込みがあったときだけ知らせる。何も起きていない間は、読み直しも起床もしない。
public final class PathWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private let onChange: @Sendable () -> Void
    private static let latency: CFTimeInterval = 5

    public init(paths: [String], onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        guard !paths.isEmpty else { return }
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        stream = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                Unmanaged<PathWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
            },
            &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.latency, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
