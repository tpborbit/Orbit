import Foundation
import Capacitor
import Speech
import AVFoundation

/// Recordings into text: the iPad's speech recognition, on the device when the language allows. Long
/// recordings are read in pieces of under a minute (the limit for recognition that isn't on the device).
extension OrbitNativePlugin {
    @objc func transcribe(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { call.reject("No audio"); return }
        let type = call.getString("type") ?? "audio/mp4"
        let lang = call.getString("lang") ?? ""
        // the simulator's self-test: never iPadOS's permission prompt (it sits over the notebook and the later steps)
        if SelfTest.on && SFSpeechRecognizer.authorizationStatus() == .notDetermined { call.reject("Not asked in the self-test"); return }
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { call.reject("Speech recognition isn't allowed (Settings › Samut)"); return }
            let locale = lang.isEmpty ? Locale.current : Locale(identifier: lang)
            guard let rec = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(), rec.isAvailable else { call.reject("This language can't be written out on this \(OrbitDevice.name)"); return }
            let ext = type.contains("webm") ? "webm" : type.contains("ogg") ? "ogg" : "m4a"
            let src = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-rec-\(UUID().uuidString).\(ext)")
            do { try data.write(to: src) } catch { call.reject("Couldn't read the recording"); return }
            Task {
                defer { try? FileManager.default.removeItem(at: src) }
                do {
                    let lines = try await OrbitTranscriber.run(src, rec)
                    call.resolve(["lines": lines.map { ["t": $0.0, "text": $0.1] }, "lang": rec.locale.identifier])
                } catch {
                    call.reject(error.localizedDescription)
                }
            }
        }
    }
}

enum OrbitTranscriber {
    /// lines of (ms into the recording, text): a new line after a pause or every ~16 words
    static func run(_ url: URL, _ rec: SFSpeechRecognizer) async throws -> [(Double, String)] {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw NSError(domain: "orbit", code: 1, userInfo: [NSLocalizedDescriptionKey: "The recording is empty"]) }
        let piece = 55.0
        var out: [(Double, String)] = []
        var start = 0.0
        while start < duration {
            let len = min(piece, duration - start)
            let part = try await export(asset, from: start, length: len)
            defer { try? FileManager.default.removeItem(at: part) }
            out += try await recognise(part, rec, offset: start)
            start += piece
        }
        return out
    }

    static func export(_ asset: AVAsset, from: Double, length: Double) async throws -> URL {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-part-\(UUID().uuidString).m4a")
        guard let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw NSError(domain: "orbit", code: 2, userInfo: [NSLocalizedDescriptionKey: "Couldn't read the recording"]) }
        ex.outputURL = out
        ex.outputFileType = .m4a
        ex.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600))
        await ex.export()
        guard ex.status == .completed else { throw ex.error ?? NSError(domain: "orbit", code: 3, userInfo: [NSLocalizedDescriptionKey: "Couldn't read the recording"]) }
        return out
    }

    static func recognise(_ url: URL, _ rec: SFSpeechRecognizer, offset: Double) async throws -> [(Double, String)] {
        let req = SFSpeechURLRecognitionRequest(url: url)
        req.shouldReportPartialResults = false
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        if #available(iOS 16.0, *) { req.addsPunctuation = true }
        let result: SFSpeechRecognitionResult? = try await withCheckedThrowingContinuation { cont in
            var done = false
            rec.recognitionTask(with: req) { r, e in
                guard !done else { return }
                if let r = r, r.isFinal { done = true; cont.resume(returning: r) }
                else if let e = e {
                    done = true
                    // nothing said in this piece: no lines, not a failure
                    if (e as NSError).code == 1110 { cont.resume(returning: nil) } else { cont.resume(throwing: e) }
                }
            }
        }
        guard let segs = result?.bestTranscription.segments, !segs.isEmpty else { return [] }
        var lines: [(Double, String)] = []
        var words: [String] = []
        var lineStart = segs[0].timestamp
        var lastEnd = segs[0].timestamp
        for s in segs {
            if !words.isEmpty && (s.timestamp - lastEnd > 1.2 || words.count >= 16) {
                lines.append(((offset + lineStart) * 1000, words.joined(separator: " ")))
                words = []
                lineStart = s.timestamp
            }
            words.append(s.substring)
            lastEnd = s.timestamp + s.duration
        }
        if !words.isEmpty { lines.append(((offset + lineStart) * 1000, words.joined(separator: " "))) }
        return lines
    }
}
