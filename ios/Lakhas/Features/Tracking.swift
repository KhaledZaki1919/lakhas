import Charts
import LakhasKit
import SwiftData
import SwiftUI
import UserNotifications
import WidgetKit

struct WorkoutScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ActivityLog.date, order: .reverse) private var logs: [ActivityLog]
    @State private var exercise = "squat"
    @State private var program = ""
    @State private var sets = 3
    @State private var reps = 10
    @State private var load = 0.0
    private let exercises = ["squat", "bench", "row", "press", "curl", "deadlift", "lunge", "pullup", "pushup", "bridge", "calf", "crunch"]
    private var history: [ActivityLog] { logs.filter { $0.kind == "training" && $0.exercise == exercise } }
    private var plans: [String: [ActivityLog]] { Dictionary(grouping: logs.filter { $0.kind == "plan" }, by: \.program) }

    var body: some View {
        List {
            Section {
                Picker("workouts.exercise", selection: $exercise) {
                    ForEach(exercises, id: \.self) { Text(LocalizedStringKey("workouts." + $0)).tag($0) }
                }
                Stepper(value: $sets, in: 1...30) { LabeledContent("workouts.sets", value: sets.formatted()) }
                Stepper(value: $reps, in: 1...200) { LabeledContent("workouts.reps", value: reps.formatted()) }
                Stepper(value: $load, in: 0...500, step: 0.5) { LabeledContent("workouts.load", value: load.formatted()) }
                Button("workouts.record") { add("training") }.accessibilityIdentifier("ax.workout.save")
            }
            Section("workouts.program") {
                TextField("workouts.name", text: $program)
                Button("workouts.add") { add("plan") }.disabled(program.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ForEach(plans.keys.sorted(), id: \.self) { name in
                Section {
                    ForEach(plans[name] ?? []) { item in
                        Button {
                            exercise = item.exercise
                            sets = item.sets
                            reps = item.reps
                            load = item.amount
                            program = name
                        } label: { row(item) }
                        .swipeActions { Button("progress.remove", role: .destructive) { context.delete(item) } }
                    }
                } header: { Text(verbatim: name) }
            }
            Section("workouts.history") {
                if let best = history.map(\.amount).max() {
                    LabeledContent("workouts.best", value: best.formatted())
                }
                ForEach(history) { item in
                    VStack(alignment: .leading) {
                        row(item)
                        Text(item.date, style: .date).font(.caption).foregroundStyle(.secondary)
                    }.swipeActions { Button("progress.remove", role: .destructive) { context.delete(item) } }
                }
            }
        }.navigationTitle("tab.workouts")
    }

    private func row(_ item: ActivityLog) -> some View {
        LabeledContent {
            Text(verbatim: "\(item.sets) × \(item.reps) · \(item.amount.formatted()) kg")
        } label: { Text(LocalizedStringKey("workouts." + item.exercise)) }
    }

    private func add(_ kind: String) {
        context.insert(ActivityLog(kind: kind, amount: load, exercise: exercise,
                                   program: program.trimmingCharacters(in: .whitespacesAndNewlines), sets: sets, reps: reps))
    }
}

struct WaterTracker: View {
    @Environment(\.modelContext) private var context
    @Query private var logs: [ActivityLog]
    let date: Date
    let goal: Int
    private var drinks: [ActivityLog] {
        logs.filter { $0.kind == "drink" && Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    var body: some View {
        VStack(alignment: .leading) {
            let total = drinks.reduce(0) { $0 + Int($1.amount) }
            HStack {
                Label("progress.drinks", systemImage: "drop.fill")
                Spacer()
                Text(verbatim: "\(total) / \(goal)")
                Button { if let last = drinks.max(by: { $0.date < $1.date }) { context.delete(last) } }
                    label: { Image(systemName: "minus.circle") }
                    .disabled(drinks.isEmpty).accessibilityLabel("progress.undo")
                Button { context.insert(ActivityLog(date: date, kind: "drink", amount: 250)) }
                    label: { Image(systemName: "plus.circle.fill") }
                    .accessibilityLabel("progress.drink").accessibilityIdentifier("ax.water.add")
            }.buttonStyle(.borderless)
            ProgressView(value: min(1, Double(total) / Double(max(goal, 1))))
        }.tint(Theme.Palette.primary)
    }
}

struct ProgressScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ActivityLog.date) private var logs: [ActivityLog]
    @Query private var profiles: [UserProfile]
    @Query private var meals: [Meal]
    @State private var kg = 70.0
    private var weights: [ActivityLog] { logs.filter { $0.kind == "mass" } }
    private var week: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: .now) }.reversed() }

    var body: some View {
        List {
            Section("progress.mass") {
                Stepper(value: $kg, in: 20...500, step: 0.1) {
                    Text(kg, format: .number.precision(.fractionLength(1)))
                }
                Button("progress.record") {
                    context.insert(ActivityLog(kind: "mass", amount: kg))
                    profiles.first?.weightKg = kg
                }
                Chart(weights) { item in
                    LineMark(x: .value("Date", item.date), y: .value("kg", item.amount)).symbol(.circle)
                }.frame(height: 160)
                ForEach(weights.reversed()) { item in
                    LabeledContent { Text(item.amount, format: .number) } label: { Text(item.date, style: .date) }
                        .swipeActions {
                            Button("progress.remove", role: .destructive) {
                                if item.id == weights.last?.id, let previous = weights.dropLast().last { profiles.first?.weightKg = previous.amount }
                                context.delete(item)
                            }
                        }
                }
            }
            Section("progress.week") {
                ForEach(week, id: \.self) { day in
                    let food = meals.filter { $0.dayKey == DayKey.make(day) }.reduce(0.0) { $0 + $1.totals.kcal }
                    let water = logs.filter { $0.kind == "drink" && DayKey.make($0.date) == DayKey.make(day) }.reduce(0.0) { $0 + $1.amount }
                    LabeledContent { Text(verbatim: "\(Int(food.rounded())) · \(Int(water))") } label: { Text(day, style: .date) }
                }
            }
        }.navigationTitle("progress.title").onAppear { kg = profiles.first?.weightKg ?? kg }
    }
}

struct ReminderSettings: View {
    @AppStorage("dailyReminderHour") private var hour = 19
    @AppStorage("dailyReminderMinute") private var minute = 0
    @State private var enabled = false
    @State private var failed = false
    @State private var time = Date.now
    private let center = UNUserNotificationCenter.current()
    private let identifier = "lakhas.daily"

    var body: some View {
        Form {
            DatePicker("settings.remindTime", selection: $time, displayedComponents: .hourAndMinute)
            Toggle("settings.remind", isOn: $enabled)
            Button("settings.apply") {
                Task {
                    if !enabled {
                        center.removePendingNotificationRequests(withIdentifiers: [identifier])
                        failed = false
                        return
                    }
                    do {
                        guard try await center.requestAuthorization(options: [.alert, .sound]) else { failed = true; return }
                        let content = UNMutableNotificationContent()
                        content.body = String(localized: "settings.remindBody")
                        content.sound = .default
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
                        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                        hour = parts.hour ?? hour
                        minute = parts.minute ?? minute
                        failed = false
                    } catch { failed = true }
                }
            }
            if failed { Text("settings.remindError") }
        }.navigationTitle("settings.remind")
        .task {
            time = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
            enabled = await center.pendingNotificationRequests().contains { $0.identifier == identifier }
        }
    }
}

struct SnapshotPublisher: View {
    @Query private var logs: [ActivityLog]
    @Query private var meals: [Meal]
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let day = DayKey.make(.now)
        let food = meals.filter { $0.dayKey == day }.reduce(0.0) { $0 + $1.totals.kcal }
        let water = logs.filter { $0.kind == "drink" && DayKey.make($0.date) == day }.reduce(0.0) { $0 + $1.amount }
        let snapshot = DailySnapshot(day: day, calories: Int(food.rounded()), water: Int(water))
        Color.clear.onChange(of: snapshot, initial: true) { _, value in
            guard !ProcessInfo.processInfo.arguments.contains("-uiTesting"),
                  let data = try? JSONEncoder().encode(value) else { return }
            try? FileProtection.write(data, to: DailySnapshot.url)
            WidgetCenter.shared.reloadTimelines(ofKind: "LakhasToday")
        }.id(phase == .active)
    }
}
