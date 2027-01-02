import Foundation
import SwiftUI
import AppKit

struct PrivacyCheckRecord: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var checkType: String
    var triggerSource: String
    var result: String
    var startedAt: Date?
    var completedAt: Date
    var durationMs: Int?
    var summary: String
    var details: String

    var typeLabel: String { checkType == "dns_leak" ? L10n.t("privacy_dns_leak") : L10n.t("privacy_webrtc") }
    var sourceLabel: String { triggerSource == "manual" ? L10n.t("privacy_manual") : L10n.t("privacy_automatic") }
    var localTimeLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: completedAt)
    }
    var resultLabel: String {
        switch result {
        case "passed": return L10n.t("privacy_passed")
        case "failed": return L10n.t("privacy_failed")
        default: return L10n.t("privacy_error")
        }
    }
}

@MainActor
final class PrivacyCheckHistoryStore: ObservableObject {
    static let shared = PrivacyCheckHistoryStore()

    @Published private(set) var records: [PrivacyCheckRecord] = []
    private let fileURL = ConfigStore.dataDirectory.appendingPathComponent("privacy-check-history.json")

    private init() {
        load()
        let storedRetention = UserDefaults.standard.object(forKey: "privacyHistoryRetentionDays") as? Int ?? 90
        prune(retentionDays: max(1, storedRetention))
    }

    var latestByType: [String: PrivacyCheckRecord] {
        Dictionary(grouping: records, by: \.checkType).compactMapValues { $0.max(by: { $0.completedAt < $1.completedAt }) }
    }

    var aggregateStatus: String {
        let latest = latestByType.values
        if latest.contains(where: { $0.result == "failed" || $0.result == "error" }) { return L10n.t("privacy_abnormal") }
        return latest.isEmpty ? L10n.t("privacy_unknown") : L10n.t("privacy_normal")
    }

    var latestOverallResult: String { records.max(by: { $0.completedAt < $1.completedAt })?.result ?? "" }
    var lastCheckAt: Date? { records.max(by: { $0.completedAt < $1.completedAt })?.completedAt }

    func status(for type: String) -> String {
        guard let result = latestByType[type]?.result else { return L10n.t("privacy_not_checked") }
        switch result {
        case "passed": return L10n.t("privacy_passed")
        case "failed": return L10n.t("privacy_failed")
        default: return L10n.t("privacy_error")
        }
    }

    var tooltipDetails: String { "\(L10n.t("privacy_dns_leak")): \(status(for: "dns_leak"))\n\(L10n.t("privacy_webrtc")): \(status(for: "webrtc"))" }

    func record(type: String, source: String, result: String, summary: String = "", details: String = "", startedAt: Date? = nil) {
        _ = recordOrCorrect(type: type, source: source, result: result, summary: summary, details: details, startedAt: startedAt, withinSeconds: 0)
    }

    /// Appends a new record, or updates the latest matching type/source record when it falls
    /// within `withinSeconds` of now (used to correct a mistaken WebRTC result without duplicates).
    /// Returns `true` when an existing record was updated.
    @discardableResult
    func recordOrCorrect(type: String, source: String, result: String, summary: String = "", details: String = "", startedAt: Date? = nil, withinSeconds: TimeInterval = 0) -> Bool {
        guard ["dns_leak", "webrtc"].contains(type), ["manual", "automatic"].contains(source),
              ["passed", "failed", "error"].contains(result) else { return false }
        let completed = Date()
        if withinSeconds > 0,
           let idx = records.firstIndex(where: {
               $0.checkType == type && $0.triggerSource == source
                   && completed.timeIntervalSince($0.completedAt) <= withinSeconds
           }) {
            var updated = records[idx]
            updated.result = result
            updated.completedAt = completed
            updated.summary = summary
            updated.details = details
            if let startedAt {
                updated.startedAt = startedAt
                updated.durationMs = max(0, Int(completed.timeIntervalSince(startedAt) * 1000))
            }
            records[idx] = updated
            records.sort { $0.completedAt > $1.completedAt }
            prune(retentionDays: AppSettings.shared.privacyHistoryRetentionDays)
            save()
            return true
        }
        let duration = startedAt.map { max(0, Int(completed.timeIntervalSince($0) * 1000)) }
        records.append(PrivacyCheckRecord(
            checkType: type,
            triggerSource: source,
            result: result,
            startedAt: startedAt,
            completedAt: completed,
            durationMs: duration,
            summary: summary,
            details: details
        ))
        records.sort { $0.completedAt > $1.completedAt }
        prune(retentionDays: AppSettings.shared.privacyHistoryRetentionDays)
        save()
        return false
    }

    func prune(retentionDays: Int) {
        guard retentionDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
        let oldCount = records.count
        records.removeAll { $0.completedAt < cutoff }
        if records.count != oldCount { save() }
    }

    func reload() {
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            records = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let loaded = try? decoder.decode([PrivacyCheckRecord].self, from: data) else {
            records = []
            return
        }
        records = loaded.sorted { $0.completedAt > $1.completedAt }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(records)
            ConfigStore.atomicWrite(data, to: fileURL, backup: false)
        } catch {
            AppLog.error("Failed to save privacy check history", error: error)
        }
    }
}

struct PrivacyCheckHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var history = PrivacyCheckHistoryStore.shared
    @ObservedObject private var settings = AppSettings.shared
    @State private var typeFilter = L10n.t("privacy_all_types")
    @State private var sourceFilter = L10n.t("privacy_all_sources")
    @State private var resultFilter = L10n.t("privacy_all_results")
    @State private var dateFilter = L10n.t("privacy_all_time")
    @State private var startDate = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var endDate = Date()
    @State private var selectedRecord: PrivacyCheckRecord?
    @State private var sortOrder = [KeyPathComparator<PrivacyCheckRecord>(\.localTimeLabel, order: .reverse)]

    private var filtered: [PrivacyCheckRecord] {
        let cutoff: Date?
        if dateFilter == L10n.t("privacy_last24") {
            cutoff = Date().addingTimeInterval(-86_400)
        } else if dateFilter == L10n.t("privacy_last7") {
            cutoff = Date().addingTimeInterval(-7 * 86_400)
        } else if dateFilter == L10n.t("privacy_last30") {
            cutoff = Date().addingTimeInterval(-30 * 86_400)
        } else {
            cutoff = nil
        }
        let calendar = Calendar.current
        let customStart = calendar.startOfDay(for: startDate)
        let customEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)) ?? endDate
        return history.records.filter { record in
            (typeFilter == L10n.t("privacy_all_types") || record.typeLabel == typeFilter)
                && (sourceFilter == L10n.t("privacy_all_sources") || record.sourceLabel == sourceFilter)
                && (resultFilter == L10n.t("privacy_all_results") || record.resultLabel == resultFilter)
                && (cutoff == nil || record.completedAt >= cutoff!)
                && (dateFilter != L10n.t("privacy_custom_range") || (record.completedAt >= customStart && record.completedAt < customEnd))
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                filter(L10n.t("privacy_type"), value: $typeFilter, options: [L10n.t("privacy_all_types"), L10n.t("privacy_dns_leak"), L10n.t("privacy_webrtc")])
                filter(L10n.t("privacy_source"), value: $sourceFilter, options: [L10n.t("privacy_all_sources"), L10n.t("privacy_manual"), L10n.t("privacy_automatic")])
                filter(L10n.t("privacy_result"), value: $resultFilter, options: [L10n.t("privacy_all_results"), L10n.t("privacy_passed"), L10n.t("privacy_failed"), L10n.t("privacy_error")])
                filter(L10n.t("privacy_date_time"), value: $dateFilter, options: [L10n.t("privacy_all_time"), L10n.t("privacy_last24"), L10n.t("privacy_last7"), L10n.t("privacy_last30"), L10n.t("privacy_custom_range")])
            }
            if dateFilter == L10n.t("privacy_custom_range") {
                HStack {
                    DatePicker(L10n.t("privacy_from"), selection: $startDate, displayedComponents: .date)
                        .focusable()
                    DatePicker(L10n.t("privacy_to"), selection: $endDate, displayedComponents: .date)
                        .focusable()
                }
                .font(.caption)
            }
            if history.records.isEmpty {
                VStack(spacing: 8) {
                    Text(L10n.t("privacy_no_records"))
                    Text(L10n.t("privacy_no_records_hint"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                VStack(spacing: 8) {
                    Text(L10n.t("privacy_no_matches"))
                    Button(L10n.t("privacy_clear_filters")) {
                        typeFilter = L10n.t("privacy_all_types")
                        sourceFilter = L10n.t("privacy_all_sources")
                        resultFilter = L10n.t("privacy_all_results")
                        dateFilter = L10n.t("privacy_all_time")
                    }
                    .focusable()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(filtered, sortOrder: $sortOrder) {
                    TableColumn(L10n.t("privacy_type"), value: \.typeLabel).width(min: 100, ideal: 130)
                    TableColumn(L10n.t("privacy_source"), value: \.sourceLabel).width(min: 80, ideal: 100)
                    TableColumn(L10n.t("privacy_date_time"), value: \.localTimeLabel).width(min: 150, ideal: 190)
                    TableColumn(L10n.t("privacy_result"), value: \.resultLabel).width(min: 70, ideal: 90)
                    TableColumn(L10n.t("privacy_details")) { record in
                        Button(L10n.t("privacy_details") + "…") { selectedRecord = record }
                            .buttonStyle(.link)
                            .focusable()
                    }.width(min: 65, ideal: 80)
                }
                .focusable()
                .background(HistoryTableDoubleClickInstaller { table in
                    let row = table.clickedRow
                    guard filtered.indices.contains(row) else { return }
                    selectedRecord = filtered[row]
                })
            }
            HStack {
                Text(L10n.f("privacy_showing", filtered.count))
                    .foregroundStyle(.secondary)
                    .font(.caption)
                Spacer()
                Button(L10n.t("refresh")) { history.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                    .focusable()
                Button(L10n.t("privacy_close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .focusable()
            }
        }
        .padding(16)
        .frame(minWidth: 720, minHeight: 420)
        .onChange(of: settings.language) { _ in
            typeFilter = L10n.t("privacy_all_types")
            sourceFilter = L10n.t("privacy_all_sources")
            resultFilter = L10n.t("privacy_all_results")
            dateFilter = L10n.t("privacy_all_time")
        }
        .sheet(item: $selectedRecord) { record in
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("privacy_details_title")).font(.headline)
                LabeledContent(L10n.t("privacy_type"), value: record.typeLabel)
                LabeledContent(L10n.t("privacy_source"), value: record.sourceLabel)
                LabeledContent(L10n.t("privacy_result"), value: record.resultLabel)
                LabeledContent(L10n.t("privacy_completed"), value: record.completedAt.formatted(date: .numeric, time: .standard))
                if let duration = record.durationMs { LabeledContent(L10n.t("privacy_duration"), value: "\(duration) ms") }
                Text(record.summary)
                if !record.details.isEmpty {
                    Text(record.details)
                        .textSelection(.enabled)
                        .font(.caption)
                        .focusable()
                }
                HStack {
                    Spacer()
                    Button(L10n.t("privacy_close")) { selectedRecord = nil }
                        .keyboardShortcut(.cancelAction)
                        .focusable()
                }
            }
            .padding(20)
            .frame(minWidth: 420, minHeight: 260)
        }
    }

    private func filter(_ title: String, value: Binding<String>, options: [String]) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(minWidth: 105)
            .focusable()
        }
    }
}


private struct HistoryTableDoubleClickInstaller: NSViewRepresentable {
    var action: (NSTableView) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(from: view)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.action = action
        context.coordinator.install(from: nsView)
    }

    final class Coordinator: NSObject {
        var action: (NSTableView) -> Void
        private var attempts = 0
        init(action: @escaping (NSTableView) -> Void) { self.action = action }
        func install(from view: NSView) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                // Search the entire window hierarchy; .background placement may not share
                // a simple parent/child path with the Table's NSTableView.
                let root: NSView = view.window?.contentView ?? view.superview ?? view
                if let table = Self.findTableView(from: root) {
                    table.target = self
                    table.doubleAction = #selector(doubleClicked(_:))
                    self.attempts = 0
                } else if self.attempts < 30 {
                    self.attempts += 1
                    self.install(from: view)
                }
            }
        }
        @objc func doubleClicked(_ sender: NSTableView) { action(sender) }
        private static func findTableView(from view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews {
                if let table = findTableView(from: child) { return table }
            }
            return nil
        }
    }
}
