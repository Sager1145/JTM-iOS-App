import SwiftUI
import UIKit

/// The share picture in a system `UIScrollView`: two-finger pinch on iPhone
/// and iPad, the trackpad pinch on Mac Catalyst, and the system's own elastic
/// stretch and bounce past the smallest and largest size.
struct SharePreviewZoom: UIViewRepresentable {
    let image: UIImage
    let accessibilityLabel: String
    let accessibilityValue: String

    func makeUIView(context: Context) -> SharePreviewScrollView {
        let view = SharePreviewScrollView()
        update(view)
        return view
    }

    func updateUIView(_ view: SharePreviewScrollView, context: Context) {
        update(view)
    }

    private func update(_ view: SharePreviewScrollView) {
        view.setImage(image)
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "sharePreviewZoom"
        view.accessibilityLabel = accessibilityLabel
        view.accessibilityValue = accessibilityValue
        view.accessibilityTraits = .image
    }
}

final class SharePreviewScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var laidOutSize: CGSize = .zero
    private var isConfigured = false
    private var isReconfiguring = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        backgroundColor = .clear
        bounces = true
        bouncesZoom = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        imageView.layer.minificationFilter = .trilinear
        addSubview(imageView)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A same-size image replaces the bitmap in place and keeps the zoom; a
    /// different size starts over at its own opening scale.
    func setImage(_ image: UIImage) {
        guard imageView.image !== image else { return }
        if let current = imageView.image, current.size == image.size {
            imageView.image = image
            return
        }
        zoomScale = 1
        imageView.image = image
        imageView.frame = CGRect(origin: .zero, size: image.size)
        contentSize = image.size
        isConfigured = false
        laidOutSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        if !isReconfiguring, bounds.size != laidOutSize, imageView.image != nil {
            reconfigure()
        }
        super.layoutSubviews()
        centerContent()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerContent() }

    /// Keeps a picture smaller than the viewport centred, including while it
    /// is stretched below the minimum, so nothing moves when the bounce ends.
    private func centerContent() {
        let content = contentSize
        let center = CGPoint(
            x: content.width / 2 + max((bounds.width - content.width) / 2, 0),
            y: content.height / 2 + max((bounds.height - content.height) / 2, 0))
        if imageView.center != center { imageView.center = center }
    }

    private func reconfigure() {
        guard let image = imageView.image, image.size.width > 0, image.size.height > 0,
              bounds.width > 0, bounds.height > 0 else { return }
        isReconfiguring = true
        defer { isReconfiguring = false }
        let size = image.size
        let oldBounds = laidOutSize
        laidOutSize = bounds.size

        let atFit = !isConfigured || zoomScale <= minimumZoomScale * 1.001
        let relative = minimumZoomScale > 0 ? zoomScale / minimumZoomScale : 1
        let anchor = isConfigured && oldBounds.width > 0
            ? imageView.convert(CGPoint(x: contentOffset.x + oldBounds.width / 2,
                                        y: contentOffset.y + oldBounds.height / 2), from: self)
            : .zero

        let fitWidth = bounds.width / size.width
        let fit = min(fitWidth, bounds.height / size.height)
        let pixelScale = image.scale / max(traitCollection.displayScale, 1)
        // Tall timelines open at reading width. Leave room to pinch in from
        // there even when the whole timeline fits only at a tiny scale.
        let opening = fit < fitWidth * 0.5 ? fitWidth : fit
        let maximum = max(opening * 4, pixelScale)
        maximumZoomScale = maximum
        minimumZoomScale = fit

        let target: CGFloat
        if !isConfigured {
            target = opening
        } else if atFit {
            target = fit
        } else {
            target = min(max(fit * relative, fit), maximum)
        }
        zoomScale = target

        var offset = CGPoint.zero
        if isConfigured, !atFit {
            offset = CGPoint(x: anchor.x * target - bounds.width / 2,
                             y: anchor.y * target - bounds.height / 2)
        }
        let content = contentSize
        offset.x = content.width > bounds.width ? min(max(offset.x, 0), content.width - bounds.width) : 0
        offset.y = content.height > bounds.height ? min(max(offset.y, 0), content.height - bounds.height) : 0
        contentOffset = offset
        isConfigured = true
    }
}
