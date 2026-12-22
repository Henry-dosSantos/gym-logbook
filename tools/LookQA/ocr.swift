// Reads each picture and prints any line of text that ends in, or contains, "...": text that was cut short.
import AppKit
import Vision

for path in CommandLine.arguments.dropFirst() {
    guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try? VNImageRequestHandler(cgImage: image).perform([request])
    for found in request.results ?? [] {
        guard let text = found.topCandidates(1).first?.string else { continue }
        if (text.contains("...") || text.contains("\u{2026}") || text.contains("..")), text.contains(where: \.isLetter) {
            print("QA DOTS \((path as NSString).lastPathComponent): \(text)")
        }
    }
}
