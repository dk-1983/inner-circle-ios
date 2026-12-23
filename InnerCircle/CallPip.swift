import AVKit
import AVFoundation
import WebKit

@MainActor
final class CallPip: NSObject, WKScriptMessageHandler, AVPictureInPictureControllerDelegate {
    private weak var web: WKWebView?
    private var controller: AVPictureInPictureController?
    private var frames: Task<Void, Never>?
    private let display = AVSampleBufferDisplayLayer()

    func bind(_ web: WKWebView) {
        self.web = web
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        let origin = message.frameInfo.securityOrigin
        guard let web, message.webView === web, message.frameInfo.isMainFrame,
              let url = web.url, url.scheme == "https", origin.protocol == "https",
              origin.host.lowercased() == url.host?.lowercased(),
              (origin.port == 0 ? 443 : origin.port) == (url.port ?? 443),
              let state = message.body as? String else { return }
        guard state == "on" else { reset(); return }
        guard controller == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let video = AVPictureInPictureVideoCallViewController()
        video.preferredContentSize = CGSize(width: 320, height: 180)
        video.view.backgroundColor = .black
        let surface = VideoSurface()
        surface.display = display
        surface.frame = video.view.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        display.videoGravity = .resizeAspect
        surface.layer.addSublayer(display)
        video.view.addSubview(surface)
        let source = AVPictureInPictureController.ContentSource(activeVideoCallSourceView: web,
                                                                contentViewController: video)
        let pip = AVPictureInPictureController(contentSource: source)
        pip.delegate = self
        pip.canStartPictureInPictureAutomaticallyFromInline = true
        controller = pip
    }

    func reset() {
        clearFrames()
        controller?.delegate = nil
        controller?.stopPictureInPicture()
        controller = nil
        display.removeFromSuperlayer()
    }

    private func clearFrames() {
        frames?.cancel()
        frames = nil
        display.flushAndRemoveImage()
    }

    func pictureInPictureControllerWillStartPictureInPicture(_ pip: AVPictureInPictureController) {
        guard controller === pip else { return }
        clearFrames()
        frames = Task { [weak self] in
            while !Task.isCancelled {
                guard let web = self?.web else { return }
                let result = try? await web.evaluateJavaScript("window.innerPipFrame?.()")
                guard !Task.isCancelled else { return }
                if let encoded = result as? String, encoded.utf8.count < 524288,
                   let data = Data(base64Encoded: encoded), let image = UIImage(data: data)?.cgImage {
                    self?.show(image)
                } else {
                    self?.display.flushAndRemoveImage()
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pip: AVPictureInPictureController) {
        if controller === pip { clearFrames() }
    }

    func pictureInPictureController(_ pip: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        if controller === pip { clearFrames() }
    }

    func pictureInPictureController(_ pip: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        done(web?.window != nil)
    }

    private func show(_ image: CGImage) {
        let w = image.width, h = image.height
        if display.status == .failed { display.flush() }
        guard w <= 480, h <= 480, display.isReadyForMoreMediaData else { return }
        var storage: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String:Any]] as CFDictionary
        guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attributes, &storage) == kCVReturnSuccess,
              let buffer = storage else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var description: CMVideoFormatDescription?
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        guard context != nil, CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil,
            imageBuffer: buffer, formatDescriptionOut: &description) == noErr, let description,
            CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer,
                formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
            let sample else { return }
        display.enqueue(sample)
    }
}

private final class VideoSurface: UIView {
    weak var display: AVSampleBufferDisplayLayer?
    override func layoutSubviews() {
        super.layoutSubviews()
        display?.frame = bounds
    }
}
