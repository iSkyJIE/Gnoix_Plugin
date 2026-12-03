import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Download service
//
// Plain direct download of a resolved media URL into a directory
// (yt-dlp concept: the `http` downloader; no ffmpeg post-processing —
// the file is saved exactly as served, no remuxing, no merging of
// separate video+audio streams). Progress is reported via a callback;
// the download runs on a delegate-based URLSession so progress works
// on both iOS and Linux.

/// Downloads a resolved `MediaFormat` to disk.
public final class DownloadService: NSObject {

    public typealias ProgressHandler = @Sendable (Double) -> Void

    private var session: URLSession!
    private let lock = NSLock()
    private var progressHandlers: [Int: ProgressHandler] = [:]
    private var completions: [Int: CheckedContinuation<URL, Error>] = [:]
    private var destinations: [Int: URL] = [:]

    public override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 60 * 24
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// Download `format` into `directory` under `filename`.
    /// Returns the final file URL. The file is moved (not copied) from the
    /// temporary download location.
    public func download(
        _ format: MediaFormat,
        video: VideoInfo,
        to directory: URL,
        progress: @escaping ProgressHandler = { _ in }
    ) async throws -> URL {
        guard let url = format.url else {
            throw ExtractorError.noFormats
        }
        let filename = FilenameSanitizer.filename(for: video, format: format)
        let destination = directory.appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // If the exact file already exists, yt-dlp-style: do not re-download.
        if FileManager.default.fileExists(atPath: destination.path) {
            return destination
        }

        return try await withCheckedThrowingContinuation { continuation in
            let task = session.downloadTask(with: url)
            lock.lock()
            progressHandlers[task.taskIdentifier] = progress
            completions[task.taskIdentifier] = continuation
            destinations[task.taskIdentifier] = destination
            lock.unlock()
            task.resume()
        }
    }

    public func cancelAll() {
        session.getAllTasks { tasks in
            tasks.forEach { $0.cancel() }
        }
    }

    private func takeState(for taskIdentifier: Int) -> (ProgressHandler?, CheckedContinuation<URL, Error>?, URL?) {
        lock.lock()
        defer { lock.unlock() }
        return (
            progressHandlers[taskIdentifier],
            completions[taskIdentifier],
            destinations[taskIdentifier]
        )
    }

    private func clearState(for taskIdentifier: Int) {
        lock.lock()
        defer { lock.unlock() }
        progressHandlers.removeValue(forKey: taskIdentifier)
        completions.removeValue(forKey: taskIdentifier)
        destinations.removeValue(forKey: taskIdentifier)
    }
}

extension DownloadService: URLSessionDownloadDelegate {

    public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let (handler, _, _) = takeState(for: downloadTask.taskIdentifier)
        handler?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let (_, _, destination) = takeState(for: downloadTask.taskIdentifier)
        guard let destination else { return }
        // Move into place now; the temp file is deleted after this call.
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            let (_, continuation, _) = takeState(for: downloadTask.taskIdentifier)
            clearState(for: downloadTask.taskIdentifier)
            continuation?.resume(throwing: error)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (_, continuation, destination) = takeState(for: task.taskIdentifier)
        clearState(for: task.taskIdentifier)
        guard let continuation else { return }
        if let error {
            continuation.resume(throwing: ExtractorError.networkFailure(error.localizedDescription))
        } else if let destination, FileManager.default.fileExists(atPath: destination.path) {
            continuation.resume(returning: destination)
        } else {
            continuation.resume(throwing: ExtractorError.networkFailure("Download finished without a file"))
        }
    }
}
