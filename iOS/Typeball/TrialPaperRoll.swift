import UIKit

/// The editable part stays in TextKit. Only the portion wrapping behind the platen
/// is projected, using glyphs from the very same text container.
final class TrialPaperRoll: UIView {
    let stock = UIView()
    private let curl = CALayer()
    private let shade = CAGradientLayer()
    private var bands: [(layer: CALayer, source: CGRect)] = []
    private var tile: UIImage?
    private var patch: UIImage?
    private var patchStart: CGFloat = 0
    private weak var sourceView: UITextView?
    private var stockSize = CGSize.zero
    private var lastStyle: UIUserInterfaceStyle?
    private var lastScale: CGFloat = 0
    private let period = TrialPaperView.lineHeight * 5
    private var radius: CGFloat = 30
    private let patchHeight: CGFloat = 320

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        stock.isUserInteractionEnabled = false
        clipsToBounds = true
        layer.addSublayer(curl)
        curl.addSublayer(shade)
    }
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    func configure(size: CGSize, traits: UITraitCollection) -> Bool {
        let style = traits.userInterfaceStyle
        let scale = traits.displayScale
        guard size.width > 0, size.height > 0,
              size != stockSize || style != lastStyle || scale != lastScale else { return false }
        stockSize = size
        lastStyle = style
        lastScale = scale
        let dark = style == .dark
        radius = min(30, size.height * 0.18)
        isHidden = radius < 4
        frame = CGRect(x: 0, y: 0, width: size.width, height: radius)
        stock.bounds.size = CGSize(width: size.width, height: size.height + period)
        stock.layer.anchorPoint = .zero
        stock.layer.position = .zero
        tile = Self.makeTile(width: size.width,
                             ruling: (size.height - 16).truncatingRemainder(dividingBy: TrialPaperView.lineHeight),
                             dark: dark, paperColor: WorkbenchStyle.Trial.paper.resolvedColor(with: traits), scale: scale)
        stock.backgroundColor = tile.map(UIColor.init(patternImage:))
        patch = nil
        guard !isHidden else { return true }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        curl.frame = bounds
        bands.forEach { $0.layer.removeFromSuperlayer() }
        bands.removeAll(keepingCapacity: true)
        let count = Int(ceil(radius * scale))
        func projectedSourceY(_ y: CGFloat) -> CGFloat {
            radius - radius * asin(min(1, max(0, 1 - y / radius)))
        }
        for index in 0..<count {
            let y = radius * CGFloat(index) / CGFloat(count)
            let next = radius * CGFloat(index + 1) / CGFloat(count)
            let band = CALayer()
            band.frame = CGRect(x: 0, y: y, width: size.width, height: next - y)
            band.contentsGravity = .resize
            curl.insertSublayer(band, below: shade)
            let top = projectedSourceY(y)
            bands.append((band, CGRect(x: 0, y: top, width: 1, height: projectedSourceY(next) - top)))
        }
        shade.frame = bounds
        let shadow = dark ? UIColor.black : UIColor(skinHex: "695D4B")!
        shade.colors = [shadow.withAlphaComponent(dark ? 0.55 : 0.37).cgColor,
                        shadow.withAlphaComponent(dark ? 0.21 : 0.15).cgColor,
                        shadow.withAlphaComponent(0).cgColor]
        shade.locations = [0, 0.29, 1]
        CATransaction.commit()
        return true
    }

    /// Five ruled lines of paper; `ruling` is the offset of the first rule.
    static func makeTile(width: CGFloat, ruling first: CGFloat, dark: Bool, paperColor: UIColor,
                         scale: CGFloat) -> UIImage {
        let period = TrialPaperView.lineHeight * 5
        let size = CGSize(width: width, height: period)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let c = renderer.cgContext
            paperColor.setFill()
            c.fill(CGRect(origin: .zero,size: size))
            // Move the ruling with the stock, including the strip rolled over the platen.
            let pitch = TrialPaperView.lineHeight
            UIColor(skinHex: "737A80")!.withAlphaComponent(0.19).setFill()
            for line in 0..<5 {
                c.fill(CGRect(x: 0, y: first + CGFloat(line) * pitch, width: size.width, height: 0.43))
            }
            UIColor(skinHex: "B76446")!.withAlphaComponent(0.36).setFill()
            let margin = min(34, size.width * 0.093)
            for (offset, width) in [(CGFloat(0), CGFloat(0.74)), (2, 0.29)] {
                c.fill(CGRect(x: margin + offset, y: 0, width: width, height: period))
            }
            var seed: UInt32 = 137
            func sample() -> CGFloat {
                seed = seed &* 1664525 &+ 1013904223
                return CGFloat(seed) / CGFloat(UInt32.max)
            }
            (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.032).setFill()
            for _ in 0..<Int(size.width * period / 5) {
                c.fill(CGRect(x: sample()*size.width,y: sample()*period,width: 0.7,height: 0.5))
            }
        }
    }

    func update(text: UITextView, offset: CGFloat, inkChanged: Bool) {
        guard let tile, offset.isFinite else { return }
        // The grain moves with the paper and repeats vertically.
        let phase = offset - floor(offset / period) * period
        stock.transform = CGAffineTransform(translationX: 0,y: -phase)
        guard !isHidden, let top = bands.first?.source.minY else { return }
        let changesSource = patch == nil || sourceView !== text || inkChanged ||
            offset + top < patchStart || offset + radius > patchStart + patchHeight
        if changesSource {
            sourceView = text
            patchStart = floor((offset + top - 32) / 128) * 128
            let format = UIGraphicsImageRendererFormat()
            format.scale = traitCollection.displayScale
            format.opaque = true
            let size = CGSize(width: bounds.width, height: patchHeight)
            patch = UIGraphicsImageRenderer(size: size,format: format).image { renderer in
                let c = renderer.cgContext
                c.translateBy(x: 0, y: -patchStart)
                let first = floor(patchStart / period) * period
                for y in stride(from: first, to: patchStart + patchHeight, by: period) {
                    tile.draw(at: CGPoint(x: 0,y: y))
                }
                let inset = text.textContainerInset
                let area = CGRect(x: 0,y: patchStart-inset.top,width: bounds.width,height: patchHeight)
                let manager = text.layoutManager
                let range = manager.glyphRange(forBoundingRect: area, in: text.textContainer)
                // Offscreen TextKit drawing otherwise inherits the process's appearance.
                // The keyboard window can override it independently of the system setting.
                text.traitCollection.performAsCurrent {
                    WorkbenchStyle.paperInk.resolvedColor(with: text.traitCollection).setFill()
                    manager.drawGlyphs(forGlyphRange: range, at: CGPoint(x: inset.left,y: inset.top))
                }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for band in bands {
            if changesSource { band.layer.contents = patch?.cgImage }
            band.layer.contentsRect = CGRect(x: 0,y: (offset+band.source.minY-patchStart)/patchHeight,
                                             width: 1,height: band.source.height/patchHeight)
        }
        CATransaction.commit()
    }
}
