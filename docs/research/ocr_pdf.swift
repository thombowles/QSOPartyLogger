// Reads a PDF that has no text layer, with the Mac's own text recognition.
// Prints each page's text, one printed row per line, columns three spaces apart.
//
//   swift docs/research/ocr_pdf.swift in.pdf > out.txt
//
// Written for the 2027 NAQP rules, which NCJ published as page images. The
// result is a machine reading: a generator asserts its sentences, and a person
// checks them against the page.
import AppKit
import PDFKit
import Vision

guard CommandLine.arguments.count == 2,
      let document = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else {
    fatalError("usage: swift ocr_pdf.swift in.pdf")
}
for index in 0..<document.pageCount {
    let page = document.page(at: index)!
    let box = page.bounds(for: .mediaBox)
    let scale = 4.0
    let context = CGContext(data: nil, width: Int(box.width * scale), height: Int(box.height * scale),
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: box.width * scale, height: box.height * scale))
    context.scaleBy(x: scale, y: scale)
    page.draw(with: .mediaBox, to: context)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: context.makeImage()!).perform([request])
    var rows: [(y: Double, cells: [(x: Double, text: String)])] = []
    for found in (request.results ?? []).sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
        guard let text = found.topCandidates(1).first?.string else { continue }
        let y = Double(found.boundingBox.midY), cell = (x: Double(found.boundingBox.minX), text: text)
        if let last = rows.last, abs(last.y - y) < 0.004 { rows[rows.count - 1].cells.append(cell) }
        else { rows.append((y, [cell])) }
    }
    print("--- page \(index + 1) ---")
    for row in rows { print(row.cells.sorted { $0.x < $1.x }.map(\.text).joined(separator: "   ")) }
}
