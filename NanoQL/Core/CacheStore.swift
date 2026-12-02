import Foundation

enum CacheStore {
    /// 串行队列：save/load 都在上面执行，连续 save 按触发顺序落盘，旧数据不会盖掉新数据。
    private static let ioQueue = DispatchQueue(label: "com.idaz7.ql.cachestore", qos: .utility)

    private static func dir(profileID: String) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("Cache/\(profileID)", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private static func fileURL(profileID: String, key: String) -> URL {
        dir(profileID: profileID).appendingPathComponent("\(key).json")
    }

    /// 异步落盘：返回时文件已写完。调用方不等待就 `Task { await CacheStore.save(...) }`。
    static func save<T: Encodable>(_ value: T, profileID: String, key: String) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            ioQueue.async {
                if let data = try? JSONEncoder().encode(value) {
                    try? data.write(to: fileURL(profileID: profileID, key: key), options: .atomic)
                }
                c.resume()
            }
        }
    }

    /// 异步读缓存。和 save 共用串行队列，排在已触发的写之后，不会读到半截文件。
    static func load<T: Decodable>(_ type: T.Type, profileID: String, key: String) async -> T? {
        await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
            ioQueue.async {
                guard let data = try? Data(contentsOf: fileURL(profileID: profileID, key: key)) else { c.resume(returning: nil); return }
                c.resume(returning: try? JSONDecoder().decode(type, from: data))
            }
        }
    }

    static func clear(profileID: String) {
        try? FileManager.default.removeItem(at: dir(profileID: profileID))
    }
}
