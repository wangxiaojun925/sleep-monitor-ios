import Foundation

/// 统一的文件存储路径。
enum StoragePaths {
    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// 录音片段存放目录（鼾声 / 梦话 / 呼吸暂停事件）。
    static var recordingsDirectory: URL {
        documentsDirectory.appendingPathComponent("Recordings", isDirectory: true)
    }
}
