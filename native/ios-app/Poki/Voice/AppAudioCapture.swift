#if os(iOS) && canImport(ScreenCaptureKit)
import AVFoundation
import Observation
import UIKit
import ScreenCaptureKit

@available(iOS 27, *)
@MainActor
@Observable
final class AppAudioCapture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate {
    static let shared = AppAudioCapture()

    private struct Capture {
        let stream: SCStream
        let output: AudioOutput?
    }

    private enum State {
        case idle, choosing, starting(Capture), running(Capture), stopping(Capture), failed

        var capture: Capture? {
            switch self {
            case .starting(let capture), .running(let capture), .stopping(let capture): capture
            default: nil
            }
        }
    }

    private var state = State.idle
    private(set) var screen: VoiceScreenOutput?
    private(set) var screenFailed = false
    private(set) var screenUses = 0

    func usedScreen() { screenUses += 1 }
    @ObservationIgnored private var lockWatch: Task<Void, Never>?
    @ObservationIgnored private var onScreenStopped: (() -> Void)?

    var runningScreen: VoiceScreenOutput? {
        guard case .running = state else { return nil }
        return screen
    }

    func chooseScreen(onStopped: @escaping () -> Void) {
        guard !isTransitioning, state.capture == nil, screen == nil else { return }
        let bounds = UIScreen.main.bounds
        screen = VoiceScreenOutput(size: bounds.size)
        screenUses = 0
        screenFailed = false
        onScreenStopped = onStopped
        NotificationCenter.default.addObserver(self, selector: #selector(protectedDataUnavailable),
            name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        presentPicker()
    }

    @objc private func protectedDataUnavailable() {
        stopScreen()
    }

    func stopScreen(endVoice: Bool = true) {
        guard let screen else { return }
        let notify = endVoice && runningScreen != nil ? onScreenStopped : nil
        onScreenStopped = nil
        screen.clear()
        if case .choosing = state {
            finish(.idle)
        } else if let capture = state.capture {
            if case .stopping = state { return }
            stopStream(capture)
        }
        notify?()
    }

    var isTransitioning: Bool {
        switch state {
        case .choosing, .starting, .stopping: true
        default: false
        }
    }

    var didFail: Bool { if case .failed = state { true } else { false } }

    var buffer: AppAudioBuffer? {
        guard case .running(let capture) = state else { return nil }
        return capture.output?.buffer
    }

    func choose() {
        guard !isTransitioning, state.capture == nil, screen == nil else { return }
        screenFailed = false
        presentPicker()
    }

    private func presentPicker() {
        let picker = SCContentSharingPicker.shared
        guard picker.isAvailable else { finish(.failed); return }
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        configuration.showsCameraControl = false
        picker.defaultConfiguration = configuration
        picker.add(self)
        state = .choosing
        picker.isActive = true
        picker.present(using: .display)
    }

    func stop() {
        guard case .running(let capture) = state else { return }
        guard let output = capture.output else { return }
        output.buffer.stop()
        stopStream(capture)
    }

    private func stopStream(_ capture: Capture) {
        state = .stopping(capture)
        Task {
            do {
                try await capture.stream.stopCapture()
                if state.capture?.stream === capture.stream { finish(.idle) }
            } catch {
                if state.capture?.stream === capture.stream { finish(.failed) }
            }
        }
    }

    private func start(_ filter: SCContentFilter) async {
        guard case .choosing = state else { return }
        guard filter.style == .display else { finish(.failed); return }
        let config = SCStreamConfiguration()
        let output: AudioOutput?
        if let screen {
            config.capturesAudio = false
            config.width = Int(screen.size.width * 2)
            config.height = Int(screen.size.height * 2)
            config.minimumFrameInterval = CMTime(value: 1, timescale: 2)
            output = nil
        } else {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = AppAudioBuffer.sampleRate
            config.channelCount = 1
            output = AudioOutput()
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        let capture = Capture(stream: stream, output: output)
        state = .starting(capture)
        do {
            if let screen {
                try stream.addStreamOutput(screen, type: .screen, sampleHandlerQueue: screen.queue)
            } else if let output {
                try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
            }
            try await stream.startCapture()
            guard case .starting(let pending) = state, pending.stream === stream else {
                try? await stream.stopCapture()
                return
            }
            state = .running(capture)
            if screen != nil {
                // iOS can stop delivering frames as soon as the display locks.
                lockWatch = Task { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                        guard let self, let output = self.runningScreen else { return }
                        if PKInProcess.shared().screenLocked() {
                            self.stopScreen()
                            return
                        }
                        output.expire()
                    }
                }
            }
        } catch {
            if state.capture?.stream === stream { finish(.failed) }
        }
    }

    private func finish(_ next: State) {
        lockWatch?.cancel()
        lockWatch = nil
        let notify = runningScreen != nil ? onScreenStopped : nil
        onScreenStopped = nil
        if let screen {
            screen.clear()
            NotificationCenter.default.removeObserver(self, name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
            if case .failed = next { screenFailed = true }
            self.screen = nil
        }
        state.capture?.output?.buffer.stop()
        state = next
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        notify?()
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in
            if case .choosing = state { finish(.idle) }
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        guard stream == nil else { return }
        Task { @MainActor in await start(filter) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in
            if case .choosing = state { finish(.failed) }
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard state.capture?.stream === stream else { return }
            let expected = (error as? SCStreamError)?.code == .userStopped
            if case .stopping = state { finish(.idle) }
            else { finish(expected ? .idle : .failed) }
        }
    }

    private final class AudioOutput: NSObject, SCStreamOutput {
        let queue = DispatchQueue(label: "Poki.AppAudioCapture")
        let buffer = AppAudioBuffer()
        private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(AppAudioBuffer.sampleRate),
                                                 channels: 1, interleaved: true)!
        private var converter: AVAudioConverter?

        func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .audio, let description = sample.formatDescription,
                  let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description),
                  let format = AVAudioFormat(streamDescription: stream),
                  sample.numSamples > 0, sample.numSamples <= Int(format.sampleRate),
                  let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sample.numSamples))
            else { return }
            input.frameLength = input.frameCapacity
            guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(input.frameLength),
                                                              into: input.mutableAudioBufferList) == noErr else { return }

            if converter?.inputFormat != format { converter = AVAudioConverter(from: format, to: outputFormat) }
            let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * outputFormat.sampleRate / format.sampleRate)) + 64
            guard let converter, let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
            var supplied = false
            let status = converter.convert(to: output, error: nil) { _, status in
                status.pointee = supplied ? .noDataNow : .haveData
                defer { supplied = true }
                return supplied ? nil : input
            }
            guard status != .error, let samples = output.int16ChannelData?.pointee else { return }
            buffer.append(Data(bytes: samples, count: Int(output.frameLength) * MemoryLayout<Int16>.size))
        }
    }
}
#endif
