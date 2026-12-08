import AVFoundation
import ScreenCaptureKit
import SnapLiteCore

// start/finish are called serially by the main-thread controller. Sample/writer
// mutation after startCapture is confined to queue; UI callbacks dispatch to main.
final class RegionRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.SnapLite.video")
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var firstTime: CMTime?
    private var lastSample: CMSampleBuffer?
    private var stopping = false

    var onFailure: ((Error) -> Void)?
    var onFirstFrame: (() -> Void)?

    func start(region: RecordingRegion, url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == region.displayID }) else {
            throw SnapLiteError(message: "選択した画面が見つかりません。範囲を選び直してください。")
        }

        // Exclude every SnapLite window, including the selection border and floating controls.
        let ownApps = content.applications.filter {
            $0.processID == ProcessInfo.processInfo.processIdentifier
        }
        guard !ownApps.isEmpty else {
            throw SnapLiteError(message: "操作パネルの除外設定に失敗しました。アプリを再起動してください。")
        }

        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = region.sourceRect
        config.width = Int(region.outputSize.width)
        config.height = Int(region.outputSize.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 5
        config.showsCursor = true
        config.capturesAudio = false
        config.pixelFormat = kCVPixelFormatType_32BGRA

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: config.width,
                AVVideoHeightKey: config.height,
            ]
        )
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else {
            throw SnapLiteError(message: "録画エンコーダーを準備できませんでした")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? SnapLiteError(message: "録画ファイルを作成できませんでした")
        }

        self.writer = writer
        self.input = input

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)

        do {
            try await stream.startCapture()
        } catch {
            writer.cancelWriting()
            self.stream = nil
            throw error
        }
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
              !stopping,
              sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(
                  sampleBuffer,
                  createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue,
              let writer,
              let input
        else {
            return
        }

        if firstTime == nil {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            firstTime = pts
            writer.startSession(atSourceTime: pts)
            DispatchQueue.main.async { [weak self] in
                self?.onFirstFrame?()
            }
        }

        guard writer.status == .writing else {
            fail(writer.error ?? SnapLiteError(message: "録画データの書き込みが停止しました"))
            return
        }

        if input.isReadyForMoreMediaData {
            if input.append(sampleBuffer) {
                lastSample = sampleBuffer
            } else {
                fail(writer.error ?? SnapLiteError(message: "録画データを書き込めませんでした"))
            }
        }
    }

    private func fail(_ error: Error) {
        guard !stopping else {
            return
        }
        stopping = true
        DispatchQueue.main.async { [weak self] in
            self?.onFailure?(error)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async {
            self.fail(error)
        }
    }

    func finish() async throws {
        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                self.stopping = true
                guard let writer = self.writer, let input = self.input, let first = self.firstTime else {
                    self.writer?.cancelWriting()
                    continuation.resume(
                        throwing: SnapLiteError(message: "映像を取得できませんでした。画面収録の許可を確認してください。")
                    )
                    return
                }
                guard writer.status == .writing else {
                    continuation.resume(
                        throwing: writer.error ?? SnapLiteError(message: "録画に失敗しました")
                    )
                    return
                }

                // Hold the last frame until stop even when the selected content stays static.
                let end = CMClockGetTime(CMClockGetHostTimeClock())
                if let last = self.lastSample,
                   input.isReadyForMoreMediaData,
                   end > CMSampleBufferGetPresentationTimeStamp(last)
                {
                    var timing = CMSampleTimingInfo(
                        duration: CMTime(value: 1, timescale: 30),
                        presentationTimeStamp: end,
                        decodeTimeStamp: .invalid
                    )
                    var tail: CMSampleBuffer?
                    let copyStatus = CMSampleBufferCreateCopyWithNewTiming(
                        allocator: kCFAllocatorDefault,
                        sampleBuffer: last,
                        sampleTimingEntryCount: 1,
                        sampleTimingArray: &timing,
                        sampleBufferOut: &tail
                    )
                    if copyStatus == noErr, let tail {
                        _ = input.append(tail)
                    }
                }

                writer.endSession(atSourceTime: max(end, first + CMTime(value: 1, timescale: 30)))
                input.markAsFinished()
                writer.finishWriting {
                    if writer.status == .completed {
                        continuation.resume()
                    } else {
                        continuation.resume(
                            throwing: writer.error ?? SnapLiteError(message: "録画ファイルを完成できませんでした")
                        )
                    }
                }
            }
        }
    }
}
