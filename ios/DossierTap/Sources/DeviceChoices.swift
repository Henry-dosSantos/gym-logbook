import DossierCore
import Foundation

/// The few choices kept in `UserDefaults` instead of the settings files, as the backup carries them. The Apple Health
/// switch is not one of them: it goes with the permission given on each phone, and nothing about Health is backed up.
enum DeviceChoices {
    private static let plain = [RestSpeech.enabledKey, RestSpeech.phraseKey, RestSpeech.voiceKey,
                                "cardio.rateMode", "oneRMFormula"]
        + classes.flatMap { ["class.\($0).type", "class.\($0).level"] }
    /// Kept as JSON in a `Data`.
    private static let lists = classes.map { "class.\($0).types" }
    private static let classes = CardioActivity.allCases.filter(\.isClass).map(\.rawValue)

    /// `null` for a choice never made.
    static func current() -> [String: JSONValue] {
        let defaults = UserDefaults.standard
        var out: [String: JSONValue] = [:]
        for key in plain {
            let value = defaults.object(forKey: key)
            if let text = value as? String { out[key] = .string(text) }
            else if let on = value as? Bool { out[key] = .bool(on) }
            else { out[key] = .null }
        }
        for key in lists {
            out[key] = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } ?? .null
        }
        return out
    }

    static func putBack(_ saved: [String: JSONValue]) {
        let defaults = UserDefaults.standard
        for key in plain {
            switch saved[key] {
            case .string(let text): defaults.set(text, forKey: key)
            case .bool(let on): defaults.set(on, forKey: key)
            case .null: defaults.removeObject(forKey: key)
            default: break
            }
        }
        for key in lists {
            switch saved[key] {
            case .array(let list): if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
            case .null: defaults.removeObject(forKey: key)
            default: break
            }
        }
    }
}
