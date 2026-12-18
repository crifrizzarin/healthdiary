import Foundation
import HealthKit

/// Legge i dati di Salute e li pubblica come JSON per la web app.
@MainActor
final class HealthKitManager: ObservableObject {
    private let store = HKHealthStore()

    @Published var snapshotJSON: String?
    @Published var errorText: String?

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        let quantities: [HKQuantityTypeIdentifier] = [
            .stepCount, .activeEnergyBurned, .appleExerciseTime,
            .heartRate, .restingHeartRate, .heartRateVariabilitySDNN,
            .bodyMass, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex, .height
        ]
        for id in quantities {
            if let type = HKQuantityType.quantityType(forIdentifier: id) { types.insert(type) }
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }
        types.insert(HKObjectType.workoutType())
        return types
    }

    /// Chiede il permesso e aggiorna i dati.
    func request() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorText = "HealthKit non è disponibile su questo dispositivo."
            return
        }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            await refresh()
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Rilegge i dati di oggi e li pubblica.
    func refresh() async {
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let bpm = HKUnit.count().unitDivided(by: .minute())

        var payload: [String: Any] = [
            "source": "HealthKit",
            "updated": now.timeIntervalSince1970
        ]
        payload["steps"] = await sum(.stepCount, unit: .count(), since: start) ?? 0
        payload["activeEnergy"] = await sum(.activeEnergyBurned, unit: .kilocalorie(), since: start) ?? 0
        payload["exerciseMinutes"] = await sum(.appleExerciseTime, unit: .minute(), since: start) ?? 0
        payload["heartRate"] = await latest(.heartRate, unit: bpm) ?? 0
        payload["restingHeartRate"] = await latest(.restingHeartRate, unit: bpm) ?? 0
        payload["hrv"] = await latest(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli)) ?? 0
        payload["weight"] = await latest(.bodyMass, unit: .gramUnit(with: .kilo)) ?? 0
        payload["body"] = await bodyHistory()
        payload["sleep"] = await sleepLastNight() ?? [:]
        payload["stepsDaily"] = await stepsHistory(days: 365)
        payload["sleepDaily"] = await sleepHistory(days: 365)

        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let text = String(data: data, encoding: .utf8) {
            snapshotJSON = text
        }
    }

    // MARK: - Query

    private static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Passi totali di ogni giorno (ultimo anno), per il grafico in Progressi.
    private func stepsHistory(days: Int) async -> [[String: Any]] {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return [] }
        let calendar = Calendar.current
        let end = Date()
        let startOfToday = calendar.startOfDay(for: end)
        let start = calendar.date(byAdding: .day, value: -days, to: startOfToday) ?? startOfToday
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: startOfToday,
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, _ in
                var out: [[String: Any]] = []
                collection?.enumerateStatistics(from: start, to: end) { stats, _ in
                    if let sum = stats.sumQuantity()?.doubleValue(for: .count()), sum > 0 {
                        out.append(["date": Self.dayKey(stats.startDate), "steps": sum.rounded()])
                    }
                }
                continuation.resume(returning: out)
            }
            store.execute(query)
        }
    }

    /// Sonno di ogni notte (ultimo anno), assegnato al giorno in cui ci si sveglia.
    private func sleepHistory(days: Int) async -> [[String: Any]] {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [] }
        let calendar = Calendar.current
        let end = Date()
        let startOfToday = calendar.startOfDay(for: end)
        let start = calendar.date(byAdding: .day, value: -days, to: startOfToday) ?? startOfToday
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]

        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: sort
            ) { _, result, _ in
                continuation.resume(returning: (result as? [HKCategorySample]) ?? [])
            }
            store.execute(query)
        }

        var nights: [String: [String: Double]] = [:]
        for sample in samples {
            let hours = sample.endDate.timeIntervalSince(sample.startDate) / 3600
            guard hours > 0, hours < 24,
                  let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { continue }
            let key = Self.dayKey(sample.endDate)
            var entry = nights[key] ?? ["asleepHours": 0, "deepHours": 0, "remHours": 0, "inBedHours": 0]
            switch value {
            case .inBed:
                entry["inBedHours"] = (entry["inBedHours"] ?? 0) + hours
            case .asleepDeep:
                entry["deepHours"] = (entry["deepHours"] ?? 0) + hours
                entry["asleepHours"] = (entry["asleepHours"] ?? 0) + hours
            case .asleepREM:
                entry["remHours"] = (entry["remHours"] ?? 0) + hours
                entry["asleepHours"] = (entry["asleepHours"] ?? 0) + hours
            case .asleepCore, .asleepUnspecified:
                entry["asleepHours"] = (entry["asleepHours"] ?? 0) + hours
            default:
                break
            }
            nights[key] = entry
        }

        var out: [[String: Any]] = []
        for key in nights.keys.sorted() {
            guard let entry = nights[key] else { continue }
            guard (entry["asleepHours"] ?? 0) > 0 || (entry["inBedHours"] ?? 0) > 0 else { continue }
            var row: [String: Any] = ["date": key]
            for (name, value) in entry {
                row[name] = (value * 100).rounded() / 100
            }
            out.append(row)
        }
        return out
    }

    private func sum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: Date())
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, stats, _ in
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: sort
            ) { _, samples, _ in
                let value = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
                continuation.resume(returning: value)
            }
            store.execute(query)
        }
    }

    // MARK: - Misurazioni corporee (bilancia smart, per esempio Renpho Health)

    /// Storico degli ultimi 2 anni, un valore per giorno e per tipo.
    private func bodyHistory() async -> [[String: Any]] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .year, value: -2, to: Date()) ?? Date()
        let weights = await samples(.bodyMass, unit: .gramUnit(with: .kilo), since: start)
        let fats = await samples(.bodyFatPercentage, unit: .percent(), since: start)
        let leans = await samples(.leanBodyMass, unit: .gramUnit(with: .kilo), since: start)
        let bmis = await samples(.bodyMassIndex, unit: .count(), since: start)

        func dayKey(_ date: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }

        var days: [String: [String: Double]] = [:]
        func put(_ list: [(date: Date, value: Double)], _ key: String, transform: (Double) -> Double = { $0 }) {
            for sample in list {
                let value = transform(sample.value)
                guard value.isFinite, value > 0 else { continue }
                days[dayKey(sample.date), default: [:]][key] = value
            }
        }
        put(weights, "weight")
        // HealthKit salva le percentuali tra 0 e 1: qui diventano 0-100.
        put(fats, "bodyFat") { $0 <= 1.5 ? $0 * 100 : $0 }
        put(leans, "leanMass")
        put(bmis, "bmi")

        var out: [[String: Any]] = []
        for key in days.keys.sorted() {
            var entry = days[key] ?? [:]
            if let weight = entry["weight"], let fat = entry["bodyFat"] {
                entry["fatMass"] = weight * fat / 100
            }
            var row: [String: Any] = ["date": key]
            for (name, value) in entry {
                row[name] = (value * 100).rounded() / 100
            }
            out.append(row)
        }
        return out
    }

    /// Tutti i campioni di un tipo, dal piu' vecchio al piu' recente.
    private func samples(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date) async -> [(date: Date, value: Double)] {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: Date(), options: .strictStartDate)
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: sort
            ) { _, result, _ in
                let list = (result as? [HKQuantitySample])?.map {
                    (date: $0.endDate, value: $0.quantity.doubleValue(for: unit))
                } ?? []
                continuation.resume(returning: list)
            }
            store.execute(query)
        }
    }

    private func sleepLastNight() async -> [String: Double]? {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let end = Date()
        let start = Calendar.current.date(byAdding: .hour, value: -24, to: end) ?? end
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]

        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: sort
            ) { _, result, _ in
                continuation.resume(returning: (result as? [HKCategorySample]) ?? [])
            }
            store.execute(query)
        }

        var asleep = 0.0, deep = 0.0, rem = 0.0, inBed = 0.0
        for sample in samples {
            let hours = sample.endDate.timeIntervalSince(sample.startDate) / 3600
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { continue }
            switch value {
            case .inBed:
                inBed += hours
            case .asleepDeep:
                deep += hours; asleep += hours
            case .asleepREM:
                rem += hours; asleep += hours
            case .asleepCore, .asleepUnspecified:
                asleep += hours
            default:
                break
            }
        }
        return [
            "asleepHours": asleep,
            "deepHours": deep,
            "remHours": rem,
            "inBedHours": inBed
        ]
    }
}
