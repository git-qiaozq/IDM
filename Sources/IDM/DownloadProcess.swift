import Darwin
import Foundation

extension Process {
    /// 外部下载器有时交给子进程传输。只操作本任务独占的进程组，避免影响 IDM 或其他下载。
    private var downloadGroup: pid_t? {
        guard isRunning else { return nil }
        let pid = processIdentifier
        guard pid > 1, getpgid(pid) == pid, pid != getpgrp() else { return nil }
        return pid
    }

    func setDownloadPaused(_ paused: Bool) -> Bool {
        guard let group = downloadGroup else { return false }
        return kill(-group, paused ? SIGSTOP : SIGCONT) == 0
    }

    func terminateDownload(paused: Bool) {
        if let group = downloadGroup {
            // 暂停中的进程要先唤醒才能处理退出信号。
            if kill(-group, SIGTERM) == 0 {
                if paused { _ = kill(-group, SIGCONT) }
                return
            }
        }
        if isRunning { terminate() }
    }
}
