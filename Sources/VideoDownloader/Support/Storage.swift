import Foundation

enum Storage {
    static var supportDirectory: URL {
        let name = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String : nil
        let base = URL.applicationSupportDirectory.appending(path: name ?? "Video Downloader", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func merged<T: Codable>(_ data: Data?, over defaults: T) -> T {
        guard let data,
              let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let baseData = try? JSONEncoder().encode(defaults),
              var base = try? JSONSerialization.jsonObject(with: baseData) as? [String: Any]
        else { return defaults }
        for (key, value) in saved {
            var trial = base
            trial[key] = value
            if let trialData = try? JSONSerialization.data(withJSONObject: trial),
               (try? JSONDecoder().decode(T.self, from: trialData)) != nil {
                base = trial
            }
        }
        guard let result = try? JSONSerialization.data(withJSONObject: base),
              let value = try? JSONDecoder().decode(T.self, from: result)
        else { return defaults }
        return value
    }

    static func load<T: Codable>(_ key: String, default defaults: T,
                                 from store: UserDefaults = .standard) -> T {
        merged(store.data(forKey: key), over: defaults)
    }

    static func save<T: Encodable>(_ value: T, key: String, to store: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(value) { store.set(data, forKey: key) }
    }
}

enum FileNames {
    static func unique(_ url: URL, reserved: Set<String> = []) -> URL {
        func taken(_ candidate: URL) -> Bool {
            reserved.contains(candidate.path) || FileManager.default.fileExists(atPath: candidate.path)
        }
        guard taken(url) else { return url }
        let folder = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var number = 2
        while true {
            let name = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            let candidate = folder.appending(path: name)
            if !taken(candidate) { return candidate }
            number += 1
        }
    }
}
