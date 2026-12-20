import SwiftUI
import UIKit

/// The share picture in a system `UIScrollView`: two-finger pinch on iPhone
/// and iPad, the trackpad pinch on Mac Catalyst, and the system's own elastic
/// stretch and bounce past the smallest and largest size.
struct SharePreviewZoom<Card: View>: UIViewRepresentable {
    let image: UIImage?
    let canvas: CGSize
    let card: Card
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
        if let image {
            view.setImage(image, canvas: canvas)
        } else {
            view.setLiveCard(card, size: canvas)
        }
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "sharePreviewZoom"
        view.accessibilityLabel = accessibilityLabel
        view.accessibilityValue = accessibilityValue
        view.accessibilityTraits = .image
    }
}

final class SharePreviewScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var liveCard: (UIView & UIContentView)?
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

    /// A cold tap is interactive immediately. When the export-quality bitmap
    /// arrives it replaces the hosted card inside the same zoom target.
    func setLiveCard<Card: View>(_ card: Card, size: CGSize) {
        let config = UIHostingConfiguration {
            card.frame(width: size.width, height: size.height)
                .dynamicTypeSize(AppTypographyPolicy.supportedSizes)
        }.margins(.all, 0)
        if let liveCard {
            liveCard.configuration = config
        } else {
            let view = config.makeContentView()
            imageView.addSubview(view)
            liveCard = view
        }
        imageView.image = nil
        configureCanvas(size)
        liveCard?.frame = imageView.bounds
    }

    func setImage(_ image: UIImage, canvas: CGSize? = nil) {
        guard imageView.image !== image else { return }
        liveCard?.removeFromSuperview()
        liveCard = nil
        imageView.image = image
        // The raster cap can round pixel dimensions on very tall posters.
        // Continue using the live card's point dimensions through the swap.
        configureCanvas(canvas ?? image.size)
    }

    private func configureCanvas(_ size: CGSize) {
        guard imageView.bounds.size != size else { return }
        // The old fit range may exclude 1. Reset the transform before
        // assigning a new intrinsic frame, including after a deep pinch.
        isReconfiguring = true
        minimumZoomScale = min(1, minimumZoomScale)
        maximumZoomScale = max(1, maximumZoomScale)
        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        isConfigured = false
        laidOutSize = .zero
        isReconfiguring = false
        setNeedsLayout()
    }

    override func layoutSubviews() {
        if !isReconfiguring, bounds.size != laidOutSize, !imageView.bounds.isEmpty {
            reconfigure()
        }
        super.layoutSubviews()
        centerContent()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    #if DEBUG
    private let reportZoom = ProcessInfo.processInfo.arguments.contains("-probeShareZoom")
    private var exceededMaximum = false
    private var exceededMinimum = false

    override var accessibilityValue: String? {
        get {
            guard reportZoom else { return super.accessibilityValue }
            return "\(zoomScale)|\(minimumZoomScale)|\(maximumZoomScale)|\(exceededMaximum)|\(exceededMinimum)|\(super.accessibilityValue ?? "")"
        }
        set { super.accessibilityValue = newValue }
    }
    #endif

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        #if DEBUG
        if reportZoom, !isReconfiguring {
            exceededMaximum = exceededMaximum || zoomScale > maximumZoomScale + 0.001
            exceededMinimum = exceededMinimum || zoomScale < minimumZoomScale - 0.001
        }
        #endif
    }

    /// Keeps a picture smaller than the viewport centred, including while it
    /// is stretched below the minimum, so nothing moves when the bounce ends.
    private func centerContent() {
        let content = contentSize
        let center = CGPoint(
            x: content.width / 2 + max((bounds.width - content.width) / 2, 0),
            y: content.height / 2 + max((bounds.height - content.height) / 2, 0))
        if imageView.center != center { imageView.center = center }
    }

    // Share the opening geometry with the live card shown during rasterization.
    static func openingScale(image: CGSize, viewport: CGSize) -> CGFloat {
        guard image.width > 0, image.height > 0 else { return 1 }
        let width = viewport.width / image.width
        let fit = min(width, viewport.height / image.height)
        return fit < width * 0.5 ? width : fit
    }

    private func reconfigure() {
        guard !imageView.bounds.isEmpty, !bounds.isEmpty else { return }
        isReconfiguring = true
        defer { isReconfiguring = false }
        let size = imageView.bounds.size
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
        let pixelScale = (imageView.image?.scale ?? ShareCardAspect.exportScale) / max(traitCollection.displayScale, 1)
        // Tall timelines open at reading width. Leave room to pinch in from
        // there even when the whole timeline fits only at a tiny scale.
        let opening = Self.openingScale(image: size, viewport: bounds.size)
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
