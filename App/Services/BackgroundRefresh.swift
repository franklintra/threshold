import BackgroundTasks
import Foundation

/// The two jobs iOS runs when it likes: a fix once a day, and the new photos. Significant changes do most of the work; these cover a
/// phone that does not move, and the date.
@MainActor enum BackgroundRefresh {
    private static let refresh = (Bundle.main.bundleIdentifier ?? "") + ".refresh"
    private static let photos = (Bundle.main.bundleIdentifier ?? "") + ".photos"

    /// Before the launch ends: iOS refuses it later.
    static func register() {
        register(refresh) { await AppModel.shared.refreshInBackground() }
        register(photos) { await AppModel.shared.scanPhotosInBackground() }
    }

    /// Asks for the jobs that are not planned yet. To ask again would push a planned one to the next day.
    static func schedule() async {
        let planned = await planned()
        if !planned.contains(refresh) {
            let request = BGAppRefreshTaskRequest(identifier: refresh)
            request.earliestBeginDate = Derived.nextRefresh(after: Date())
            try? BGTaskScheduler.shared.submit(request)
        }
        if !planned.contains(photos) {
            let request = BGProcessingTaskRequest(identifier: photos)
            request.earliestBeginDate = Derived.nextRefresh(after: Date())
            try? BGTaskScheduler.shared.submit(request)
        }
    }
    private nonisolated static func planned() async -> Set<String> {
        await withCheckedContinuation { done in
            BGTaskScheduler.shared.getPendingTaskRequests { done.resume(returning: Set($0.map(\.identifier))) }
        }
    }

    private static func register(_ identifier: String, job: @escaping @MainActor @Sendable () async -> Void) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            nonisolated(unsafe) let task = task // Called on the main queue, as asked above.
            MainActor.assumeIsolated {
                let run = Run(task)
                let work = Task {
                    await job()
                    await schedule()
                    run.finish(!Task.isCancelled)
                }
                // iOS calls this from a thread of its own, and stops the app if the task is not finished soon after.
                task.expirationHandler = { @Sendable in
                    work.cancel()
                    Task { @MainActor in run.finish(false) }
                }
            }
        }
    }

    /// Ends the task once: a second call is an error for iOS.
    @MainActor private final class Run {
        private var task: BGTask?
        init(_ task: BGTask) { self.task = task }
        func finish(_ success: Bool) { task?.setTaskCompleted(success: success); task = nil }
    }
}
