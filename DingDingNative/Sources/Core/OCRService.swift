import Foundation
import Vision
import AppKit

/// 使用系统 Vision 框架做文字识别，无需安装 tesseract。
enum OCRService {
    /// 识别图片中的文字，返回按行拼接的全文。
    static func recognize(imagePath: String) -> String {
        guard let image = NSImage(contentsOfFile: imagePath),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            AppLog.write("OCR：无法读取图片 \(imagePath)")
            return ""
        }
        return recognize(cgImage: cgImage)
    }

    static func recognize(cgImage: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            AppLog.write("OCR 失败：\(error.localizedDescription)")
            return ""
        }
        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    /// 是否命中任一关键词。
    static func matches(keywords: [String], in text: String) -> Bool {
        guard !text.isEmpty else { return false }
        for keyword in keywords {
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, text.contains(trimmed) { return true }
        }
        return false
    }

    /// 命中失败时，用于提示的可读摘要。
    static func summarize(_ text: String, maxLength: Int = 200) -> String {
        let condensed = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if condensed.count <= maxLength { return condensed }
        return String(condensed.prefix(maxLength)) + "…"
    }
}
