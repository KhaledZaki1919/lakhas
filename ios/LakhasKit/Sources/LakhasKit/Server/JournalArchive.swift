import CryptoKit
import Foundation
import SwiftData

/// Portable journal. Never encode credentials, photos, diagnostic messages or provider keys.
public struct JournalArchive: Codable {
    struct Profile: Codable {
        var sex: Sex, year: Int, height: Double, weight: Double, activity: ActivityLevel
        var goal: Goal, pace: Double, date: Date
        var calories: Int?, protein: Int?, carbs: Int?, fat: Int?, water: Int?, target: Double?
    }
    struct Food: Codable {
        var id: UUID, ar: String, en: String, grams: Double, macros: Macros
        var source: String, db: String?, code: String?, confidence: Double?
        init(_ item: MealItem) {
            id = item.id
            ar = item.nameAr
            en = item.nameEn
            grams = item.grams
            macros = item.per100
            source = item.valueSourceRaw
            db = item.foodDbId
            code = item.barcode
            confidence = item.confidence
        }
        func make() -> MealItem {
            MealItem(id: id, nameAr: ar, nameEn: en, grams: grams, per100: macros,
                     valueSource: ValueSource(rawValue: source) ?? .user, foodDbId: db, barcode: code, confidence: confidence)
        }
    }
    struct Entry: Codable {
        var id: UUID, date: Date, day: String, type: MealType, source: LogSource, order: Int, title: String?, foods: [Food]
    }
    struct Saved: Codable { var id: UUID, date: Date, last: Date, type: MealType, title: String, foods: [Food] }
    struct Dish: Codable { var id: String, favorite: Bool, rating: Int, since: Date?, updated: Date }
    struct Cook: Codable { var id: UUID, draft: RecipeDraft, created: Date, updated: Date, dish: String?, model: String?, cost: Double? }
    struct Package: Codable { var info: ProductInfo, created: Date, last: Date }
    struct Log: Codable { var id: UUID, date: Date, kind: String, amount: Double, exercise: String, program: String, sets: Int, reps: Int }
    let version: Int
    let profile: Profile
    let meals: [Entry]
    let saved: [Saved]
    let dishes: [Dish]
    let recipes: [Cook]
    let products: [Package]
    let logs: [Log]

    public init(context: ModelContext) throws {
        version = 1
        guard let p = try context.fetch(FetchDescriptor<UserProfile>()).first else { throw ServerError.badResponse }
        let g = try context.fetch(FetchDescriptor<GoalOverride>()).first
        profile = Profile(sex: p.sex, year: p.birthYear, height: p.heightCm, weight: p.weightKg, activity: p.activity,
                          goal: p.goal, pace: p.paceKgPerWeek, date: p.onboardedAt, calories: g?.calories, protein: g?.proteinG,
                          carbs: g?.carbsG, fat: g?.fatG, water: g?.waterMl, target: g?.goalWeightKg)
        meals = try context.fetch(FetchDescriptor<Meal>()).map {
            Entry(id: $0.id, date: $0.loggedAt, day: $0.dayKey, type: $0.mealType, source: $0.source,
                  order: $0.sortIndex, title: $0.title, foods: $0.orderedItems.map(Food.init))
        }
        saved = try context.fetch(FetchDescriptor<SavedMeal>()).map {
            Saved(id: $0.id, date: $0.createdAt, last: $0.lastUsedAt, type: $0.mealType, title: $0.title,
                  foods: $0.orderedItems.map { Food($0.makeMealItem()) })
        }
        dishes = try context.fetch(FetchDescriptor<DishPreference>()).map {
            Dish(id: $0.dishId, favorite: $0.isFavorite, rating: $0.ratingRaw, since: $0.favoritedAt, updated: $0.updatedAt)
        }
        recipes = try context.fetch(FetchDescriptor<Recipe>()).map {
            Cook(id: $0.id, draft: $0.draft, created: $0.createdAt, updated: $0.updatedAt,
                 dish: $0.exploreDishId, model: $0.importModel, cost: $0.importCost)
        }
        products = try context.fetch(FetchDescriptor<Product>()).map { Package(info: $0.info, created: $0.createdAt, last: $0.lastUsedAt) }
        logs = try context.fetch(FetchDescriptor<ActivityLog>()).map {
            Log(id: $0.id, date: $0.date, kind: $0.kind, amount: $0.amount, exercise: $0.exercise,
                program: $0.program, sets: $0.sets, reps: $0.reps)
        }
    }

    public static func erase(in context: ModelContext, includingUsage: Bool) throws {
        func remove<T: PersistentModel>(_ type: T.Type) throws {
            for model in try context.fetch(FetchDescriptor<T>()) { context.delete(model) }
        }
        try remove(Meal.self)
        try remove(Recipe.self)
        try remove(SavedMeal.self)
        try remove(Product.self)
        try remove(DishPreference.self)
        try remove(ActivityLog.self)
        try remove(GoalOverride.self)
        try remove(UserProfile.self)
        if includingUsage { try remove(UsageRecord.self) }
    }

    public func restore(in context: ModelContext) throws {
        guard version == 1 else { throw ServerError.badResponse }
        try context.save()
        do {
            try Self.erase(in: context, includingUsage: false)
            let p = profile
            context.insert(UserProfile(sex: p.sex, birthYear: p.year, heightCm: p.height, weightKg: p.weight,
                                       activity: p.activity, goal: p.goal, paceKgPerWeek: p.pace, onboardedAt: p.date))
            let goals = GoalOverride()
            goals.calories = p.calories
            goals.proteinG = p.protein
            goals.carbsG = p.carbs
            goals.fatG = p.fat
            goals.waterMl = p.water
            goals.goalWeightKg = p.target
            context.insert(goals)
            for item in meals {
                let m = Meal(id: item.id, loggedAt: item.date, mealType: item.type, source: item.source,
                             sortIndex: item.order, title: item.title)
                m.dayKey = item.day
                context.insert(m)
                m.append(item.foods.map { $0.make() })
            }
            for item in saved {
                let s = SavedMeal(id: item.id, title: item.title, mealType: item.type, now: item.date)
                s.lastUsedAt = item.last
                context.insert(s)
                for (i, food) in item.foods.enumerated() { s.items.append(SavedMealItem(item: food.make(), sortIndex: i)) }
            }
            for item in recipes {
                let r = Recipe.insert(item.draft, in: context, now: item.created)
                r.id = item.id
                r.updatedAt = item.updated
                r.exploreDishId = item.dish
                r.importModel = item.model
                r.importCost = item.cost
            }
            for item in dishes {
                let d = DishPreference(dishId: item.id, now: item.updated)
                d.isFavorite = item.favorite
                d.favoritedAt = item.since
                d.ratingRaw = item.rating
                context.insert(d)
            }
            for item in products {
                let product = Product(info: item.info, now: item.created)
                product.lastUsedAt = item.last
                context.insert(product)
            }
            for l in logs {
                context.insert(ActivityLog(id: l.id, date: l.date, kind: l.kind, amount: l.amount, exercise: l.exercise,
                                           program: l.program, sets: l.sets, reps: l.reps))
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

public struct SealedJournal: Codable {
    let id: UUID
    let chunks: [Data]
    private static let size = 350_000

    public init(_ archive: JournalArchive, key: Data, id: UUID = UUID()) throws {
        guard key.count == 32 else { throw ServerError.keyMismatch }
        self.id = id
        let data = try JSONEncoder().encode(archive)
        let count = (data.count + Self.size - 1) / Self.size
        guard count <= 16 else { throw ServerError.badResponse }
        chunks = try (0..<count).map { part in
            let bytes = data.subdata(in: part * Self.size..<min((part + 1) * Self.size, data.count))
            let aad = Data("lakhas-v1:\(id):\(part):\(count)".utf8)
            guard let bytesOut = try AES.GCM.seal(bytes, using: SymmetricKey(data: key), authenticating: aad).combined
                else { throw ServerError.badResponse }
            return bytesOut
        }
    }

    init(id: UUID, chunks: [Data]) { self.id = id; self.chunks = chunks }

    public func open(key: Data) throws -> JournalArchive {
        guard key.count == 32, (1...16).contains(chunks.count) else { throw ServerError.keyMismatch }
        var data = Data()
        for (part, bytes) in chunks.enumerated() {
            let aad = Data("lakhas-v1:\(id):\(part):\(chunks.count)".utf8)
            let box = try AES.GCM.SealedBox(combined: bytes)
            data.append(try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad))
        }
        return try JSONDecoder().decode(JournalArchive.self, from: data)
    }
}

public struct JournalBackup {
    public struct Snapshot: Codable, Identifiable {
        public let id: String
        public let completed: Int64
        let archive: UUID
        let parts: Int
    }
    private struct Listing: Decodable { let items: [Snapshot] }
    private struct Begin: Encodable { let parts: Int; let archive: UUID }
    private struct Upload: Decodable { let id: String }
    private struct Chunk: Codable { let data: Data }
    private let path = "/v1/backups"
    private let service: AccountService
    private let owner: String
    public let key: Data

    public init(service: AccountService) throws {
        guard let owner = service.session?.userId, let key = service.store.dataKey() else { throw ServerError.notSignedIn }
        self.service = service
        self.owner = owner
        self.key = key
    }

    public func list() async throws -> [Snapshot] {
        let result: Listing = try await service.client.send("GET", path)
        return result.items
    }

    public func save(_ archive: JournalArchive) async throws {
        let sealed = try SealedJournal(archive, key: key)
        let upload: Upload = try await service.client.send("POST", path, body: Begin(parts: sealed.chunks.count, archive: sealed.id))
        guard UUID(uuidString: upload.id) != nil else { throw ServerError.badResponse }
        for (i, bytes) in sealed.chunks.enumerated() {
            guard service.session?.userId == owner else { throw ServerError.notSignedIn }
            let _: OKResponse = try await service.client.send("PUT", "\(path)/\(upload.id)/\(i)", body: Chunk(data: bytes))
        }
        let _: OKResponse = try await service.client.send("POST", "\(path)/\(upload.id)/finish")
    }

    public func load(_ item: Snapshot) async throws -> JournalArchive {
        guard (1...16).contains(item.parts), UUID(uuidString: item.id) != nil else { throw ServerError.badResponse }
        var bytes = [Data]()
        for i in 0..<item.parts {
            let chunk: Chunk = try await service.client.send("GET", "\(path)/\(item.id)/\(i)")
            bytes.append(chunk.data)
        }
        guard service.session?.userId == owner else { throw ServerError.notSignedIn }
        return try SealedJournal(id: item.archive, chunks: bytes).open(key: key)
    }
}
