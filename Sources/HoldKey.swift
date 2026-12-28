import Carbon.HIToolbox
import CoreGraphics

enum HoldKey: String, CaseIterable, Identifiable {
    case option, rightOption, globe
    var id: Self { self }
    var name: String {
        switch self {
        case .option: "Option ⌥"
        case .rightOption: "Right Option ⌥"
        case .globe: "Globe / Fn"
        }
    }

    /// Whether this key is down right now, with no other modifier. Reading the state needs no permission.
    var isHeld: Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard flags.isDisjoint(with: [.maskCommand, .maskControl, .maskShift]) else { return false }
        switch self {
        case .option: return flags.contains(.maskAlternate)
        case .rightOption: return CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_RightOption))
        case .globe: return flags.contains(.maskSecondaryFn) && !flags.contains(.maskAlternate)
        }
    }
}
