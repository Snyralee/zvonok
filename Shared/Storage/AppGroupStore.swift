import Foundation

/// Files in the App Group container, shared by the app and the widget.
final class AppGroupStore {
    enum StoreError: LocalizedError {
        case noAppGroup

        var errorDescription: String? {
            switch self {
            case .noAppGroup:
                return String(localized: "The widget can't see the data: signing problem")
            }
        }
    }

    static let shared = AppGroupStore(baseURL: AppGroup.containerURL)

    let baseURL: URL?

    init(baseURL: URL?) {
        self.baseURL = baseURL
    }

    var isAvailable: Bool { baseURL != nil }

    func write<T: Encodable>(_ value: T, to name: String) throws {
        guard let baseURL else { throw StoreError.noAppGroup }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        try data.write(to: baseURL.appendingPathComponent(name), options: .atomic)
    }

    func read<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let baseURL,
              let data = try? Data(contentsOf: baseURL.appendingPathComponent(name))
        else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }
}

// MARK: - Widget stamp

/// When the widget last built its timeline and what it saw (for Diagnostics).
struct WidgetHeartbeat: Codable, Hashable {
    static let fileName = "widget-heartbeat.json"

    var date: Date
    var sawSchedule: Bool
    var entries: Int
    var diagnostics: AppGroupDiagnostics
}
