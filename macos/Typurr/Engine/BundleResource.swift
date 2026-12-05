import Foundation

enum EngineResources {
    private final class BundleToken {}

    static var bundle: Bundle {
        Bundle(for: BundleToken.self)
    }

    static func dataURL(for name: String) -> URL {
        if let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Data") {
            return url
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Data") {
            return url
        }
        if let url = bundle.url(forResource: name, withExtension: "json") {
            return url
        }
        fatalError("Missing required resource Data/\(name).json")
    }

    static func loadJSON<T: Decodable>(_ type: T.Type, named name: String) -> T {
        let url = dataURL(for: name)
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            fatalError("Failed to decode Data/\(name).json: \(error)")
        }
    }
}
