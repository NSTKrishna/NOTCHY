import CoreGraphics
import Foundation

/// A pet drawn in blocks, taken apart so its body, eyes and legs can move on their own. Read from
/// the mascot drawing that comes with the Claude Code extension: one path made of rectangles, with
/// the eyes left out as gaps and the legs as its bottom row.
public struct PixelPet: Equatable, Sendable {
    /// The drawing's size. Everything here is measured from its bottom left, y up, as layers are.
    public let size: CGSize
    public let body: [CGRect]
    public let eyes: [CGRect]
    public let legs: [CGRect]
    /// `#RRGGBB`.
    public let color: String

    public init?(svg: String) {
        guard let box = Self.attribute("viewBox", in: svg)?.split(separator: " ").compactMap({ Double($0) }), box.count == 4,
              box[2] > 0, box[3] > 0, let path = Self.attribute("d", in: svg) else { return nil }
        let blocks = Self.rectangles(path)
        guard let lastRow = blocks.map(\.minY).max(), let tallest = blocks.map(\.height).max() else { return nil }
        let legs = blocks.filter { $0.minY > lastRow - 0.5 }
        let body = blocks.filter { $0.minY <= lastRow - 0.5 }
        guard (2...8).contains(legs.count), body.count >= 4 else { return nil }

        // A block cut short at the top has an eye above it.
        let eyes = body.filter { $0.height < tallest * 0.75 }
            .map { CGRect(x: $0.minX, y: $0.maxY - tallest, width: $0.width, height: tallest - $0.height) }
        guard eyes.count == 2 else { return nil }

        size = CGSize(width: box[2], height: box[3])
        func upright(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: box[3] - rect.maxY, width: rect.width, height: rect.height)
        }
        self.body = body.map(upright)
        self.eyes = eyes.map(upright).sorted { $0.minX < $1.minX }
        self.legs = legs.map(upright).sorted { $0.minX < $1.minX }
        let fill = Self.attribute("fill", in: path.isEmpty ? svg : String(svg[(svg.range(of: path)?.upperBound ?? svg.startIndex)...]))
        color = fill.flatMap { $0.hasPrefix("#") && $0.count == 7 ? $0 : nil } ?? "#D97757"
    }

    private static func attribute(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: " \(name)=\""), let end = text[start.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(text[start.upperBound..<end])
    }

    /// The rectangles of a path drawn only with absolute M, H, V and Z; anything else gives none.
    static func rectangles(_ path: String) -> [CGRect] {
        var rectangles: [CGRect] = []
        for shape in path.split(separator: "M") {
            var x: [Double] = [], y: [Double] = []
            var command: Character = "M", number = ""
            func finish() -> Bool {
                defer { number = "" }
                let values = number.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
                switch command {
                case "M" where values.count == 2: x.append(values[0]); y.append(values[1])
                case "H" where values.count == 1: x.append(values[0])
                case "V" where values.count == 1: y.append(values[0])
                case "Z" where values.isEmpty: break
                default: return false
                }
                return true
            }
            for character in shape {
                if character.isLetter {
                    guard "HVZ".contains(character), finish() else { return [] }
                    command = character
                } else {
                    number.append(character)
                }
            }
            guard finish(), let left = x.min(), let right = x.max(), let top = y.min(), let bottom = y.max(),
                  right > left, bottom > top else { return [] }
            rectangles.append(CGRect(x: left, y: top, width: right - left, height: bottom - top))
        }
        return rectangles
    }
}
