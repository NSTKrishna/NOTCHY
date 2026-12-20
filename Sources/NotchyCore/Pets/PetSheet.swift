import CoreGraphics

/// The layout of a Codex pet's sprite sheet, as the Codex app documents it: 8 columns of 192×208
/// cells, one animation to a row, each with its own frame times.
public enum PetSheet {
    public static let columns = 8
    public static let cell = CGSize(width: 192, height: 208)

    public enum Row: Int, CaseIterable, Sendable {
        case idle = 0, waving = 3, jumping = 4, failed = 5, waiting = 6, running = 7

        /// How long each frame stays up, in milliseconds.
        public var durations: [Int] {
            switch self {
            case .idle: [280, 110, 110, 140, 140, 320]
            case .waving: [140, 140, 140, 280]
            case .jumping: [140, 140, 140, 140, 280]
            case .failed: [140, 140, 140, 140, 140, 140, 140, 240]
            case .waiting: [150, 150, 150, 150, 150, 260]
            case .running: [120, 120, 120, 120, 120, 220]
            }
        }
    }

    /// Where a frame is on the sheet, from the top left.
    public static func rect(row: Row, column: Int) -> CGRect {
        CGRect(x: CGFloat(column) * cell.width, y: CGFloat(row.rawValue) * cell.height, width: cell.width, height: cell.height)
    }

    /// Whether an image of this size is a pet's sheet (9 rows, or 11 with the look directions).
    public static func isSheet(width: Int, height: Int) -> Bool {
        width == columns * Int(cell.width) && (height == 9 * Int(cell.height) || height == 11 * Int(cell.height))
    }

    /// What a mood plays, in order. Work is mostly typing, with a little jump every so often.
    public static func rows(for mood: PetMood) -> [Row] {
        switch mood {
        case .idle: [.idle]
        case .working: Array(repeating: .running, count: 6) + [.jumping]
        case .waiting: [.waiting, .waiting, .waving]
        case .happy: [.jumping, .jumping, .waving]
        case .sad: [.failed]
        }
    }

    public struct Frame: Equatable, Sendable {
        public let row: Row
        public let column: Int
    }

    /// Frames with the fraction of the whole at which each begins, and how long it all takes.
    public struct Timeline: Equatable, Sendable {
        public let frames: [Frame]
        /// One more than there are frames: the last is 1, as discrete keyframes need.
        public let keyTimes: [Double]
        public let duration: Double
    }

    public static func timeline(_ rows: [Row]) -> Timeline {
        var frames: [Frame] = [], starts: [Int] = [], elapsed = 0
        for row in rows {
            for (column, milliseconds) in row.durations.enumerated() {
                frames.append(Frame(row: row, column: column))
                starts.append(elapsed)
                elapsed += milliseconds
            }
        }
        let total = Double(max(elapsed, 1))
        return Timeline(frames: frames, keyTimes: starts.map { Double($0) / total } + [1], duration: total / 1000)
    }
}
