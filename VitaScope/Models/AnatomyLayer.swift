import Foundation

struct LayerSetting: Equatable {
    var visible: Bool
    var opacity: Float
}

enum AnatomyLayer: String, CaseIterable, Identifiable {
    case skin, muscles, skeleton, organs, arteries, veins, nerves, scan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .skin: return "Skin"
        case .muscles: return "Muscles"
        case .skeleton: return "Skeleton"
        case .organs: return "Organs"
        case .arteries: return "Arteries"
        case .veins: return "Veins"
        case .nerves: return "Nervous"
        case .scan: return "Patient scan"
        }
    }

    var symbol: String {
        switch self {
        case .skin: return "person.fill"
        case .muscles: return "figure.strengthtraining.traditional"
        case .skeleton: return "figure.stand"
        case .organs: return "heart.fill"
        case .arteries: return "drop.fill"
        case .veins: return "drop"
        case .nerves: return "bolt.fill"
        case .scan: return "square.stack.3d.up.fill"
        }
    }

    var defaultSetting: LayerSetting {
        switch self {
        case .skin: return LayerSetting(visible: true, opacity: 0.6)
        case .muscles: return LayerSetting(visible: false, opacity: 0.85)
        case .skeleton: return LayerSetting(visible: true, opacity: 1)
        case .organs: return LayerSetting(visible: true, opacity: 1)
        case .arteries: return LayerSetting(visible: true, opacity: 1)
        case .veins: return LayerSetting(visible: true, opacity: 1)
        case .nerves: return LayerSetting(visible: false, opacity: 1)
        case .scan: return LayerSetting(visible: true, opacity: 1)
        }
    }

    static var defaults: [AnatomyLayer: LayerSetting] {
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.defaultSetting) })
    }
}

enum LayerPreset: String, CaseIterable, Identifiable {
    case standard, fullBody, skeleton, circulation, organs, nervous
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Default"
        case .fullBody: return "Full"
        case .skeleton: return "Bones"
        case .circulation: return "Blood"
        case .organs: return "Organs"
        case .nervous: return "Nerves"
        }
    }

    var settings: [AnatomyLayer: LayerSetting] {
        var s = AnatomyLayer.defaults
        func only(_ layers: Set<AnatomyLayer>) {
            for l in AnatomyLayer.allCases where l != .scan { s[l]?.visible = layers.contains(l) }
        }
        switch self {
        case .standard:
            break
        case .fullBody:
            for l in AnatomyLayer.allCases { s[l]?.visible = true }
            s[.skin]?.opacity = 0.18
            s[.muscles]?.opacity = 0.45
        case .skeleton:
            only([.skeleton])
        case .circulation:
            only([.arteries, .veins, .organs])
            s[.organs]?.opacity = 0.35
        case .organs:
            only([.organs, .skin])
            s[.skin]?.opacity = 0.12
        case .nervous:
            only([.nerves, .skeleton, .skin])
            s[.skeleton]?.opacity = 0.25
            s[.skin]?.opacity = 0.08
        }
        return s
    }
}
