import Foundation
import SwiftData
import XCTest
@testable import LakhasKit

final class JournalTests: XCTestCase {
    @MainActor
    func testEncryptedRoundTripAndRejectWrongKey() throws {
        let db = try LakhasStore.makeContainer(inMemory: true)
        let context = db.mainContext
        context.insert(UserProfile(sex: .male, birthYear: 1990, heightCm: 180, weightKg: 75,
                                   activity: .sedentary, goal: .maintain, paceKgPerWeek: 0))
        let meal = Meal(mealType: .lunch, source: .manual, title: "private lunch")
        context.insert(meal)
        meal.append([MealItem(nameAr: "أرز", nameEn: "Rice", grams: 150,
                              per100: Macros(kcal: 130, protein: 2, carbs: 28, fat: 0), valueSource: .user)])
        context.insert(ActivityLog(kind: "drink", amount: 250))
        try context.save()
        let key = Data(repeating: 2, count: 32)
        let sealed = try SealedJournal(JournalArchive(context: context), key: key)
        let data = try JSONEncoder().encode(sealed)
        XCTAssertNil(data.range(of: Data("private lunch".utf8)))
        XCTAssertThrowsError(try sealed.open(key: Data(repeating: 3, count: 32)))
        XCTAssertThrowsError(try SealedJournal(id: UUID(), chunks: sealed.chunks).open(key: key))
        let decoded = try JSONDecoder().decode(SealedJournal.self, from: data)
        let journal = try decoded.open(key: key)
        try journal.restore(in: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Meal>()).first?.totals.kcal, 195)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MealItem>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ActivityLog>()), 1)
    }
}
