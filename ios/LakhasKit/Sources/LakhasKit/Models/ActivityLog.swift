import Foundation
import SwiftData

@Model
public final class ActivityLog {
    public var id: UUID
    public var date: Date
    public var kind: String
    public var amount: Double
    public var exercise: String
    public var program: String
    public var sets: Int
    public var reps: Int

    public init(id: UUID = UUID(), date: Date = .now, kind: String, amount: Double,
                exercise: String = "", program: String = "", sets: Int = 0, reps: Int = 0) {
        self.id = id
        self.date = date
        self.kind = kind
        self.amount = amount
        self.exercise = exercise
        self.program = program
        self.sets = sets
        self.reps = reps
    }
}

public struct DailySnapshot: Codable, Equatable {
    public let day: String
    public let calories: Int
    public let water: Int

    public init(day: String, calories: Int, water: Int) {
        self.day = day
        self.calories = calories
        self.water = water
    }

    public static var url: URL { AppGroupResolver.resolve().directory.appendingPathComponent("daily-summary.json") }
}
