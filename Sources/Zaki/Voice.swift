import AVFoundation
import Speech

/// Microphone to text, using Apple's on-device recognizer when the language has one.
final class Listener {
    var onPartial: (String) -> Void = { _ in }
    var onLevel: (Double) -> Void = { _ in }
    /// Called once per session on the main thread; an empty string means nothing was heard.
    var onDone: (String) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var heard = ""
    private var silence: Timer?
    private var generation = 0
    private(set) var active = false

    /// `autoStop` ends the session after a pause; push-to-talk ends it on key release instead.
    func start(locale: String, autoStop: Bool) {
        guard !active else { return }
        active = true
        generation += 1
        let mine = generation
        SFSpeechRecognizer.requestAuthorization { status in
            AVCaptureDevice.requestAccess(for: .audio) { mic in
                DispatchQueue.main.async {
                    guard self.active, self.generation == mine else { return }
                    guard status == .authorized, mic else {
                        self.active = false
                        self.onProblem("I need Microphone and Speech Recognition access. Turn both on for Zaki in System Settings, Privacy & Security.")
                        return
                    }
                    self.begin(locale: locale, autoStop: autoStop, mine: mine)
                }
            }
        }
    }

    private func begin(locale: String, autoStop: Bool, mine: Int) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.isAvailable else {
            active = false
            onProblem("Speech recognition isn't available for this language right now.")
            return
        }
        heard = ""
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request = req

        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            active = false
            onProblem("I can't find a microphone.")
            return
        }
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            req.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let level = min(1, Double((sum / Float(buffer.frameLength)).squareRoot()) * 9)
            DispatchQueue.main.async { self?.onLevel(level) }
        }
        do { engine.prepare(); try engine.start() } catch {
            node.removeTap(onBus: 0)
            active = false
            onProblem("The microphone wouldn't start: \(error.localizedDescription)")
            return
        }
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let ended = result?.isFinal == true || error != nil
            DispatchQueue.main.async {
                guard let self, self.active, self.generation == mine else { return }
                if let text, !text.isEmpty {
                    self.heard = text
                    self.onPartial(text)
                    if autoStop { self.arm(1.6) }
                }
                if ended { self.complete() }
            }
        }
        if autoStop { arm(7) }
    }

    private func arm(_ seconds: Double) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.finish() }
    }

    /// Stop recording and deliver the text once the recognizer has caught up.
    func finish() {
        guard active else { return }
        stopAudio()
        request?.endAudio()
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if self.active, self.generation == mine { self.complete() }
        }
    }

    func cancel() {
        guard active else { return }
        active = false
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
    }

    private func complete() {
        active = false
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        onDone(heard.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func stopAudio() {
        silence?.invalidate()
        silence = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }
}

/// Reads a streaming reply aloud, sentence by sentence.
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    var onChange: (Bool) -> Void = { _ in }
    /// Fires as each word starts, to move the mouth.
    var onWord: () -> Void = {}
    private let synth = AVSpeechSynthesizer()
    private var chunker = SentenceChunker()
    private var pending = Set<ObjectIdentifier>()

    override init() {
        super.init()
        synth.delegate = self
    }

    func feed(_ delta: String) { chunker.feed(delta).forEach(say) }
    func flush() { if let rest = chunker.flush() { say(rest) } }

    func stop() {
        chunker = SentenceChunker()
        pending.removeAll()
        synth.stopSpeaking(at: .immediate)
        onChange(false)
    }

    private func say(_ sentence: String) {
        let clean = SentenceChunker.spoken(sentence)
        guard clean.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        let u = AVSpeechUtterance(string: clean)
        let arabic = clean.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) }
        u.voice = Self.voice(arabic ? "ar" : "en")
        u.rate = arabic ? 0.48 : 0.52
        u.pitchMultiplier = 1.12
        pending.insert(ObjectIdentifier(u))
        synth.speak(u)
    }

    private static var voices: [String: AVSpeechSynthesisVoice] = [:]
    /// The best voice installed for the language: premium, then enhanced, then the system default.
    private static func voice(_ language: String) -> AVSpeechSynthesisVoice? {
        if let v = voices[language] { return v }
        let better = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) && $0.quality != .default }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        let v = better ?? AVSpeechSynthesisVoice(language: language == "ar" ? "ar-001" : "en-US")
            ?? AVSpeechSynthesisVoice(language: "ar-SA")
        voices[language] = v
        return v
    }

    private func ended(_ u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async {
            if self.pending.remove(id) != nil, self.pending.isEmpty { self.onChange(false) }
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { if self.pending.contains(id) { self.onChange(true) } }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { ended(u) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { ended(u) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.onWord() }
    }
}

struct SentenceChunker {
    private var buffer = ""
    private var inCode = false

    mutating func feed(_ delta: String) -> [String] {
        buffer += delta
        var out: [String] = []
        while let cut = nextCut() {
            take(String(buffer[..<cut]), into: &out)
            buffer = String(buffer[cut...])
        }
        return out
    }

    mutating func flush() -> String? {
        var out: [String] = []
        take(buffer, into: &out)
        buffer = ""
        inCode = false
        return out.first
    }

    /// A sentence ends at a newline, or at punctuation followed by whitespace.
    private func nextCut() -> String.Index? {
        var i = buffer.startIndex
        while i < buffer.endIndex {
            let next = buffer.index(after: i)
            if buffer[i].isNewline { return next }
            if ".!?؟".contains(buffer[i]), next < buffer.endIndex, buffer[next].isWhitespace { return next }
            i = next
        }
        return nil
    }

    private mutating func take(_ piece: String, into out: inout [String]) {
        let t = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") { inCode.toggle(); return }
        if !inCode, !t.isEmpty { out.append(t) }
    }

    /// Drops markdown marks and turns links into their label.
    static func spoken(_ s: String) -> String {
        s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"https?://\S+"#, with: "a link", options: .regularExpression)
            .replacingOccurrences(of: #"^\s*(#+|[-*•])\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[*`]"#, with: "", options: .regularExpression)
    }
}
