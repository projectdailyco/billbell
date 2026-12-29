import SwiftUI
import UserNotifications

struct Sub: Identifiable, Codable {
    var id = UUID(); var name: String; var amount: Double; var currency: String = "USD"
    var cycleMonths: Int = 1; var nextDate: Date = Date(); var isTrial: Bool = false; var remindDays: Int = 3
    var monthly: Double { amount / Double(max(cycleMonths, 1)) }
}

@MainActor final class Store: ObservableObject {
    @Published var subs: [Sub] = [] { didSet { save() } }
    private let key = "billbell.subs.v1"
    init() {
        if let d = UserDefaults.standard.data(forKey: key), let v = try? JSONDecoder().decode([Sub].self, from: d) { subs = v }
    }
    func save() { if let d = try? JSONEncoder().encode(subs) { UserDefaults.standard.set(d, forKey: key) } }
    func add(_ s: Sub) { subs.append(s); schedule(s) }
    func remove(at offsets: IndexSet) {
        offsets.map { subs[$0].id.uuidString }.forEach { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [$0]) }
        subs.remove(atOffsets: offsets)
    }
    func schedule(_ s: Sub) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let c = UNMutableNotificationContent()
            c.title = s.isTrial ? "Trial ending: \(s.name)" : "Renewing soon: \(s.name)"
            c.body = "\(s.currency) \(String(format: "%.2f", s.amount)) on \(s.nextDate.formatted(date: .abbreviated, time: .omitted)). Cancel now if you don't want it."
            c.sound = .default
            let fire = Calendar.current.date(byAdding: .day, value: -s.remindDays, to: s.nextDate) ?? s.nextDate
            guard fire > Date() else { return }
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let req = UNNotificationRequest(identifier: s.id.uuidString, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            UNUserNotificationCenter.current().add(req)
        }
    }
}

struct AddView: View {
    @Environment(\.dismiss) var dismiss
    var onSave: (Sub) -> Void
    @State private var name = ""; @State private var amount = ""; @State private var currency = "USD"
    @State private var cycle = 1; @State private var date = Date().addingTimeInterval(86400 * 7)
    @State private var isTrial = false; @State private var remind = 3
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Netflix)", text: $name)
                HStack { TextField("Amount", text: $amount).keyboardType(.decimalPad); TextField("Currency", text: $currency).frame(width: 70) }
                Picker("Cycle", selection: $cycle) { Text("Monthly").tag(1); Text("Quarterly").tag(3); Text("Yearly").tag(12) }
                DatePicker(isTrial ? "Trial ends" : "Next charge", selection: $date, displayedComponents: .date)
                Toggle("Free trial", isOn: $isTrial)
                Picker("Remind me", selection: $remind) { Text("1 day before").tag(1); Text("3 days before").tag(3); Text("7 days before").tag(7) }
            }
            .navigationTitle("Add Subscription")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(Sub(name: name, amount: Double(amount) ?? 0, currency: currency, cycleMonths: cycle, nextDate: date, isTrial: isTrial, remindDays: remind))
                        dismiss()
                    }.disabled(name.isEmpty || Double(amount) == nil)
                }
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var store = Store()
    @State private var showAdd = false; @State private var showPaywall = false
    let freeLimit = 5
    var monthlyTotal: Double { store.subs.reduce(0) { $0 + $1.monthly } }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack { VStack(alignment: .leading) { Text("Per month").font(.caption).foregroundStyle(.secondary); Text(String(format: "%.2f", monthlyTotal)).font(.title.bold()) }
                        Spacer()
                        VStack(alignment: .trailing) { Text("Per year").font(.caption).foregroundStyle(.secondary); Text(String(format: "%.2f", monthlyTotal * 12)).font(.title.bold()) } }
                    Text("Totals assume one currency. Free plan tracks \(freeLimit) subscriptions.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Upcoming") {
                    if store.subs.isEmpty { Text("Add your first subscription or free trial.").foregroundStyle(.secondary) }
                    ForEach(store.subs.sorted { $0.nextDate < $1.nextDate }) { s in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(s.name).font(.headline)
                                Text("\(s.isTrial ? "Trial ends" : "Renews") \(s.nextDate.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.subheadline).foregroundStyle(s.nextDate.timeIntervalSinceNow < 86400 * 7 ? .red : .secondary)
                            }
                            Spacer()
                            Text("\(s.currency) \(String(format: "%.2f", s.amount))")
                        }
                    }.onDelete { store.remove(at: $0) }
                }
            }
            .navigationTitle("BillBell")
            .toolbar {
                Button { store.subs.count >= freeLimit ? (showPaywall = true) : (showAdd = true) } label: { Image(systemName: "plus") }
            }
            .sheet(isPresented: $showAdd) { AddView { store.add($0) } }
            .sheet(isPresented: $showPaywall) {
                VStack(spacing: 16) {
                    Text("BillBell Pro").font(.title.bold())
                    Text("Unlimited subscriptions. One-time purchase, no subscription to track your subscriptions.\n(Placeholder — in-app purchase not wired yet.)")
                        .multilineTextAlignment(.center)
                    Button("Close") { showPaywall = false }.buttonStyle(.borderedProminent)
                }.padding()
            }
        }
    }
}
