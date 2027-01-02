import UIKit

/// Occupied heights from the same UITextField in the app's calibration screen.
/// Applying a reference always requires a tap inside the extension's settings.
struct KeyboardHeightReference {
    let width: Int
    let native: Int
    let current: Int
    var text: String { "TypeballFit/2/\(width)/\(native)/\(current)" }

    init(width: CGFloat, native: CGFloat, current: CGFloat) {
        self.width = Int(width.rounded())
        self.native = Int(native.rounded())
        self.current = Int(current.rounded())
    }

    init?(_ text: String?) {
        guard let parts = text?.split(separator: "/"), parts.count == 5,
              parts[0] == "TypeballFit", parts[1] == "2",
              let width = Int(parts[2]), let native = Int(parts[3]), let current = Int(parts[4]),
              (250...1500).contains(width), (100...600).contains(native), (100...600).contains(current),
              abs(native-current) <= 110 else { return nil }
        self.width = width
        self.native = native
        self.current = current
    }
    func adjustedBody(_ bounds: CGRect, hostWidth: CGFloat? = nil) -> CGFloat? {
        guard abs((hostWidth ?? bounds.width)-CGFloat(width)) < 1 else { return nil }
        let body = bounds.height + CGFloat(native-current)
        return (90...520).contains(body) ? body : nil
    }
}

struct KeyboardHeightProfile {
    let key: String
    private let defaults: UserDefaults
    private let occupiedKey: String
    private let preset: (body: CGFloat, occupied: CGFloat)?
    private let landscapeExtra: CGFloat

    init(screen: CGSize, width: CGFloat, compactHeight: Bool, system: OperatingSystemVersion, nineKey: Bool = false,
         defaults: UserDefaults = .standard) {
        // R69.11 九宫格横屏加高。只在取用时加，校准存的仍是对齐系统键盘的高度，不会叠加。
        landscapeExtra = nineKey ? 20 : 0
        self.defaults = defaults
        let w = Int(width.rounded()), h = Int(screen.height.rounded())
        let environment = "\(system.majorVersion).\(system.minorVersion).\(Int(screen.width.rounded()))x\(h).\(w).\(compactHeight)"
        // The previous profile was based on US English and includes a different
        // prediction area. Start the Japanese profile with fresh measurements.
        key = "clothtype.japaneseBody." + environment
        occupiedKey = "clothtype.japaneseOccupied." + environment
        switch (system.majorVersion, w, h, compactHeight) {
        case (26...27, 375, 667, false): preset = (251, 268)
        case (27, 420, 912, false): preset = (263, 355)
        case (27, 390, 844, false): preset = (243, 335)
        case (27, 694, 390, true), (27, 844, 390, true): preset = (164, 184)
        default: preset = nil
        }
    }

    func mechanicalHeight(width: CGFloat, screenHeight: CGFloat, compact: Bool) -> CGFloat? {
        if compact { return height.map { $0 + landscapeExtra } }
        if defaults.object(forKey: key) != nil { return height }
        return SelectricLayout.phoneHeight(width: width, screenHeight: screenHeight)
    }

    func trialHeight(size: CGSize, safe: CGFloat, compact: Bool) -> CGFloat? {
        if compact { return occupied.map { $0 + landscapeExtra } }
        if defaults.object(forKey: occupiedKey) != nil { return occupied }
        return SelectricLayout.phoneHeight(width: size.width, screenHeight: size.height) + safe
    }

    var height: CGFloat? {
        (defaults.object(forKey: key) as? NSNumber).map { CGFloat($0.doubleValue) } ?? preset?.body
    }
    var occupied: CGFloat? {
        (defaults.object(forKey: occupiedKey) as? NSNumber).map { CGFloat($0.doubleValue) } ?? preset?.occupied
    }
    func saveCalibration(body: CGFloat, occupied: CGFloat) {
        // Host accessories in the calibration app may differ from a normal
        // editor. Transfer the requested change in occupied height when a
        // paired measurement exists. Keep the live fit local to its field.
        let portableBody = preset.map { $0.body + occupied - $0.occupied } ?? body
        defaults.set(Double(portableBody), forKey: key)
        saveOccupied(occupied)
    }
    func saveOccupied(_ height: CGFloat) { defaults.set(Double(height), forKey: occupiedKey) }
}
