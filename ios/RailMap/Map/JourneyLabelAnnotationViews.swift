import MapKit
import UIKit

/// Always shows the 1-based index, name, stop type, and time. No callout.
final class DraftStopAnnotationView: MKAnnotationView {
    private let bubble = UILabel()
    var onSizeChange: (() -> Void)?

    override func prepareForReuse() {
        super.prepareForReuse()
        onSizeChange = nil
        isHidden = false
        centerOffset = .zero
    }

    /// First try the original above-pin position, then the other sides.
    /// A pair of endpoint bubbles may have to move together in a short window.
    static func placements(
        _ items: [(anchor: CGPoint, size: CGSize, endpoint: Bool)], in area: CGRect
    ) -> [CGRect?] {
        var frames = [CGRect?]()
        let gap: CGFloat = 4
        for item in items {
            let point = item.anchor, size = item.size
            func clamped(_ x: CGFloat, _ y: CGFloat) -> CGRect {
                CGRect(x: min(max(x, area.minX), area.maxX - size.width),
                       y: min(max(y, area.minY), area.maxY - size.height),
                       width: size.width, height: size.height)
            }
            let x = point.x - size.width / 2, y = point.y - size.height / 2
            var candidates = [
                clamped(x, point.y - size.height), clamped(x, point.y + gap),
                clamped(point.x + gap, y), clamped(point.x - gap - size.width, y),
                clamped(x, point.y - 2 * size.height - gap), clamped(x, point.y + size.height + 2 * gap)
            ]
            for case let first? in frames.prefix(2) {
                candidates += [clamped(first.maxX + gap, y), clamped(first.minX - size.width - gap, y),
                               clamped(x, first.maxY + gap), clamped(x, first.minY - size.height - gap)]
            }
            var frame = candidates.first { candidate in
                area.contains(candidate) && !frames.contains { existing in
                    existing?.insetBy(dx: -3, dy: -3).intersects(candidate) == true
                }
            }
            if frame == nil, item.endpoint, frames.count == 1, let first = frames[0] {
                if first.height + gap + size.height <= area.height {
                    frames[0] = first.offsetBy(dx: 0, dy: area.minY - first.minY)
                    frame = clamped(x, area.minY + first.height + gap)
                } else if first.width + gap + size.width <= area.width {
                    frames[0] = first.offsetBy(dx: area.minX - first.minX, dy: 0)
                    frame = clamped(area.minX + first.width + gap, y)
                }
            }
            // If even two endpoints cannot physically fit, still expose both.
            frames.append(frame ?? (item.endpoint ? candidates[0] : nil))
        }
        return frames
    }

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        bubble.numberOfLines = 4
        bubble.font = AppTypographyPolicy.preferredFont(forTextStyle: .caption1)
        bubble.textAlignment = .center
        bubble.textColor = .label
        addSubview(bubble)
        canShowCallout = false
        collisionMode = .none
        backgroundColor = .systemBackground
        layer.cornerRadius = 8
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.cgColor
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: DraftStopAnnotationView, _) in
            if let item = view.annotation as? DraftStopAnnotation {
                view.configure(item)
                view.onSizeChange?()
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ item: DraftStopAnnotation) {
        isHidden = false
        annotation = item
        bubble.font = AppTypographyPolicy.preferredFont(forTextStyle: .caption1)
        bubble.text = "\(item.index)\n\(item.name)\n\(item.stopTypeLabel)\n\(item.timeLabel)"
        let fitted = bubble.sizeThatFits(CGSize(width: 160, height: 220))
        let size = CGSize(width: min(180, ceil(fitted.width) + 16), height: ceil(fitted.height) + 10)
        bounds.size = size
        bubble.frame = bounds.insetBy(dx: 8, dy: 5)
        centerOffset = CGPoint(x: 0, y: -size.height / 2 - CGFloat(item.stackPosition) * (size.height + 4))
        isAccessibilityElement = true
        accessibilityLabel = bubble.text
        accessibilityIdentifier = "draftPin-\(item.stopType)-\(item.index)"
    }
}
