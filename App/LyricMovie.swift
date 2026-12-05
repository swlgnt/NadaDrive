import AVFoundation
import AVKit
import SwiftUI
import UIKit

// Each frame contains an actual lyric page. The media timestamps let AVPlayer
// display the next page without a timer or a running app at each line boundary.
enum LyricMovie {
    static func write(plan: LyricPlan, style: LyricAppearance, to url: URL) async throws {
        let width = 960, height = 540
        let scale: CGFloat = 3
        let font = style.font(scale: scale)
        let box = CGRect(x: 42, y: 98, width: 876, height: 405)
        let rows = max(1, Int(box.height / ceil(font.lineHeight)) - 1)
        var paging = style
        paging.overflow = .pages // the video frame has a fixed size, so long lines become pages
        let pages = plan.presented(style: paging, width: box.width / scale - 3, rows: rows)
        var frames = pages.lines
        if frames.first?.at != 0 { frames.insert(.init(at: 0, text: "♪"), at: 0) }
        let tail = max(0, plan.duration - 0.002)
        if let last = frames.last, tail > last.at {
            frames.append(.init(at: tail, text: last.text))
        }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAllowFrameReorderingKey: false]
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw LyricsProblem("The lyric video encoder is not available.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? LyricsProblem("Could not prepare the video.") }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw LyricsProblem("Video buffers are not available.") }
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        let currentAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.ink.color(dark: true), .paragraphStyle: para]
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 31, weight: .medium), .foregroundColor: UIColor.lightGray]
        var previousTick: Int64 = -1
        for frame in frames {
            try Task.checkCancellation()
            let tick = Int64((frame.at * 1000).rounded())
            guard tick > previousTick else { continue }
            previousTick = tick
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? LyricsProblem("The encoder stopped.") }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            try autoreleasepool {
                var buffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                    throw LyricsProblem("Could not prepare a lyric page.")
                }
                CVPixelBufferLockBaseAddress(buffer, [])
                do {
                    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                    let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                    guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap) else { throw LyricsProblem("Could not draw the lyrics.") }
                    ctx.setFillColor(UIColor(red: 0.04, green: 0.07, blue: 0.12, alpha: 1).cgColor)
                    ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
                    ctx.translateBy(x: 0, y: CGFloat(height))
                    ctx.scaleBy(x: 1, y: -1)
                    UIGraphicsPushContext(ctx)
                    defer { UIGraphicsPopContext() }
                    (plan.title as NSString).draw(in: CGRect(x: 42, y: 30, width: 876, height: 48), withAttributes: titleAttrs)
                    ((frame.text.isEmpty ? "♪" : frame.text) as NSString).draw(with: box,
                        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: currentAttrs, context: nil)
                }
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: tick, timescale: 1000)) else {
                    throw writer.error ?? LyricsProblem("Could not write a lyric page.")
                }
            }
        }
        writer.endSession(atSourceTime: CMTime(seconds: plan.duration, preferredTimescale: 1000))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? LyricsProblem("The lyric video did not finish.") }
    }
}

struct LyricMovieView: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.updatesNowPlayingInfoCenter = false
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}
