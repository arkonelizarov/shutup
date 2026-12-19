import Foundation

/// One running copy of Shutup. macOS lets two run if they lie in different folders, and both would write the same settings.
public struct RunningCopy: Sendable {
    public let process: Int32
    public let started: Date?

    public init(process: Int32, started: Date?) {
        self.process = process
        self.started = started
    }

    /// The ones to quit. The copy that was opened last stays, because the person has just asked for it. Every copy only quits
    /// older ones, so two that start together never quit each other.
    public static func older(than own: Int32, in copies: [RunningCopy]) -> [Int32] {
        func age(_ copy: RunningCopy) -> (Date, Int32) { (copy.started ?? .distantPast, copy.process) }
        let others = copies.filter { $0.process != own }
        guard let me = copies.first(where: { $0.process == own }) else { return others.map(\.process) }
        return others.filter { age($0) < age(me) }.map(\.process)
    }
}
