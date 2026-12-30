import Foundation
import PokiCore

#if os(iOS) && canImport(ScreenCaptureKit)
import ScreenCaptureKit
import CoreImage
import CoreMedia
import ImageIO
import UIKit

@available(iOS 27, *)
final class VoiceScreenOutput: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "Poki.VoiceScreen", qos: .utility)
    let size: CGSize
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colors = CGColorSpaceCreateDeviceRGB()
    private var lastCapture = -TimeInterval.infinity
    private var lastCheck = -TimeInterval.infinity
    @MainActor private(set) var frames = VoiceScreenFrames()

    init(size: CGSize) {
        self.size = size
    }

    @MainActor func expire() {
        frames.expire(at: ProcessInfo.processInfo.systemUptime)
    }

    @MainActor func clear() {
        frames.invalidate(at: ProcessInfo.processInfo.systemUptime)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // The iPhoneOS 27.2 SDK does not offer minimumFrameInterval. Drop extra
        // callbacks before checking the foreground app, scaling or encoding pixels.
        guard now - lastCheck >= VoiceScreenFrames.interval else { return }
        lastCheck = now
        if PKInProcess.shared().screenLocked() {
            Task { @MainActor [weak self] in
                if let self, AppAudioCapture.shared.screen === self { AppAudioCapture.shared.stopScreen() }
            }
            return
        }

        if let metadata = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
            as? [[SCStreamFrameInfo: Any]], let raw = metadata.first?[.status] as? Int,
           raw != SCFrameStatus.complete.rawValue {
            if raw != SCFrameStatus.idle.rawValue { invalidate(now) }
            return
        }
        let pts = sample.presentationTimeStamp.seconds
        let delay = CMClockGetTime(CMClockGetHostTimeClock()).seconds - pts
        guard delay.isFinite, delay >= -0.05, delay < VoiceScreenFrames.maxAge,
              sample.isValid, CMSampleBufferDataIsReady(sample), let buffer = sample.imageBuffer else {
            invalidate(now)
            return
        }
        let captured = now - max(0, delay)
        guard captured > lastCapture else { return }
        lastCapture = captured
        let image = CIImage(cvPixelBuffer: buffer)
        let extent = image.extent
        let target = (extent.width > extent.height) == (size.width > size.height)
            ? size : CGSize(width: size.height, height: size.width)
        let sx = target.width / extent.width, sy = target.height / extent.height
        guard sx.isFinite, sy.isFinite, abs(sx / sy - 1) < 0.015,
              let bundle = PKInProcess.shared().sharedScreenBundle() else {
            invalidate(now)
            return
        }

        let scaled = image.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: CGRect(origin: .zero, size: target))
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = context.jpegRepresentation(of: scaled, colorSpace: colors, options: [quality: 0.72]) else {
            invalidate(now)
            return
        }
        Task { @MainActor [weak self] in
            guard let self, AppAudioCapture.shared.runningScreen === self, !PKInProcess.shared().screenLocked() else { return }
            self.frames.insert(jpeg, width: Int(target.width), height: Int(target.height), bundle: bundle,
                               captured: captured, now: ProcessInfo.processInfo.systemUptime)
        }
    }

    private func invalidate(_ time: TimeInterval) {
        Task { @MainActor [weak self] in
            self?.frames.invalidate(at: time)
        }
    }
}
#endif

@MainActor
enum VoiceScreenSharing {
    static var revision: VoiceScreenFrames.Revision {
        #if os(iOS) && canImport(ScreenCaptureKit)
        if #available(iOS 27, *), AppAudioCapture.shared.screen != nil {
            return AppAudioCapture.shared.runningScreen?.frames.revision(at: ProcessInfo.processInfo.systemUptime) ?? .waiting
        }
        #endif
        return .off
    }

    static func endSession() {
        #if os(iOS) && canImport(ScreenCaptureKit)
        if #available(iOS 27, *) { AppAudioCapture.shared.stopScreen(endVoice: false) }
        #endif
    }

    /// Always run the existing tool for authorization and current controls. The optional JPEG
    /// is visual context only, never evidence for a tap, an approval, or a completed action.
    static func read(_ name: String, arguments: String,
                     perform: @MainActor (String) async -> ToolResult) async -> ToolResult {
        #if os(iOS) && canImport(ScreenCaptureKit)
        if #available(iOS 27, *), let output = AppAudioCapture.shared.runningScreen {
            guard name == "look" else {
                output.clear()
                defer { output.clear() }
                return await perform(arguments)
            }
            let token = revision
            let tree: String?
            if case .ready = token {
                tree = VoiceScreenFrames.treeArguments(arguments)
            } else {
                tree = nil
            }
            var answer = await perform(tree ?? arguments)
            guard !Task.isCancelled, AppAudioCapture.shared.runningScreen === output,
                  !PKInProcess.shared().screenLocked() else {
                answer.jpeg = nil
                answer.png = nil
                answer.isError = true
                answer.text = "Screen sharing ended or the phone locked."
                return answer
            }
            guard tree != nil, !answer.isError, !answer.waitingForOwner, !answer.manualUnlockRequired,
                  !answer.automationAuthorizationDeclined, !answer.screenshotIsStale,
                  !VoicePhoneResult.detectWaitingForOwner(in: answer.text),
                  let size = answer.voiceFrameSize else { return answer }
            let now = ProcessInfo.processInfo.systemUptime
            guard let frame = output.frames.matching(token, bundle: answer.readApp, width: size.width,
                                                     height: size.height, now: now) else { return answer }
            AppAudioCapture.shared.usedScreen()
            answer.jpeg = frame.jpeg
            answer.pictureQuality = 0.72
            answer.evidenceSourceAt = Date().addingTimeInterval(frame.captured - now)
            answer.text = answer.text.replacingOccurrences(of: "\npicture: left out (picture: false)", with: "")
            answer.text += "\nscreenshot: shared display, 1 px = 1 screen point. Prefer current numbered controls."
            return answer
        }
        #endif
        return await perform(arguments)
    }
}
