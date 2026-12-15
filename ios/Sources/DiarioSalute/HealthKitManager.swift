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
            .bodyMass, .height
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
        payload["sleep"] = await sleepLastNight() ?? [:]

        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let text = String(data: data, encoding: .utf8) {
            snapshotJSON = text
        }
    }

    // MARK: - Query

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
