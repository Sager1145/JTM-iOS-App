import MapKit
import UIKit

/// Always shows the 1-based index, name, stop type, and time. No callout.
final class DraftStopAnnotationView: MKAnnotationView {
    private let bubble = UILabel()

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
            if let item = view.annotation as? DraftStopAnnotation { view.configure(item) }
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ item: DraftStopAnnotation) {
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
    }
}
