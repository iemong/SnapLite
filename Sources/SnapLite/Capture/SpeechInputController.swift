@preconcurrency import AVFoundation
import Foundation
@preconcurrency import Speech

final class SpeechInputController {
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private(set) var isRecording = false

    var onTranscript: ((String) -> Void)?
    var onStateChange: ((Bool, String) -> Void)?
    var onError: ((String) -> Void)?

    deinit {
        stop()
    }

    func start(localeIdentifier: String = "ja-JP") {
        guard !isRecording else {
            return
        }
        onStateChange?(false, "音声入力の権限を確認しています…")

        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            guard let self else {
                return
            }
            guard speechStatus == .authorized else {
                DispatchQueue.main.async {
                    self.onStateChange?(false, "音声認識が許可されていません")
                    self.onError?("システム設定 → プライバシーとセキュリティ → 音声認識 で SnapLite を許可してください。")
                }
                return
            }

            AVCaptureDevice.requestAccess(for: .audio) { [weak self] micGranted in
                DispatchQueue.main.async {
                    guard let self else {
                        return
                    }
                    guard micGranted else {
                        self.onStateChange?(false, "マイクが許可されていません")
                        self.onError?("システム設定 → プライバシーとセキュリティ → マイク で SnapLite を許可してください。")
                        return
                    }
                    self.beginSession(localeIdentifier: localeIdentifier)
                }
            }
        }
    }

    func stop() {
        guard isRecording || audioEngine.isRunning else {
            return
        }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
        onStateChange?(false, "音声入力を停止しました")
    }

    private func beginSession(localeIdentifier: String) {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
            ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            onStateChange?(false, "音声認識を利用できません")
            onError?("現在の環境では音声認識エンジンを利用できません。")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            recognitionRequest = nil
            onStateChange?(false, "マイクを開始できませんでした")
            onError?(error.localizedDescription)
            return
        }

        isRecording = true
        let modeText = request.requiresOnDeviceRecognition ? "オンデバイス認識中…" : "音声認識中…"
        onStateChange?(true, modeText)

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                if let result {
                    self.onTranscript?(result.bestTranscription.formattedString)
                    if result.isFinal {
                        self.finishGracefully()
                    }
                }
                if let error, self.isRecording {
                    self.finishGracefully()
                    let nsError = error as NSError
                    // Ignore cancellation noise when user stops manually.
                    if nsError.code != 216 && nsError.code != 1110 {
                        self.onError?(error.localizedDescription)
                    }
                }
            }
        }
    }

    private func finishGracefully() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
        onStateChange?(false, "音声入力が完了しました")
    }
}
