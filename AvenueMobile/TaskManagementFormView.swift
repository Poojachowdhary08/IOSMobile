// MARK: - Remaining View Pieces + Logic
import SwiftUI
import Combine
import UniformTypeIdentifiers
import PhotosUI
import AVFoundation
import Speech
import Network
import QuickLook

// MARK: - API / Config

let API_BASE_URL = "https://test.datso.io"

let SCHEDULE_API_TIMEOUT_MS: Double = 30000
let FILE_UPLOAD_API_TIMEOUT_MS: Double = 60000
let CHAT_API_TIMEOUT_MS: Double = 30000

// MARK: - Models

struct TaskManagementFormRouteParams: Codable, Hashable {
    var propertyId: String?
    var schedule_id: String?
    var schedule: String?
    var fromNotification: String?
    var first_name: String?
    var last_name: String?
    var email: String?
    var job_title: String?
    var employee_code: String?
    var phone_number: String?
    var projectId: String?
    var propertyName: String?
    var projectLocation: String?
}

struct Schedule: Codable, Hashable {
    var scheduleid: Int
    var phasename: String
    var status: String
    var remarks: String
    var startdate: String
    var enddate: String
    var property_id: String?
    var task_id: String?

    enum CodingKeys: String, CodingKey {
        case scheduleid, phasename, status, remarks, startdate, enddate, property_id, task_id
    }

    init(scheduleid: Int, phasename: String, status: String, remarks: String,
         startdate: String, enddate: String, property_id: String? = nil, task_id: String? = nil) {
        self.scheduleid  = scheduleid
        self.phasename   = phasename
        self.status      = status
        self.remarks     = remarks
        self.startdate   = startdate
        self.enddate     = enddate
        self.property_id = property_id
        self.task_id     = task_id
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scheduleid  = try c.decode(Int.self,    forKey: .scheduleid)
        phasename   = try c.decode(String.self, forKey: .phasename)
        status      = try c.decode(String.self, forKey: .status)
        remarks     = (try? c.decode(String.self, forKey: .remarks)) ?? ""
        startdate   = try c.decode(String.self, forKey: .startdate)
        enddate     = try c.decode(String.self, forKey: .enddate)
        property_id = try? c.decode(String.self, forKey: .property_id)
        if let intVal = try? c.decode(Int.self, forKey: .task_id) {
            task_id = String(intVal)
        } else {
            task_id = try? c.decode(String.self, forKey: .task_id)
        }
    }
}

struct TaskUpdateItem: Codable, Hashable, Identifiable {
    var localId: String = UUID().uuidString
    var id: String { localId }

    let update_id: FlexibleID?
    let engineer_name: String?
    let update_text: String?
    let created_at: String
    let files: [TaskAttachment]?
    var send_state: String?

    var updateIdString: String? { update_id?.stringValue }

    init(
        localId: String = UUID().uuidString,
        update_id: FlexibleID?,
        engineer_name: String?,
        update_text: String?,
        created_at: String,
        files: [TaskAttachment]?,
        send_state: String? = nil
    ) {
        self.localId = localId
        self.update_id = update_id
        self.engineer_name = engineer_name
        self.update_text = update_text
        self.created_at = created_at
        self.files = files
        self.send_state = send_state
    }

    enum CodingKeys: String, CodingKey {
        case localId, update_id, engineer_name, update_text, created_at, files, send_state
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        localId       = (try? c.decode(String.self, forKey: .localId)) ?? UUID().uuidString
        update_id     = try? c.decode(FlexibleID.self, forKey: .update_id)
        engineer_name = try? c.decode(String.self, forKey: .engineer_name)
        update_text   = try? c.decode(String.self, forKey: .update_text)
        created_at    = (try? c.decode(String.self, forKey: .created_at)) ?? ISO8601DateFormatter().string(from: Date())
        files         = try? c.decode([TaskAttachment].self, forKey: .files)
        send_state    = try? c.decode(String.self, forKey: .send_state)
    }
}

enum FlexibleID: Codable, Hashable {
    case int(Int)
    case string(String)

    var stringValue: String {
        switch self {
        case .int(let v): return String(v)
        case .string(let v): return v
        }
    }

    init(_ value: String) { self = .string(value) }
    init(_ value: Int)    { self = .int(value) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) { self = .int(intVal); return }
        if let strVal = try? container.decode(String.self) { self = .string(strVal); return }
        throw DecodingError.typeMismatch(
            FlexibleID.self,
            DecodingError.Context(codingPath: decoder.codingPath,
                                  debugDescription: "Expected Int or String"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let v):    try container.encode(v)
        case .string(let v): try container.encode(v)
        }
    }
}

struct TaskAttachment: Codable, Hashable, Identifiable {
    var id: String { file_url ?? uri ?? UUID().uuidString }
    var file_name: String?
    var file_url: String?
    var uri: String?
    var type: String?
    var localFilePath: String?
}

struct StatusAction: Identifiable, Hashable {
    let id = UUID()
    let key: String
    let label: String
    let value: String
}

struct UserDetails: Codable, Hashable {
    var first_name: String
    var last_name: String
    var email: String
    var job_title: String
    var employee_code: String
    var phone_number: String
}

struct OutboxItem: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var createdAt: String = ISO8601DateFormatter().string(from: Date())
    var tries: Int = 0
    var nextTryAt: String? = nil

    var scheduleId: Int
    var taskId: String?
    var propertyId: String
    var engineerName: String
    var employeeCode: String
    var phaseName: String
    var status: String
    var startISODate: String
    var endISODate: String
    var applyToAll: Bool
    var updateText: String
    var sendTarget: String
    var files: [CachedFile]
}

struct CachedFile: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var uri: String
    var name: String
    var type: String
    var localPath: String?
}

struct HoldResumeResponse: Codable {
    let message: String?
    let detail: String?
}

struct ScheduleUpdateResponse: Codable {
    let updates: [TaskUpdateItem]?
    let schedule: Schedule?
    let data: ScheduleContainer?
    let task_schedule: Schedule?
    let result: ScheduleContainer?

    struct ScheduleContainer: Codable {
        let schedule: Schedule?
        let updates: [TaskUpdateItem]?
    }
}

struct TaskIdResponse: Codable {
    private let _task_id: FlexibleID?
    private let _id: FlexibleID?
    private let _taskId: FlexibleID?
    private let data: TaskIdData?

    struct TaskIdData: Codable {
        let task_id: FlexibleID?
        let id: FlexibleID?
    }

    enum CodingKeys: String, CodingKey {
        case _task_id = "task_id"
        case _id      = "id"
        case _taskId  = "taskId"
        case data
    }

    var task_id: String? {
        let candidates: [FlexibleID?] = [_task_id, data?.task_id, data?.id, _id, _taskId]
        for c in candidates {
            if let v = c?.stringValue, !v.isEmpty, v != "0", v != "null" { return v }
        }
        return nil
    }
}

// MARK: - Helpers

enum ConnQuality: String {
    case offline
    case online
}

enum SendTarget: String {
    case customer
    case employee
}

enum ModalType {
    case hold
    case resume
}

let NAME_COLORS: [Color] = [
    Color(hex: "#D32F2F"), Color(hex: "#1976D2"), Color(hex: "#388E3C"),
    Color(hex: "#F57C00"), Color(hex: "#7B1FA2"), Color(hex: "#0097A7"),
    Color(hex: "#FBC02D"), Color(hex: "#5D4037"), Color(hex: "#0288D1"),
    Color(hex: "#C2185B")
]

func getColorForName(_ name: String) -> Color {
    let hash = name.reduce(0) { $0 + Int($1.asciiValue ?? 0) }
    return NAME_COLORS[abs(hash) % NAME_COLORS.count]
}

func ymd(_ date: Date) -> String {
    let fmt = DateFormatter()
    fmt.dateFormat = "yyyy-MM-dd"
    fmt.timeZone = TimeZone.current
    return fmt.string(from: date)
}

func parseYMD(_ string: String?) -> Date {
    guard let string, !string.isEmpty else { return Date() }

    let ist = TimeZone(identifier: "Asia/Kolkata")!

    // iOS DateFormatter only supports up to 3 fractional-second digits (SSS).
    // Python sends 6-digit microseconds e.g. "2026-03-17T12:52:29.050355"
    // Passing SSSSSS to DateFormatter causes an abort/crash — truncate to 3 digits first.
    func truncateFractionalSeconds(_ s: String) -> String {
        guard let tRange = s.range(of: "T"),
              let dotRange = s.range(of: ".", range: tRange.upperBound..<s.endIndex)
        else { return s }
        let fracStart = dotRange.upperBound
        let fracDigits = s[fracStart...].prefix(while: { $0.isNumber })
        guard fracDigits.count > 3 else { return s }
        let suffix = String(s[s.index(fracStart, offsetBy: fracDigits.count)...])
        return String(s[..<fracStart]) + String(fracDigits.prefix(3)) + suffix
    }

    let safe = truncateFractionalSeconds(string)

    // Detect explicit timezone suffix (Z or numeric offset)
    let hasOffset = safe.hasSuffix("Z")
        || safe.contains("+00") || safe.contains("+05") || safe.contains("+01")
        || safe.contains("+02") || safe.contains("+03") || safe.contains("+04")
        || safe.contains("+06") || safe.contains("+07") || safe.contains("+08")
        || safe.contains("+09") || safe.contains("+10") || safe.contains("+11")
        || safe.contains("+12")

    if hasOffset {
        let isoFull = ISO8601DateFormatter()
        isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFull.date(from: safe) { return d }

        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]
        if let d = isoBasic.date(from: safe) { return d }
    }

    // No timezone suffix — server is in IST, parse directly as IST.
    // With milliseconds e.g. "2026-03-17T12:52:29.050"
    let fmtMilli = DateFormatter()
    fmtMilli.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"
    fmtMilli.timeZone = ist
    fmtMilli.locale = Locale(identifier: "en_US_POSIX")
    if let d = fmtMilli.date(from: safe) { return d }

    // Without fractional seconds e.g. "2026-03-17T12:52:29"
    let fmtSec = DateFormatter()
    fmtSec.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    fmtSec.timeZone = ist
    fmtSec.locale = Locale(identifier: "en_US_POSIX")
    if let d = fmtSec.date(from: safe) { return d }

    // Date-only e.g. "2026-03-17"
    let fmtDate = DateFormatter()
    fmtDate.dateFormat = "yyyy-MM-dd"
    fmtDate.timeZone = ist
    fmtDate.locale = Locale(identifier: "en_US_POSIX")
    if let d = fmtDate.date(from: safe) { return d }

    return Date()
}

// Server timestamps are already in IST (no timezone suffix).
// parseYMD reads them as IST → we just format in IST to display correctly.
func convertUTCToIST(_ utcDateStr: String) -> String {
    guard !utcDateStr.isEmpty else { return "—" }
    let date = parseYMD(utcDateStr)
    let fmt = DateFormatter()
    fmt.dateFormat = "dd MMM yyyy, HH:mm"
    fmt.locale = Locale(identifier: "en_GB")
    fmt.timeZone = TimeZone(identifier: "Asia/Kolkata")
    return fmt.string(from: date)
}

func today() -> Date { Date() }

func yester() -> Date {
    Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
}

func isSameDay(_ a: Date, _ b: Date) -> Bool {
    Calendar.current.isDate(a, inSameDayAs: b)
}

func addDays(_ date: Date, _ days: Int) -> Date {
    Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
}

func delay(_ ms: UInt64) async {
    try? await Task.sleep(nanoseconds: ms * 1_000_000)
}

func isImageUrl(_ url: String) -> Bool {
    let clean = url.split(separator: "?").first.map(String.init) ?? url
    let lower = clean.lowercased()
    return lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png")
        || lower.hasSuffix(".gif") || lower.hasSuffix(".webp") || lower.hasSuffix(".heic")
}

func isImageAttachment(_ file: TaskAttachment) -> Bool {
    let url  = (file.file_url ?? file.uri ?? "").lowercased()
    let name = (file.file_name ?? "").lowercased()
    let type = (file.type ?? "").lowercased()
    if isImageUrl(url) || isImageUrl(name) { return true }
    if type.hasPrefix("image/") { return true }
    return false
}

func isImageFileLocal(_ file: CachedFile) -> Bool {
    let name = file.name.lowercased()
    let type = file.type.lowercased()
    return type.hasPrefix("image/") || name.hasSuffix(".jpg") || name.hasSuffix(".jpeg")
        || name.hasSuffix(".png") || name.hasSuffix(".gif") || name.hasSuffix(".webp")
        || name.hasSuffix(".heic")
}

func formatFileName(propertyId: String, originalName: String) -> String {
    let now = Date()
    let fmt = DateFormatter()
    fmt.dateFormat = "dd-MM-yyyy_hh-mm-ss_a"
    let formatted = fmt.string(from: now).lowercased()
    let ext = (originalName as NSString).pathExtension
    let extPart = ext.isEmpty ? "" : ".\(ext)"
    return "\(propertyId)_\(formatted)\(extPart)"
}

func prettyStatus(_ s: String?) -> String {
    guard let s, !s.isEmpty else { return "—" }
    return s.uppercased()
}

func fmtDMY(_ iso: String?) -> String {
    guard let iso else { return "—" }
    let d = parseYMD(iso)
    let fmt = DateFormatter()
    fmt.dateFormat = "dd MMM yyyy"
    return fmt.string(from: d)
}

func getStatusStyle(_ s: String?) -> (bg: Color, fg: Color, bd: Color) {
    let v = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    switch v {
    case "completed":
        return (Color(hex: "#E8F5E9"), Color(hex: "#2E7D32"), Color(hex: "#C8E6C9"))
    case "in progress":
        return (Color(hex: "#FFF3E0"), Color(hex: "#C67C00"), Color(hex: "#FFE0B2"))
    case "on hold":
        return (Color(hex: "#FFEBEE"), Color(hex: "#C62828"), Color(hex: "#FFCDD2"))
    case "pending":
        return (Color(hex: "#E3F2FD"), Color(hex: "#1565C0"), Color(hex: "#BBDEFB"))
    default:
        return (Color(hex: "#F3F4F6"), Color(hex: "#374151"), Color(hex: "#E5E7EB"))
    }
}

func isRetryableStatus(_ s: Int) -> Bool {
    s == 408 || s == 429 || (500...599).contains(s)
}

func isTransientNetError(_ error: Error) -> Bool {
    let msg = error.localizedDescription.lowercased()
    return msg.contains("timeout") || msg.contains("network") || msg.contains("connection")
        || msg.contains("socket") || msg.contains("offline") || msg.contains("internet")
}

extension Color {
    init(hex: String) {
        let clean = hex.replacingOccurrences(of: "#", with: "")
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r, g, b: UInt64
        switch clean.count {
        case 6: (r, g, b) = ((int >> 16) & 0xff, (int >> 8) & 0xff, int & 0xff)
        default: (r, g, b) = (0, 0, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }
}

extension View {
    func cardShadow() -> some View {
        self.shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)
    }
}

// MARK: - Telemetry

func trackScreen(_ name: String, meta: [String: Any] = [:]) { print("[Telemetry] screen=\(name)") }
func trackUI(element: String, action: String, extra: [String: Any] = [:]) { print("[Telemetry] ui \(element) \(action)") }
func trackEvent(_ name: String, meta: [String: Any] = [:]) { print("[Telemetry] event=\(name)") }
func updateDynamicContext(_ context: [String: Any]) { print("[Telemetry] context updated") }
func clearDynamicContext() { print("[Telemetry] context cleared") }
func flushTelemetry() async { print("[Telemetry] flush") }

// MARK: - Network Monitor

final class NetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true
    @Published var quality: ConnQuality = .online

    private let monitor = NWPathMonitor()
    private let queue   = DispatchQueue(label: "network.monitor.queue")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                let online = path.status == .satisfied
                self?.isOnline = online
                self?.quality  = online ? .online : .offline
            }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}

// MARK: - Speech Manager

final class SpeechRecognizerManager: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var voiceError: String? = nil
    @Published var transcript: String = ""

    private let audioEngine      = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-IN"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func requestPermissions() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                AVAudioSession.sharedInstance().requestRecordPermission { mic in
                    continuation.resume(returning: status == .authorized && mic)
                }
            }
        }
    }

    func startListening() async {
        voiceError = nil
        let granted = await requestPermissions()
        guard granted else {
            await MainActor.run { self.voiceError = "Microphone or speech permission denied" }
            return
        }
        stopListening()
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            recognitionRequest?.shouldReportPartialResults = true
            let inputNode = audioEngine.inputNode
            let format    = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            transcript  = ""
            recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest!) { [weak self] result, error in
                DispatchQueue.main.async {
                    if let result { self?.transcript = result.bestTranscription.formattedString }
                    if error != nil || result?.isFinal == true { self?.stopListening() }
                }
            }
        } catch {
            await MainActor.run { self.voiceError = error.localizedDescription; self.isListening = false }
        }
    }

    func stopListening() {
        if audioEngine.isRunning { audioEngine.stop(); audioEngine.inputNode.removeTap(onBus: 0) }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil; recognitionRequest = nil; isListening = false
    }
}

// MARK: - Outbox Manager

final class OutboxManager {
    static let shared = OutboxManager()
    private let outboxKey = "tmf_outbox_items"

    func initOutbox() { print("[Outbox] init") }

    func enqueue(_ item: OutboxItem) async throws {
        var all = loadOutbox(); all.append(item); saveOutbox(all)
    }

    func flush(headers: [String: String]) async throws { print("[Outbox] flush") }

    func cacheFileIfNeeded(_ file: CachedFile) async throws -> CachedFile { file }

    func loadOutbox() -> [OutboxItem] {
        guard let data = UserDefaults.standard.data(forKey: outboxKey),
              let decoded = try? JSONDecoder().decode([OutboxItem].self, from: data)
        else { return [] }
        return decoded
    }

    func saveOutbox(_ items: [OutboxItem]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: outboxKey)
        }
    }
}

// MARK: - File Picker Models

struct PickedLocalFile: Identifiable, Hashable {
    let id = UUID()
    var uri: String
    var name: String
    var type: String
    var localFilePath: String?
}

struct ShareSheetFilePreviewItem: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - QuickLook

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let c = QLPreviewController(); c.dataSource = context.coordinator; return c
    }
    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}

// MARK: - UIKit Wrappers

struct DocumentPickerView: UIViewControllerRepresentable {
    var onPick: ([PickedLocalFile]) -> Void
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let c = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.item], asCopy: true)
        c.allowsMultipleSelection = true; c.delegate = context.coordinator; return c
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: ([PickedLocalFile]) -> Void
        init(onPick: @escaping ([PickedLocalFile]) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.map {
                PickedLocalFile(uri: $0.absoluteString, name: $0.lastPathComponent,
                                type: UTType(filenameExtension: $0.pathExtension)?.preferredMIMEType ?? "application/octet-stream",
                                localFilePath: $0.path)
            })
        }
    }
}

struct PhotoPickerView: UIViewControllerRepresentable {
    var sourceType: UIImagePickerController.SourceType
    var onPick: ([PickedLocalFile]) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = sourceType; c.delegate = context.coordinator
        c.allowsEditing = false; c.mediaTypes = ["public.image"]; return c
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        var onPick: ([PickedLocalFile]) -> Void
        init(onPick: @escaping ([PickedLocalFile]) -> Void) { self.onPick = onPick }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            defer { picker.dismiss(animated: true) }
            guard let image = info[.originalImage] as? UIImage else { return }
            let fileName = "image_\(Int(Date().timeIntervalSince1970)).jpg"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            if let data = image.jpegData(compressionQuality: 0.75) {
                try? data.write(to: url)
                onPick([PickedLocalFile(uri: url.absoluteString, name: fileName, type: "image/jpeg", localFilePath: url.path)])
            }
        }
    }
}

// MARK: - Main View

private struct ImagePreviewItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
}

struct TaskManagementFormView: View {
    let params: TaskManagementFormRouteParams
    var onBack: (() -> Void)? = nil
    var onHome: (() -> Void)? = nil
    var onNavigateSection: ((Int, String, String, String, UserDetails) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var speechManager  = SpeechRecognizerManager()

    @State private var updates: [TaskUpdateItem]      = []
    @State private var pendingLocal: [TaskUpdateItem] = []

    @State private var loading   = true
    @State private var taskId: String? = nil
    @State private var connQuality: ConnQuality = .online

    @State private var phasename: String = ""
    @State private var status:    String = ""
    @State private var startDate: Date   = Date()
    @State private var endDate:   Date   = Date()

    @State private var applyToAll       = true
    @State private var previewImageItem: ImagePreviewItem? = nil
    @State private var newUpdateText    = ""
    @State private var newUpdateFiles: [PickedLocalFile] = []

    @State private var selectedSendTarget: SendTarget = .employee
    @State private var selectedSection: Int = 2

    @State private var updateTaskOpen   = false
    @State private var showResumeDialog = false
    @State private var resumeReason     = ""
    @State private var resumeLoading    = false

    @State private var modalType: ModalType? = nil
    @State private var holdReason = ""
    @State private var holdType   = ""
    @State private var holdLoading = false

    @State private var showStatusActionSheet     = false
    @State private var showAttachmentSourceSheet = false
    @State private var showDocumentPicker        = false
    @State private var showGalleryPicker         = false
    @State private var showCameraPicker          = false

    @State private var showAlert    = false
    @State private var alertTitle   = ""
    @State private var alertMessage = ""

    @State private var showCompletedDateChooser  = false
    @State private var showInProgressDateChooser = false
    @State private var pendingSendAfterGuard: SendTarget? = nil

    @State private var scheduleLocal: Schedule? = nil
    @State private var quickLookFile: ShareSheetFilePreviewItem? = nil
    @State private var isSending = false
    @State private var lastVoiceTranscript: String = ""

    private let footerItems: [AppFooterNavItem] = [
        .init(id: 0, title: "Back",      iconName: "arrow-back-outline"),
        .init(id: 2, title: "Schedules", iconName: "calendar-outline"),
        .init(id: 3, title: "Inventory", iconName: "list-outline"),
        .init(id: 4, title: "Labour",    iconName: "people-outline"),
        .init(id: 5, title: "Documents", iconName: "document-text-outline"),
        .init(id: 7, title: "Review",    iconName: "construct-outline")
    ]

    private var schedule: Schedule? {
        guard let json    = params.schedule?.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(Schedule.self, from: json)
        else { return nil }
        return decoded
    }

    private var firstName:       String { params.first_name     ?? "" }
    private var employeeCode:    String { params.employee_code  ?? "" }
    private var propertyId:      String { params.propertyId     ?? "" }
    private var projectId:       String { params.projectId      ?? "" }
    private var propertyName:    String { params.propertyName   ?? "" }
    private var projectLocation: String { params.projectLocation ?? "" }

    private var userDetails: UserDetails {
        UserDetails(first_name: params.first_name ?? "", last_name: params.last_name ?? "",
                    email: params.email ?? "", job_title: params.job_title ?? "",
                    employee_code: params.employee_code ?? "", phone_number: params.phone_number ?? "")
    }

    private var empName: String { firstName.isEmpty ? "Unknown Engineer" : firstName }
    private var displayStatus: String { status.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var statusColors: (bg: Color, fg: Color, bd: Color) { getStatusStyle(scheduleLocal?.status) }

    // combinedUpdates merges server updates with pending/failed local items,
    // deduplicating so a locally-optimistic bubble disappears once the server
    // confirms the same message (matched by text + 5-minute time window).
    private var combinedUpdates: [TaskUpdateItem] {
        // Build a set of "fingerprints" from confirmed server updates so we can
        // suppress any pending local bubble that the server has already echoed back.
        struct Fingerprint: Hashable {
            let name: String
            let text: String
            let minute: Int   // truncated to 5-min bucket to tolerate clock skew
        }

        let serverFingerprints: Set<Fingerprint> = Set(updates.compactMap { item in
            guard let name = item.engineer_name,
                  let text = item.update_text, !text.isEmpty else { return nil }
            let ts = Int(parseYMD(item.created_at).timeIntervalSince1970)
            return Fingerprint(name: name, text: text, minute: ts / 300)
        })

        let filteredPending = pendingLocal.filter { pending in
            // Always keep failed bubbles so the user can retry
            if pending.send_state == "failed" { return true }
            if let uid = pending.update_id?.stringValue,
               uid.hasPrefix("failed_") { return true }

            // Suppress a pending bubble if the server already echoed it back
            guard let name = pending.engineer_name,
                  let text = pending.update_text, !text.isEmpty else { return true }
            let ts = Int(parseYMD(pending.created_at).timeIntervalSince1970)
            let fp = Fingerprint(name: name, text: text, minute: ts / 300)
            return !serverFingerprints.contains(fp)
        }

        return (updates + filteredPending)
            .sorted { parseYMD($0.created_at) < parseYMD($1.created_at) }
    }

    private var canSendNow: Bool {
        let textOK  = !newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let filesOK = !newUpdateFiles.isEmpty
        return (textOK || filesOK) && !isSending
    }

    var body: some View {
        baseBodyView
            .navigationBarHidden(true)
            .toolbar(.hidden, for: .navigationBar)
            .modifier(TaskManagementLifecycleModifier(
                networkMonitor: networkMonitor,
                speechManager:  speechManager,
                connQuality:    $connQuality,
                showDocumentPicker:        $showDocumentPicker,
                showGalleryPicker:         $showGalleryPicker,
                showCameraPicker:          $showCameraPicker,
                previewImageURL:           .constant(nil),
                quickLookFile:             $quickLookFile,
                showAlert:                 $showAlert,
                alertTitle:                alertTitle,
                alertMessage:              alertMessage,
                showStatusActionSheet:     $showStatusActionSheet,
                showAttachmentSourceSheet: $showAttachmentSourceSheet,
                showCompletedDateChooser:  $showCompletedDateChooser,
                showInProgressDateChooser: $showInProgressDateChooser,
                updateTaskOpen:            $updateTaskOpen,
                modalType:                 $modalType,
                showResumeDialog:          $showResumeDialog,
                holdSheet:        AnyView(holdSheet),
                resumeSheet:      AnyView(resumeSheet),
                updateTaskSheet:  AnyView(updateTaskSheet),
                getStatusActions: { getStatusActions(status) },
                onBootstrap:      bootstrap,
                onDisappearAction: { speechManager.stopListening(); clearDynamicContext() },
                onNetworkBackOnline: { Task { await flushThenRefresh() } },
                onTranscriptChange:  { value in appendTranscript(value) },
                onDocumentPicked: { files in
                    newUpdateFiles.append(contentsOf: files.map {
                        PickedLocalFile(uri: $0.uri, name: formatFileName(propertyId: propertyId, originalName: $0.name),
                                        type: $0.type, localFilePath: $0.localFilePath)
                    })
                },
                onGalleryPicked: { files in
                    newUpdateFiles.append(contentsOf: files.map {
                        PickedLocalFile(uri: $0.uri, name: formatFileName(propertyId: propertyId, originalName: $0.name),
                                        type: $0.type, localFilePath: $0.localFilePath)
                    })
                },
                onCameraPicked: { files in
                    newUpdateFiles.append(contentsOf: files.map {
                        PickedLocalFile(uri: $0.uri, name: formatFileName(propertyId: propertyId, originalName: $0.name),
                                        type: $0.type, localFilePath: $0.localFilePath)
                    })
                },
                onPreviewDismiss: { previewImageItem = nil },
                onStatusActionSelected: { option in
                    if option.key == "resume" { resumeReason = ""; showResumeDialog = true }
                    else if option.key == "hold" { holdReason = ""; holdType = ""; modalType = .hold }
                    else { onStatusChange(option.value) }
                },
                onChooseTodayCompleted:     { endDate = today();   if let t = pendingSendAfterGuard { pendingSendAfterGuard = nil; Task { await handleCombinedUpdate(sendTarget: t) } } },
                onChooseYesterdayCompleted: { endDate = yester();  if let t = pendingSendAfterGuard { pendingSendAfterGuard = nil; Task { await handleCombinedUpdate(sendTarget: t) } } },
                onChooseTodayInProgress:    { startDate = today(); if let t = pendingSendAfterGuard { pendingSendAfterGuard = nil; Task { await handleCombinedUpdate(sendTarget: t) } } },
                onChooseYesterdayInProgress:{ startDate = yester();if let t = pendingSendAfterGuard { pendingSendAfterGuard = nil; Task { await handleCombinedUpdate(sendTarget: t) } } }
            ))
            .sheet(item: $previewImageItem) { item in
                ZStack(alignment: .topTrailing) {
                    Color.black.ignoresSafeArea()
                    ZoomableImageView(url: item.url)
                    Button { previewImageItem = nil } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 34)).foregroundStyle(.white).padding()
                    }
                }
            }
            .sheet(item: $quickLookFile) { file in QuickLookPreview(url: file.url) }
    }

    @ViewBuilder
    private var baseBodyView: some View {
        if schedule == nil { missingScheduleView }
        else if loading    { loadingView }
        else               { contentView }
    }

    // MARK: - Lifecycle modifier

    private struct TaskManagementLifecycleModifier: ViewModifier {
        @ObservedObject var networkMonitor: NetworkMonitor
        @ObservedObject var speechManager:  SpeechRecognizerManager

        @Binding var connQuality: ConnQuality
        @Binding var showDocumentPicker: Bool
        @Binding var showGalleryPicker:  Bool
        @Binding var showCameraPicker:   Bool
        @Binding var previewImageURL: URL?
        @Binding var quickLookFile: ShareSheetFilePreviewItem?
        @Binding var showAlert: Bool
        let alertTitle: String
        let alertMessage: String
        @Binding var showStatusActionSheet:     Bool
        @Binding var showAttachmentSourceSheet: Bool
        @Binding var showCompletedDateChooser:  Bool
        @Binding var showInProgressDateChooser: Bool
        @Binding var updateTaskOpen:   Bool
        @Binding var modalType:        ModalType?
        @Binding var showResumeDialog: Bool

        let holdSheet:       AnyView
        let resumeSheet:     AnyView
        let updateTaskSheet: AnyView
        let getStatusActions: () -> [StatusAction]

        let onBootstrap:           () -> Void
        let onDisappearAction:     () -> Void
        let onNetworkBackOnline:   () -> Void
        let onTranscriptChange:    (String) -> Void
        let onDocumentPicked:      ([PickedLocalFile]) -> Void
        let onGalleryPicked:       ([PickedLocalFile]) -> Void
        let onCameraPicked:        ([PickedLocalFile]) -> Void
        let onPreviewDismiss:      () -> Void
        let onStatusActionSelected:(StatusAction) -> Void
        let onChooseTodayCompleted:      () -> Void
        let onChooseYesterdayCompleted:  () -> Void
        let onChooseTodayInProgress:     () -> Void
        let onChooseYesterdayInProgress: () -> Void

        func body(content: Content) -> some View {
            updateAndHoldResumeSheets(alertsAndDialogs(documentAndPhotoSheets(
                content
                    .onAppear(perform: onBootstrap)
                    .onDisappear(perform: onDisappearAction)
                    .onChange(of: networkMonitor.quality) { _, v in
                        connQuality = v
                        if v == .online { onNetworkBackOnline() }
                    }
                    .onChange(of: speechManager.transcript) { _, v in onTranscriptChange(v) }
            )))
        }

        private func documentAndPhotoSheets<V: View>(_ v: V) -> some View {
            v
                .sheet(isPresented: $showDocumentPicker) { DocumentPickerView(onPick: onDocumentPicked) }
                .sheet(isPresented: $showGalleryPicker)  { PhotoPickerView(sourceType: .photoLibrary, onPick: onGalleryPicked) }
                .sheet(isPresented: $showCameraPicker)   { PhotoPickerView(sourceType: .camera, onPick: onCameraPicked) }
        }

        private func alertsAndDialogs<V: View>(_ v: V) -> some View {
            v
                .alert(alertTitle, isPresented: $showAlert) { Button("OK", role: .cancel) {} } message: { Text(alertMessage) }
                .confirmationDialog("Choose Action", isPresented: $showStatusActionSheet, titleVisibility: .visible) {
                    ForEach(getStatusActions()) { o in Button(o.label) { onStatusActionSelected(o) } }
                    Button("Cancel", role: .cancel) {}
                }
                .confirmationDialog("Attach File", isPresented: $showAttachmentSourceSheet, titleVisibility: .visible) {
                    Button("Camera")    { showCameraPicker   = true }
                    Button("Gallery")   { showGalleryPicker  = true }
                    Button("Documents") { showDocumentPicker = true }
                    Button("Cancel", role: .cancel) {}
                }
                .confirmationDialog("End Date required", isPresented: $showCompletedDateChooser, titleVisibility: .visible) {
                    Button("Today")     { onChooseTodayCompleted() }
                    Button("Yesterday") { onChooseYesterdayCompleted() }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("This task is marked Completed. Choose an End Date.") }
                .confirmationDialog("Start Date required", isPresented: $showInProgressDateChooser, titleVisibility: .visible) {
                    Button("Today")     { onChooseTodayInProgress() }
                    Button("Yesterday") { onChooseYesterdayInProgress() }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("This task is In Progress. Choose a Start Date.") }
        }

        private func updateAndHoldResumeSheets<V: View>(_ v: V) -> some View {
            v
                .sheet(isPresented: $updateTaskOpen) {
                    updateTaskSheet.presentationDetents([.large]).presentationDragIndicator(.visible)
                }
                .sheet(isPresented: Binding(get: { modalType == .hold }, set: { if !$0 { modalType = nil } })) {
                    holdSheet.presentationDetents([.medium])
                }
                .sheet(isPresented: $showResumeDialog) {
                    resumeSheet.presentationDetents([.medium])
                }
        }
    }

    // MARK: - Sub-views

    private var missingScheduleView: some View {
        VStack(spacing: 20) {
            Text("Error: No schedule provided.").foregroundStyle(.red).font(.headline)
            Button { goBackSafe() } label: {
                Text("Back to Schedules").foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Color.blue).clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "#F7FAFC"))
    }

    private var loadingView: some View {
        VStack { ProgressView().scaleEffect(1.3) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "#F7FAFC"))
    }

    private var contentView: some View {
        VStack(spacing: 0) {
            headerView

            if connQuality == .offline {
                HStack {
                    Text("You're offline — updates will be queued\(pendingLocal.isEmpty ? "" : " (\(pendingLocal.count))")")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: "#C93030"))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6).background(Color(hex: "#FFD7D7"))
            }

            VStack(spacing: 10) {
                taskCardView
                chatListView
                composerView
            }
            .padding(.horizontal, 8).padding(.top, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(hex: "#F7FAFC"))

            AppFooterNav(
                items: footerItems,
                selectedSection: selectedSection,
                online: networkMonitor.isOnline,
                isDisabledOffline: isDisabledOffline(_:),
                onSelect: onFooterSelect,
                colors: AppFooterNavColors(
                    border:       Color(red: 229/255, green: 231/255, blue: 235/255),
                    accent:       Color(red: 44/255,  green: 123/255, blue: 229/255),
                    accentSoft:   Color(red: 232/255, green: 241/255, blue: 1.0),
                    muted:        Color(red: 156/255, green: 163/255, blue: 175/255),
                    disabledText: Color(red: 154/255, green: 160/255, blue: 166/255)
                )
            )
        }
        .background(Color(hex: "#F7FAFC"))
    }

    private var headerView: some View {
        HStack(alignment: .center, spacing: 0) {
            Button { trackUI(element: "header_back_button", action: "click"); goBackSafe() } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(Color(hex: "#5A5A5C"))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)

            Spacer()
            Text("Schedule Updates").font(.system(size: 16, weight: .heavy)).foregroundStyle(Color(hex: "#111827")).lineLimit(1)
            Spacer()

            Button { trackUI(element: "header_home_button", action: "click"); onHome?() } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(Color(hex: "#5A5A5C"))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)
        }
        .frame(height: 56).padding(.horizontal, 12).background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: "#EAEAEA")).frame(height: 1) }
    }

    private var taskCardView: some View {
        let st = statusColors
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(scheduleLocal?.phasename ?? "-").font(.system(size: 16, weight: .heavy)).foregroundStyle(.black)
                HStack(spacing: 8) {
                    Text("#\(propertyId.isEmpty ? (scheduleLocal?.property_id ?? "-") : propertyId) • Residential")
                        .font(.system(size: 12)).foregroundStyle(Color(hex: "#6B7280"))
                    Text(prettyStatus(scheduleLocal?.status))
                        .font(.system(size: 11, weight: .heavy)).foregroundStyle(st.fg)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(st.bg)
                        .overlay(RoundedRectangle(cornerRadius: 999).stroke(st.bd, lineWidth: 1))
                        .clipShape(Capsule())
                }
                Text("\(fmtDMY(scheduleLocal?.startdate)) - \(fmtDMY(scheduleLocal?.enddate))")
                    .font(.system(size: 12)).foregroundStyle(Color(hex: "#6B7280"))
            }
            Spacer()
            Button { updateTaskOpen = true } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(hex: "#2F80ED"))
                    .frame(width: 34, height: 34).background(Color(hex: "#EAF2FF"))
                    .overlay(Circle().stroke(Color(hex: "#CFE0FF"), lineWidth: 1)).clipShape(Circle())
            }
        }
        .padding(14).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14)).cardShadow()
    }

    private var chatListView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(combinedUpdates) { item in renderUpdate(item).id(item.id) }
                }
                .padding(.vertical, 10)
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#DDDDDD"), lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                if let last = combinedUpdates.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: combinedUpdates.count) { _, _ in
                if let last = combinedUpdates.last?.id {
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
    }

    // MARK: - Composer

    private var composerView: some View {
        VStack(spacing: 8) {
            recipientTabs
            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    selectedSendTarget == .customer ? "Message to Customer..." : "Internal Engineer update...",
                    text: $newUpdateText, axis: .vertical
                )
                .textFieldStyle(.plain)
                .padding(.horizontal, 10).padding(.vertical, 10)
                .background(Color(hex: "#F9FAFB"))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#A2A2A3"), lineWidth: 1))
                .lineLimit(1...6)

                Button { showAttachmentSourceSheet = true } label: {
                    Image(systemName: "plus.circle.fill").font(.system(size: 28)).foregroundStyle(Color(hex: "#1976D2"))
                }
                Button { Task { await toggleListening() } } label: {
                    Image(systemName: speechManager.isListening ? "mic.fill" : "mic")
                        .font(.system(size: 24))
                        .foregroundStyle(speechManager.isListening ? Color.red : Color(hex: "#1976D2"))
                }
                Button { Task { await handleSend() } } label: {
                    if isSending { ProgressView().tint(Color(hex: "#007BFF")) }
                    else {
                        Image(systemName: "paperplane.fill").font(.system(size: 22))
                            .foregroundStyle(canSendNow ? Color(hex: "#007BFF") : Color.gray)
                    }
                }
                .disabled(!canSendNow).opacity(!canSendNow ? 0.5 : 1)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 8)).cardShadow()

            if !newUpdateFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(newUpdateFiles.enumerated()), id: \.offset) { index, file in
                            pendingFilePreview(file: file, index: index)
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 10)
                }
            }
        }
        .padding(.bottom, 8)
    }

    private var recipientTabs: some View {
        HStack(spacing: 0) {
            Button { selectedSendTarget = .employee } label: {
                HStack(spacing: 6) { Image(systemName: "person.2.fill"); Text("Engineer") }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(selectedSendTarget == .employee ? .white : Color(hex: "#6B7280"))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(selectedSendTarget == .employee ? Color(hex: "#1976D2") : .clear)
                    .clipShape(Capsule())
            }
            Button { selectedSendTarget = .customer } label: {
                HStack(spacing: 6) { Image(systemName: "person.fill"); Text("Customer") }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(selectedSendTarget == .customer ? .white : Color(hex: "#6B7280"))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(selectedSendTarget == .customer ? Color(hex: "#1976D2") : .clear)
                    .clipShape(Capsule())
            }
        }
        .padding(3).background(Color(hex: "#F3F4F6")).clipShape(Capsule()).frame(width: 220)
    }

    private func pendingFilePreview(file: PickedLocalFile, index: Int) -> some View {
        let isImage = file.type.lowercased().hasPrefix("image/") || isImageUrl(file.uri)
        let time = { let f = DateFormatter(); f.dateFormat = "hh:mm a"; return f.string(from: Date()) }()
        return ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if isImage, let path = file.localFilePath, let img = UIImage(contentsOfFile: path) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: 138, height: 100).clipped().cornerRadius(8)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.18))
                            Image(systemName: "doc.fill").font(.system(size: 28)).foregroundStyle(.gray)
                        }.frame(width: 138, height: 100)
                    }
                }
                Text(file.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.black).lineLimit(1)
                Text(time).font(.system(size: 10)).foregroundStyle(.gray).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(6).frame(width: 150).background(Color(hex: "#E0EDFF"))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            Button { removeFile(index: index) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(.red, .white)
                    .background(Circle().fill(.white))
            }.offset(x: 6, y: -6)
        }
    }
}

// MARK: - Sheets + Core Logic

extension TaskManagementFormView {

    private var updateTaskSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Text("Update Task").font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button { updateTaskOpen = false } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 38, height: 38).background(Color(hex: "#F3F3F3")).clipShape(Circle())
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 10)

                ScrollView {
                    VStack(spacing: 16) {
                        floatingField(title: "Schedule Name") {
                            TextField("Enter phase name", text: $phasename).foregroundStyle(Color(hex: "#111827"))
                        }
                        floatingField(title: "Status") {
                            Button { showStatusActionSheet = true } label: {
                                HStack {
                                    Text(displayStatus.isEmpty ? "Select Status" : displayStatus)
                                        .foregroundStyle(displayStatus.isEmpty ? Color(hex: "#9CA3AF") : Color(hex: "#111827"))
                                        .font(.system(size: 14, weight: .semibold))
                                    Spacer()
                                    Image(systemName: "chevron.down").foregroundStyle(.gray)
                                }
                            }
                        }
                        HStack(spacing: 12) {
                            floatingField(title: "Start Date") {
                                DatePicker("", selection: Binding(
                                    get: { startDate },
                                    set: { v in
                                        startDate = v; endDate = addDays(v, 2)
                                        ensureStartBeforeEnd("Start date was after End date")
                                        if let t = pendingSendAfterGuard { pendingSendAfterGuard = nil; Task { await handleCombinedUpdate(sendTarget: t) } }
                                    }
                                ), displayedComponents: .date).labelsHidden()
                            }
                            floatingField(title: "End Date") {
                                DatePicker("", selection: Binding(
                                    get: { endDate },
                                    set: { v in
                                        endDate = v
                                        ensureStartBeforeEnd("Start date must be ≤ End date")
                                        if let t = pendingSendAfterGuard { pendingSendAfterGuard = nil; Task { await handleCombinedUpdate(sendTarget: t) } }
                                    }
                                ), displayedComponents: .date).labelsHidden()
                            }
                        }
                        Toggle(isOn: Binding(get: { applyToAll }, set: { applyToAll = $0 })) {
                            Text("Adjust All Subsequent Tasks").font(.system(size: 16)).foregroundStyle(.black)
                        }.toggleStyle(.switch)
                        if !newUpdateFiles.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(Array(newUpdateFiles.enumerated()), id: \.offset) { i, f in pendingFilePreview(file: f, index: i) }
                                }.padding(.horizontal, 10)
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 16)
                }

                VStack {
                    Button {
                        Task {
                            if (taskId ?? "").isEmpty {
                                showSimpleAlert("Please wait", "Preparing task… Retrying to fetch task id.")
                                let ok = await fetchTaskIdIfNeeded(force: true)
                                if !ok { showSimpleAlert("Task not ready", "Could not get task id. Please try again."); return }
                            }
                            await handleCombinedUpdate(sendTarget: selectedSendTarget)
                            updateTaskOpen = false
                        }
                    } label: {
                        Text((taskId ?? "").isEmpty ? "Preparing…" : "Save")
                            .font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(Color(hex: "#2F80ED")).clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled((taskId ?? "").isEmpty).opacity((taskId ?? "").isEmpty ? 0.6 : 1)
                }
                .padding(14).background(Color.white)
                .overlay(alignment: .top) { Rectangle().fill(Color(hex: "#EEEEEE")).frame(height: 1) }
            }
            .padding(.top, 10).background(Color.white)
        }
    }

    private var holdSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hold Task").font(.system(size: 16, weight: .heavy)).foregroundStyle(Color(hex: "#111827"))
            Text("This will put schedule #\(schedule?.scheduleid ?? 0) on hold for \(propertyId).")
                .font(.system(size: 13)).foregroundStyle(Color(hex: "#4B5563"))
            Text("Hold type").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#374151"))
            Picker("Select Type", selection: $holdType) {
                Text("Select Type").tag(""); Text("Customer").tag("Customer"); Text("Avenue").tag("Avenue")
            }
            .pickerStyle(.menu).padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color(hex: "#F9FAFB"))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#D1D5DB"), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text("Hold reason").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#374151"))
            TextEditor(text: $holdReason).frame(height: 90).padding(8)
                .background(Color(hex: "#F9FAFB"))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#D1D5DB"), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                Spacer()
                Button { modalType = nil; holdReason = ""; holdType = "" } label: {
                    Text("Cancel").fontWeight(.bold).foregroundStyle(Color(hex: "#374151"))
                        .padding(.horizontal, 14).padding(.vertical, 10).background(.white)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#D1D5DB"), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }.disabled(holdLoading)
                Button { Task { await holdScheduleNow() } } label: {
                    HStack {
                        if holdLoading { ProgressView().tint(.white) }
                        Text("Submit").fontWeight(.heavy).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).background(Color.red)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }.disabled(holdLoading).opacity(holdLoading ? 0.75 : 1)
            }
        }.padding(20).background(Color.white)
    }

    private var resumeSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Resume Schedule?").font(.system(size: 16, weight: .heavy)).foregroundStyle(Color(hex: "#111827"))
            Text("This will resume schedule #\(schedule?.scheduleid ?? 0) for \(propertyId).")
                .font(.system(size: 13)).foregroundStyle(Color(hex: "#4B5563"))
            Text("Resume reason").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#374151"))
            TextEditor(text: $resumeReason).frame(height: 90).padding(8)
                .background(Color(hex: "#F9FAFB"))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#D1D5DB"), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                Spacer()
                Button { showResumeDialog = false } label: {
                    Text("Cancel").fontWeight(.bold).foregroundStyle(Color(hex: "#374151"))
                        .padding(.horizontal, 14).padding(.vertical, 10).background(.white)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#D1D5DB"), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }.disabled(resumeLoading)
                Button { Task { await resumeScheduleNow() } } label: {
                    HStack {
                        if resumeLoading { ProgressView().tint(.white) }
                        Text("Confirm").fontWeight(.heavy).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).background(Color(hex: "#1976D2"))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }.disabled(resumeLoading).opacity(resumeLoading ? 0.75 : 1)
            }
        }.padding(20).background(Color.white)
    }

    // MARK: - Helpers

    private func floatingField<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#374151"))
            content()
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Color(hex: "#FAFAFA"))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#D1D5DB"), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func renderUpdate(_ item: TaskUpdateItem) -> some View {
        let mine = (item.engineer_name ?? "") == empName
        let rawState: String? = {
            if let s = item.send_state { return s }
            if let uid = item.update_id?.stringValue {
                if uid.hasPrefix("local_")  { return "pending" }
                if uid.hasPrefix("failed_") { return "failed"  }
            }
            return nil
        }()
        let visualState: String = {
            guard mine else { return "sent" }
            if rawState == "failed"  { return "failed" }
            if rawState == "pending" { return connQuality == .offline ? "pending_offline" : "pending_online" }
            return "sent"
        }()

        return VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.engineer_name ?? "Unknown")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(getColorForName(item.engineer_name ?? "Unknown"))
                Text(item.update_text ?? "").font(.system(size: 14)).foregroundStyle(.black).multilineTextAlignment(.leading)
                if let files = item.files, !files.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(files.enumerated()), id: \.offset) { _, file in
                            Button { openAttachment(file) } label: {
                                if isImageAttachment(file), let us = file.file_url ?? file.uri, let url = URL(string: us) {
                                    AsyncRemoteImage(url: url).frame(width: 120, height: 100).clipShape(RoundedRectangle(cornerRadius: 8))
                                } else {
                                    Text("📄 \(file.file_name ?? "file")").font(.system(size: 14))
                                        .foregroundStyle(Color(hex: "#4A90E2")).underline()
                                }
                            }
                        }
                    }.padding(.top, 4)
                }
            }
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(mine ? Color(hex: "#E0EDFF") : Color(hex: "#F1F1F1"))
            .clipShape(BubbleShape(isMine: mine)).cardShadow()
            .frame(maxWidth: 300, alignment: mine ? .trailing : .leading)

            HStack(spacing: 6) {
                // FIX 2 applied here: convertUTCToIST now correctly parses all server date formats
                Text(convertUTCToIST(item.created_at)).font(.system(size: 10)).foregroundStyle(.gray)
                if mine {
                    switch visualState {
                    case "pending_online":  ProgressView().scaleEffect(0.7)
                    case "pending_offline": Image(systemName: "clock").font(.system(size: 12)).foregroundStyle(Color(hex: "#C67C00"))
                    case "sent":            Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color(hex: "#2E7D32"))
                    case "failed":
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12)).foregroundStyle(.red)
                            Button { Task { await handleRetrySend(bubble: item) } } label: {
                                Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 16)).foregroundStyle(.red)
                            }
                        }
                    default: EmptyView()
                    }
                }
            }.padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).padding(.horizontal, 10)
    }

    // MARK: - Lifecycle

    private func bootstrap() {
        scheduleLocal = schedule
        phasename = schedule?.phasename ?? ""
        status    = schedule?.status   ?? ""
        startDate = parseYMD(schedule?.startdate)
        endDate   = parseYMD(schedule?.enddate)
        if let tid = schedule?.task_id, !tid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            taskId = tid
        }
        updateDynamicContext(["screen": "TaskManagementForm", "propertyId": propertyId,
                               "scheduleId": schedule?.scheduleid ?? 0, "employeeCode": employeeCode])
        trackScreen("TaskManagementForm", meta: ["scheduleId": schedule?.scheduleid ?? 0])
        Task { await bootAsync() }
    }

    private func bootAsync() async {
        OutboxManager.shared.initOutbox()
        connQuality = networkMonitor.quality
        guard let schedule else { loading = false; return }
        loading = true
        _ = await fetchTaskIdIfNeeded(force: false)
        await hydratePendingLocal(scheduleid: schedule.scheduleid)
        if connQuality == .online { await flushThenRefresh() }
        else { await fetchTaskUpdates(scheduleid: schedule.scheduleid, preferNetwork: false) }
        loading = false
    }

    private func fetchTaskIdIfNeeded(force: Bool) async -> Bool {
        guard let schedule else { return false }
        if !force, let existing = taskId, !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let tid = scheduleLocal?.task_id, !tid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            await MainActor.run { self.taskId = tid }; return true
        }
        if let tid = schedule.task_id, !tid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            await MainActor.run { self.taskId = tid; self.scheduleLocal?.task_id = tid }; return true
        }
        do {
            let response: TaskIdResponse = try await requestJSON(path: "/get-task-id/\(schedule.scheduleid)", method: "GET", timeoutMs: SCHEDULE_API_TIMEOUT_MS)
            if let tid = response.task_id, !tid.isEmpty {
                await MainActor.run { self.taskId = tid; if var s = self.scheduleLocal { s.task_id = tid; self.scheduleLocal = s } }
                return true
            }
        } catch { print("[TMF] /get-task-id failed:", error) }
        do {
            let res: ScheduleUpdateResponse = try await requestJSON(path: "/schedule_update/\(schedule.scheduleid)", method: "GET", timeoutMs: SCHEDULE_API_TIMEOUT_MS)
            if let tid = (res.schedule ?? res.data?.schedule ?? res.result?.schedule ?? res.task_schedule)?.task_id, !tid.isEmpty {
                await MainActor.run { self.taskId = tid; if var s = self.scheduleLocal { s.task_id = tid; self.scheduleLocal = s } }
                return true
            }
        } catch { print("[TMF] /schedule_update fallback failed:", error) }
        do {
            var comps = URLComponents()
            comps.queryItems = [.init(name: "schedule_id", value: "\(schedule.scheduleid)"),
                                .init(name: "property_id", value: propertyId),
                                .init(name: "employee_code", value: employeeCode),
                                .init(name: "phasename", value: schedule.phasename)]
            let body = comps.percentEncodedQuery?.data(using: .utf8) ?? Data()
            let (data, http) = try await requestData(path: "/create-task", method: "POST", timeoutMs: SCHEDULE_API_TIMEOUT_MS,
                                                     headers: ["Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded"],
                                                     body: body, contentType: nil)
            if (200...299).contains(http.statusCode),
               let resp = try? JSONDecoder().decode(TaskIdResponse.self, from: data),
               let tid = resp.task_id, !tid.isEmpty {
                await MainActor.run { self.taskId = tid; if var s = self.scheduleLocal { s.task_id = tid; self.scheduleLocal = s } }
                return true
            }
        } catch { print("[TMF] /create-task fallback failed:", error) }
        return false
    }

    private func showSimpleAlert(_ title: String, _ message: String) {
        alertTitle = title; alertMessage = message; showAlert = true
    }

    private func mkObsHeaders() -> [String: String] {
        ["x-request-id":    "ios_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6))",
         "x-engineer-name": firstName.isEmpty ? "Unknown Engineer" : firstName,
         "x-employee-code": employeeCode,
         "x-app-version":   "swiftui-1.0.0"]
    }

    private func isDisabledOffline(_ id: Int) -> Bool {
        !networkMonitor.isOnline && (id == 5 || id == 7)
    }

    private func onFooterSelect(_ item: AppFooterNavItem) {
        if item.id == 0 { goBackSafe(); return }
        if isDisabledOffline(item.id) {
            showSimpleAlert("Offline", "This section is unavailable offline.")
            return
        }
        selectedSection = item.id
        onNavigateSection?(item.id, propertyId, projectId, propertyName, userDetails)
        goBackSafe()
    }

    private func goBackSafe() {
        if let onBack { onBack() } else { dismiss() }
    }

    private func appendTranscript(_ newTranscript: String) {
        let clean = newTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if lastVoiceTranscript.isEmpty {
            let existing = newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines)
            newUpdateText = existing.isEmpty ? clean : existing + " " + clean
        } else {
            if newUpdateText.hasSuffix(lastVoiceTranscript) {
                newUpdateText = String(newUpdateText.dropLast(lastVoiceTranscript.count)) + clean
            } else {
                newUpdateText += " " + clean
            }
        }
        lastVoiceTranscript = clean
    }

    private func toggleListening() async {
        if speechManager.isListening {
            speechManager.stopListening(); lastVoiceTranscript = ""
        } else {
            lastVoiceTranscript = ""
            await speechManager.startListening()
            if let err = speechManager.voiceError { showSimpleAlert("Voice input", err) }
        }
    }

    private func ensureStartBeforeEnd(_ why: String) {
        if startDate > endDate {
            let fixedEnd = addDays(startDate, 1)
            endDate = fixedEnd
            showSimpleAlert("Date corrected", "\(why). End Date moved to \(ymd(fixedEnd)).")
        }
    }

    private func getStatusActions(_ currentStatus: String) -> [StatusAction] {
        let s = currentStatus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s == "pending"   { return [StatusAction(key: "start",    label: "Move to In Progress",       value: "In Progress")] }
        if s == "on hold"   { return [StatusAction(key: "resume",   label: "Resume Task",               value: "In Progress")] }
        if s == "completed" { return [StatusAction(key: "reopen",   label: "Reopen Task (In Progress)", value: "In Progress")] }
        return [StatusAction(key: "complete", label: "Mark as Completed", value: "Completed"),
                StatusAction(key: "hold",     label: "Put on Hold",       value: "On Hold")]
    }

    private func onStatusChange(_ newStatus: String) {
        let n = newStatus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if n == "resume"  { resumeReason = ""; showResumeDialog = true; return }
        if n == "on hold" { holdReason = ""; holdType = ""; modalType = .hold; return }
        status = newStatus
        if newStatus == "Completed"  && !isTodayOrYesterday(endDate)   { pendingSendAfterGuard = nil; showCompletedDateChooser  = true }
        else if newStatus == "In Progress" && !isTodayOrYesterday(startDate) { pendingSendAfterGuard = nil; showInProgressDateChooser = true }
    }

    private func isTodayOrYesterday(_ d: Date) -> Bool { isSameDay(d, today()) || isSameDay(d, yester()) }

    private func getScheduleDeltas() -> (statusChanged: Bool, startChanged: Bool, endChanged: Bool) {
        guard let schedule else { return (false, false, false) }
        return (schedule.status != status, schedule.startdate != ymd(startDate), schedule.enddate != ymd(endDate))
    }

    private func buildScheduleChanges() -> [String: [String: String]] {
        guard let schedule else { return [:] }
        var changes: [String: [String: String]] = [:]
        let startNew = ymd(startDate); let endNew = ymd(endDate)
        if schedule.status    != status   { changes["status"]     = ["old": schedule.status,    "new": status]   }
        if schedule.startdate != startNew { changes["start_date"] = ["old": schedule.startdate, "new": startNew] }
        if schedule.enddate   != endNew   { changes["end_date"]   = ["old": schedule.enddate,   "new": endNew]   }
        return changes
    }

    private func validateDatesBeforeSend(sendTarget: SendTarget) async -> Bool {
        let deltas = getScheduleDeltas()
        guard deltas.statusChanged || deltas.startChanged || deltas.endChanged else { return true }
        if (deltas.startChanged || deltas.endChanged) && startDate > endDate {
            showSimpleAlert("Invalid dates", "Start Date is after End Date. Auto-correcting End Date.")
            endDate = addDays(startDate, 1)
        }
        if deltas.statusChanged {
            if status == "Completed"   && !isTodayOrYesterday(endDate)   { pendingSendAfterGuard = sendTarget; showCompletedDateChooser  = true; return false }
            if status == "In Progress" && !isTodayOrYesterday(startDate) { pendingSendAfterGuard = sendTarget; showInProgressDateChooser = true; return false }
        }
        return true
    }

    private func getChatDetails() -> String {
        let effectiveStatus = status.isEmpty ? (schedule?.status ?? "") : status
        var lines = ["🟡 Status: *\(effectiveStatus.lowercased())*",
                     "📅 Start: *\(ymd(startDate))*", "📅 End: *\(ymd(endDate))*"]
        let trimmed = newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { lines.append("📝 Note: \(trimmed)") }
        return lines.joined(separator: "\n")
    }

    private func removeFile(index: Int) {
        guard newUpdateFiles.indices.contains(index) else { return }
        newUpdateFiles.remove(at: index)
    }

    private func openAttachment(_ file: TaskAttachment) {
        let urlString = file.file_url ?? file.uri ?? ""
        guard let url = URL(string: urlString) else { return }
        if isImageAttachment(file) { previewImageItem = ImagePreviewItem(url: url) }
        else if url.isFileURL { quickLookFile = ShareSheetFilePreviewItem(url: url) }
        else { UIApplication.shared.open(url) }
    }

    // MARK: - Storage

    private func hydratePendingLocal(scheduleid: Int) async {
        guard let data   = UserDefaults.standard.data(forKey: "pending_local_updates_\(scheduleid)"),
              let parsed = try? JSONDecoder().decode([TaskUpdateItem].self, from: data)
        else { await MainActor.run { pendingLocal = [] }; return }
        await MainActor.run { pendingLocal = parsed }
    }

    private func savePendingLocal(scheduleid: Int, items: [TaskUpdateItem]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: "pending_local_updates_\(scheduleid)")
        }
    }

    private func clearPendingLocal(scheduleid: Int) async {
        await MainActor.run { pendingLocal = [] }
        UserDefaults.standard.removeObject(forKey: "pending_local_updates_\(scheduleid)")
    }

    private func saveCachedUpdates(scheduleid: Int, items: [TaskUpdateItem]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: "cached_updates_\(scheduleid)")
        }
    }

    private func loadCachedUpdates(scheduleid: Int) -> [TaskUpdateItem] {
        guard let data    = UserDefaults.standard.data(forKey: "cached_updates_\(scheduleid)"),
              let decoded = try? JSONDecoder().decode([TaskUpdateItem].self, from: data)
        else { return [] }
        return decoded
    }

    // MARK: - Networking

    private func requestJSON<T: Decodable>(path: String, method: String = "GET", timeoutMs: Double,
                                           headers: [String: String] = [:], body: Data? = nil) async throws -> T {
        guard let url = URL(string: API_BASE_URL + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method; req.timeoutInterval = timeoutMs / 1000
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            throw NSError(domain: "HTTP", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "Error"])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func requestData(path: String, method: String = "GET", timeoutMs: Double,
                             headers: [String: String] = [:], body: Data? = nil,
                             contentType: String? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: API_BASE_URL + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method; req.timeoutInterval = timeoutMs / 1000
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        if let ct = contentType { req.setValue(ct, forHTTPHeaderField: "Content-Type") }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    private func refreshScheduleDetails(_ sid: Int) async {
        do {
            let res: ScheduleUpdateResponse = try await requestJSON(path: "/schedule_update/\(sid)", method: "GET", timeoutMs: SCHEDULE_API_TIMEOUT_MS)
            if let latest = res.schedule ?? res.data?.schedule ?? res.task_schedule {
                await MainActor.run {
                    scheduleLocal = latest; phasename = latest.phasename; status = latest.status
                    startDate = parseYMD(latest.startdate); endDate = parseYMD(latest.enddate)
                    if let tid = latest.task_id, !tid.isEmpty { taskId = tid }
                }
            }
        } catch { print("[TMF] refreshScheduleDetails failed", error) }
    }

    private func fetchTaskUpdates(scheduleid: Int, preferNetwork: Bool = false) async {
        do {
            let res: ScheduleUpdateResponse = try await requestJSON(path: "/schedule_update/\(scheduleid)", method: "GET", timeoutMs: SCHEDULE_API_TIMEOUT_MS)
            let arr = (res.updates ?? res.data?.updates ?? []).sorted { parseYMD($0.created_at) < parseYMD($1.created_at) }
            await MainActor.run {
                self.updates = arr
                if let s = res.schedule ?? res.data?.schedule ?? res.task_schedule {
                    scheduleLocal = s; phasename = s.phasename; status = s.status
                    startDate = parseYMD(s.startdate); endDate = parseYMD(s.enddate)
                    if let tid = s.task_id, !tid.isEmpty { taskId = tid }
                }
            }
            saveCachedUpdates(scheduleid: scheduleid, items: arr)
        } catch {
            if !preferNetwork { await MainActor.run { self.updates = loadCachedUpdates(scheduleid: scheduleid) } }
        }
    }

    private func flushThenRefresh() async {
        do {
            try await OutboxManager.shared.flush(headers: mkObsHeaders())
            if let sid = schedule?.scheduleid {
                await fetchTaskUpdates(scheduleid: sid, preferNetwork: true)
                await clearPendingLocal(scheduleid: sid)
            } else { await MainActor.run { pendingLocal = [] } }
        } catch {
            if let sid = schedule?.scheduleid { await hydratePendingLocal(scheduleid: sid) }
        }
    }

    // MARK: - Multipart

    private func makeMultipartBody(fields: [String: String], files: [PickedLocalFile], fileFieldName: String) -> (Data, String) {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        for (key, value) in fields {
            body.append("--\(boundary)\r\n")
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n")
            body.append("\(value)\r\n")
        }
        for file in files {
            let fileURL: URL?
            if let local = file.localFilePath { fileURL = URL(fileURLWithPath: local) }
            else if let url = URL(string: file.uri), url.isFileURL { fileURL = url }
            else { fileURL = nil }
            guard let fileURL, let fileData = try? Data(contentsOf: fileURL) else { continue }
            body.append("--\(boundary)\r\n")
            body.append("Content-Disposition: form-data; name=\"\(fileFieldName)\"; filename=\"\(file.name)\"\r\n")
            body.append("Content-Type: \(file.type)\r\n\r\n")
            body.append(fileData)
            body.append("\r\n")
        }
        body.append("--\(boundary)--\r\n")
        return (body, boundary)
    }

    // MARK: - Send

    private func handleSend() async {
        guard let schedule else { return }
        let text = newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = newUpdateFiles
        guard !text.isEmpty || !files.isEmpty else { return }
        isSending = true

        // Capture the exact timestamp for this message so the bubble always shows the right time
        let sendTimestamp = ISO8601DateFormatter().string(from: Date())

        let oid = UUID().uuidString
        let optimistic = TaskUpdateItem(
            localId: oid,
            update_id: FlexibleID("local_\(oid)"),
            engineer_name: empName,
            update_text: text.isEmpty ? (files.count == 1 ? files[0].name : "Attachment(s)") : text,
            created_at: sendTimestamp,   // FIX: use captured timestamp, not Date() inside item
            files: files.map { TaskAttachment(file_name: $0.name, file_url: $0.uri, uri: $0.uri, type: $0.type, localFilePath: $0.localFilePath) },
            send_state: "pending")

        pendingLocal.append(optimistic)
        savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
        let savedText = newUpdateText; let savedFiles = newUpdateFiles
        newUpdateText = ""; newUpdateFiles = []
        do {
            var finalTaskId = (taskId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if finalTaskId.isEmpty {
                for attempt in 1...3 {
                    let ok = await fetchTaskIdIfNeeded(force: true)
                    finalTaskId = (taskId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if ok && !finalTaskId.isEmpty { break }
                    if attempt < 3 { await delay(800) }
                }
            }
            if finalTaskId.isEmpty {
                do {
                    var cached: [CachedFile] = []
                    for f in files { cached.append(try await OutboxManager.shared.cacheFileIfNeeded(CachedFile(uri: f.uri, name: f.name, type: f.type, localPath: f.localFilePath))) }
                    try await OutboxManager.shared.enqueue(OutboxItem(scheduleId: schedule.scheduleid, taskId: nil,
                        propertyId: propertyId, engineerName: empName, employeeCode: employeeCode,
                        phaseName: phasename, status: status, startISODate: ymd(startDate), endISODate: ymd(endDate),
                        applyToAll: applyToAll, updateText: text, sendTarget: selectedSendTarget.rawValue, files: cached))
                    showSimpleAlert("Queued", "No task ID yet. Message saved and will send automatically.")
                } catch {
                    if let idx = pendingLocal.firstIndex(where: { $0.localId == oid }) {
                        pendingLocal[idx].send_state = "failed"
                        savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
                    }
                    newUpdateText = savedText; newUpdateFiles = savedFiles
                    showSimpleAlert("Send Failed", "Could not send or queue. Check connection.")
                }
                isSending = false; return
            }
            try await sendTaskUpdate(taskId: finalTaskId, scheduleId: schedule.scheduleid, text: text, files: files)
            do { try await sendChatMessage(text: text, files: files) } catch { print("⚠️ chat send failed:", error) }

            // FIX 1: Fetch fresh updates from server
            await fetchTaskUpdates(scheduleid: schedule.scheduleid, preferNetwork: true)
            await refreshScheduleDetails(schedule.scheduleid)

            // Remove the optimistic bubble ONLY after server updates are loaded.
            // combinedUpdates will now show the real server message instead.
            await MainActor.run {
                pendingLocal.removeAll { $0.localId == oid }
                savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
            }
        } catch {
            if let idx = pendingLocal.firstIndex(where: { $0.localId == oid }) {
                pendingLocal[idx].send_state = "failed"
                savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
            }
            newUpdateText = savedText; newUpdateFiles = savedFiles
            showSimpleAlert("Send Failed", error.localizedDescription)
        }
        isSending = false
    }

    private func sendTaskUpdate(taskId: String, scheduleId: Int, text: String, files: [PickedLocalFile]) async throws {
        let tid = taskId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tid.isEmpty else { throw NSError(domain: "TaskUpdate", code: 422, userInfo: [NSLocalizedDescriptionKey: "task_id missing"]) }
        if files.isEmpty {
            var comps = URLComponents()
            comps.queryItems = [.init(name: "task_id", value: tid), .init(name: "property_id", value: propertyId),
                                .init(name: "schedule_id", value: "\(scheduleId)"), .init(name: "engineer_name", value: empName),
                                .init(name: "update_text", value: text), .init(name: "employee_code", value: employeeCode)]
            let (_, http) = try await requestData(path: "/task-updates", method: "POST", timeoutMs: SCHEDULE_API_TIMEOUT_MS,
                headers: ["Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded"],
                body: comps.percentEncodedQuery?.data(using: .utf8) ?? Data(), contentType: nil)
            guard (200...299).contains(http.statusCode) else { throw NSError(domain: "API", code: http.statusCode, userInfo: nil) }
        } else {
            let (body, boundary) = makeMultipartBody(
                fields: ["task_id": tid, "property_id": propertyId, "schedule_id": "\(scheduleId)",
                         "engineer_name": empName, "update_text": text, "employee_code": employeeCode],
                files: files, fileFieldName: "update_files")
            let (_, http) = try await requestData(path: "/task-updates", method: "POST", timeoutMs: FILE_UPLOAD_API_TIMEOUT_MS,
                headers: ["Accept": "application/json"], body: body, contentType: "multipart/form-data; boundary=\(boundary)")
            guard (200...299).contains(http.statusCode) else { throw NSError(domain: "API", code: http.statusCode, userInfo: nil) }
        }
    }

    private func sendChatMessage(text: String, files: [PickedLocalFile]) async throws {
        let (body, boundary) = makeMultipartBody(
            fields: ["type": "new_message", "property_id": propertyId, "engineer_name": empName,
                     "employee_code": employeeCode, "message_text": text,
                     "visible_to_clients": selectedSendTarget == .customer ? "true" : "false", "linked_ticket_id": ""],
            files: files, fileFieldName: "files")
        let (_, http) = try await requestData(path: "/property-chat/send", method: "POST",
            timeoutMs: files.isEmpty ? CHAT_API_TIMEOUT_MS : FILE_UPLOAD_API_TIMEOUT_MS,
            headers: ["Accept": "application/json"], body: body, contentType: "multipart/form-data; boundary=\(boundary)")
        guard (200...299).contains(http.statusCode) else { throw NSError(domain: "Chat", code: http.statusCode, userInfo: nil) }
    }

    // MARK: - Hold / Resume

    private func holdScheduleNow() async {
        guard let schedule else { return }
        let pid = propertyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = holdReason.trimmingCharacters(in: .whitespacesAndNewlines)
        let type   = holdType.trimmingCharacters(in: .whitespacesAndNewlines)
        let holdBy = (params.email ?? employeeCode).trimmingCharacters(in: .whitespacesAndNewlines)
        if pid.isEmpty    { showSimpleAlert("Missing", "propertyId missing"); return }
        if type.isEmpty   { showSimpleAlert("Missing", "Please select hold type"); return }
        if reason.isEmpty { showSimpleAlert("Missing", "Please enter hold reason"); return }
        if holdBy.isEmpty { showSimpleAlert("Missing", "hold_by_email missing"); return }
        do {
            holdLoading = true
            let (body, boundary) = makeMultipartBody(
                fields: ["scheduleid": "\(schedule.scheduleid)", "propertyid": pid,
                         "hold_type": type, "hold_reason": reason, "hold_by_email": holdBy],
                files: [], fileFieldName: "unused")
            let (data, http) = try await requestData(path: "/hold-schedule", method: "POST", timeoutMs: SCHEDULE_API_TIMEOUT_MS,
                headers: mkObsHeaders().merging(["Accept": "application/json"]) { $1 },
                body: body, contentType: "multipart/form-data; boundary=\(boundary)")
            guard (200...299).contains(http.statusCode) else {
                throw NSError(domain: "HTTP", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? ""])
            }
            let resp = try? JSONDecoder().decode(HoldResumeResponse.self, from: data)
            status = "On Hold"; modalType = nil; holdReason = ""; holdType = ""
            showSimpleAlert("On Hold", resp?.message ?? "Schedule put on hold.")
            await fetchTaskUpdates(scheduleid: schedule.scheduleid, preferNetwork: true)
        } catch { showSimpleAlert("Hold Error", error.localizedDescription) }
        holdLoading = false
    }

    private func resumeScheduleNow() async {
        guard let schedule else { return }
        let pid    = propertyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = resumeReason.trimmingCharacters(in: .whitespacesAndNewlines)
        let emp    = employeeCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if pid.isEmpty    { showSimpleAlert("Missing", "propertyId missing"); return }
        if reason.isEmpty { showSimpleAlert("Missing", "resume_reason missing"); return }
        if emp.isEmpty    { showSimpleAlert("Missing", "employeeCode missing"); return }
        do {
            resumeLoading = true
            let (body, boundary) = makeMultipartBody(
                fields: ["scheduleid": "\(schedule.scheduleid)", "propertyid": pid,
                         "resume_reason": reason, "resumed_by_email": emp],
                files: [], fileFieldName: "unused")
            let (data, http) = try await requestData(path: "/resume-schedule", method: "POST", timeoutMs: SCHEDULE_API_TIMEOUT_MS,
                headers: mkObsHeaders().merging(["Accept": "application/json"]) { $1 },
                body: body, contentType: "multipart/form-data; boundary=\(boundary)")
            guard (200...299).contains(http.statusCode) else {
                throw NSError(domain: "HTTP", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? ""])
            }
            let resp = try? JSONDecoder().decode(HoldResumeResponse.self, from: data)
            showResumeDialog = false; resumeReason = ""; status = "In Progress"
            let t = today(); startDate = t
            if endDate < t { endDate = addDays(t, 1) }
            showSimpleAlert("Resumed", resp?.message ?? "Resumed successfully.")
            await fetchTaskUpdates(scheduleid: schedule.scheduleid, preferNetwork: true)
        } catch { showSimpleAlert("Resume Error", error.localizedDescription) }
        resumeLoading = false
    }

    // MARK: - Combined update (pencil sheet)

    private func handleCombinedUpdate(sendTarget: SendTarget) async {
        guard schedule != nil else { return }
        if (taskId ?? "").isEmpty { _ = await fetchTaskIdIfNeeded(force: true) }
        if phasename.isEmpty || status.isEmpty { showSimpleAlert("Error", "Please fill all fields."); return }
        let ok = await validateDatesBeforeSend(sendTarget: sendTarget)
        if !ok { return }
        let start = ymd(startDate); let end = ymd(endDate)
        let chatDetails = getChatDetails(); let preparedFiles = newUpdateFiles
        let deltas = getScheduleDeltas()
        let needPut = deltas.statusChanged || deltas.startChanged || deltas.endChanged
        let needPost = needPut || !newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !preparedFiles.isEmpty
        if connQuality == .offline {
            guard let schedule else { return }
            do {
                var cached: [CachedFile] = []
                for f in preparedFiles { cached.append(try await OutboxManager.shared.cacheFileIfNeeded(CachedFile(uri: f.uri, name: f.name, type: f.type, localPath: f.localFilePath))) }
                try await OutboxManager.shared.enqueue(OutboxItem(scheduleId: schedule.scheduleid, taskId: taskId,
                    propertyId: propertyId, engineerName: firstName.isEmpty ? "Unknown Engineer" : firstName,
                    employeeCode: employeeCode, phaseName: phasename, status: status,
                    startISODate: start, endISODate: end, applyToAll: applyToAll,
                    updateText: newUpdateText, sendTarget: sendTarget.rawValue, files: cached))
                let local = TaskUpdateItem(update_id: FlexibleID("local_\(Int(Date().timeIntervalSince1970 * 1000))"),
                    engineer_name: firstName.isEmpty ? "Unknown Engineer" : firstName,
                    update_text: newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? chatDetails : newUpdateText,
                    created_at: ISO8601DateFormatter().string(from: Date()),
                    files: preparedFiles.map { TaskAttachment(file_name: $0.name, file_url: $0.uri, uri: $0.uri, type: $0.type, localFilePath: $0.localFilePath) },
                    send_state: "pending")
                pendingLocal.append(local)
                savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
                showSimpleAlert("Offline", "Queued. Will sync when online.")
                newUpdateText = ""; newUpdateFiles = []
            } catch {
                let failed = TaskUpdateItem(update_id: FlexibleID("failed_\(Int(Date().timeIntervalSince1970 * 1000))"),
                    engineer_name: firstName.isEmpty ? "Unknown Engineer" : firstName,
                    update_text: newUpdateText.isEmpty ? chatDetails : newUpdateText,
                    created_at: ISO8601DateFormatter().string(from: Date()),
                    files: preparedFiles.map { TaskAttachment(file_name: $0.name, file_url: $0.uri, uri: $0.uri, type: $0.type, localFilePath: $0.localFilePath) },
                    send_state: "failed")
                pendingLocal.append(failed)
                savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
                showSimpleAlert("Queue Error", "Failed to queue update.")
            }
            return
        }
        if needPut || needPost { loading = true }
        var lastError: Error? = nil
        for attempt in 1...3 {
            do {
                try await tryOnlineOrQueue(needPut: needPut, needPost: needPost, start: start, end: end,
                                           chatDetails: chatDetails, preparedFiles: preparedFiles, sendTarget: sendTarget)
                lastError = nil; break
            } catch {
                lastError = error
                if attempt < 3 { await delay(1500); _ = await fetchTaskIdIfNeeded(force: true) }
            }
        }
        if let err = lastError {
            showSimpleAlert("Upload Error", "Failed after 3 attempts.\n\n\(err.localizedDescription)")
        }
        if needPut || needPost { loading = false }
        await flushTelemetry()
    }

    private func tryOnlineOrQueue(needPut: Bool, needPost: Bool, start: String, end: String,
                                  chatDetails: String, preparedFiles: [PickedLocalFile], sendTarget: SendTarget) async throws {
        guard let schedule else { return }
        let tid = (taskId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tid.isEmpty else { throw NSError(domain: "Task", code: 422, userInfo: [NSLocalizedDescriptionKey: "Missing task_id"]) }
        do {
            if needPut {
                let payload: [String: Any] = ["phasename": phasename, "startdate": start, "enddate": end,
                                              "status": status, "applyToAll": applyToAll, "task_id": tid, "employee_code": employeeCode]
                let (d, h) = try await requestData(path: "/update-schedule/\(schedule.scheduleid)", method: "PUT",
                    timeoutMs: SCHEDULE_API_TIMEOUT_MS,
                    headers: mkObsHeaders().merging(["Accept": "application/json"]) { $1 },
                    body: try JSONSerialization.data(withJSONObject: payload), contentType: "application/json")
                guard (200...299).contains(h.statusCode) else {
                    throw NSError(domain: "HTTP", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: String(data: d, encoding: .utf8) ?? ""])
                }
            }
            await MainActor.run {
                if var l = scheduleLocal { l.phasename = phasename; l.status = status; l.startdate = start; l.enddate = end; l.task_id = tid; scheduleLocal = l }
            }
            if needPost {
                if preparedFiles.isEmpty {
                    var comps = URLComponents()
                    comps.queryItems = [.init(name: "task_id", value: tid), .init(name: "property_id", value: propertyId.isEmpty ? "Unknown" : propertyId),
                                        .init(name: "schedule_id", value: "\(schedule.scheduleid)"),
                                        .init(name: "engineer_name", value: firstName.isEmpty ? "Unknown Engineer" : firstName),
                                        .init(name: "update_text", value: newUpdateText), .init(name: "employee_code", value: employeeCode)]
                    let (d1, h1) = try await requestData(path: "/task-updates", method: "POST", timeoutMs: SCHEDULE_API_TIMEOUT_MS,
                        headers: mkObsHeaders().merging(["Content-Type": "application/x-www-form-urlencoded"]) { $1 },
                        body: comps.percentEncodedQuery?.data(using: .utf8) ?? Data(), contentType: nil)
                    guard (200...299).contains(h1.statusCode) else {
                        throw NSError(domain: "HTTP", code: h1.statusCode, userInfo: [NSLocalizedDescriptionKey: String(data: d1, encoding: .utf8) ?? ""])
                    }
                } else {
                    let (tb, tbnd) = makeMultipartBody(
                        fields: ["task_id": tid, "property_id": propertyId.isEmpty ? "Unknown" : propertyId,
                                 "schedule_id": "\(schedule.scheduleid)", "engineer_name": firstName.isEmpty ? "Unknown Engineer" : firstName,
                                 "update_text": newUpdateText, "employee_code": employeeCode],
                        files: preparedFiles, fileFieldName: "update_files")
                    let (d1, h1) = try await requestData(path: "/task-updates", method: "POST", timeoutMs: FILE_UPLOAD_API_TIMEOUT_MS,
                        headers: mkObsHeaders().merging(["Accept": "application/json"]) { $1 },
                        body: tb, contentType: "multipart/form-data; boundary=\(tbnd)")
                    guard (200...299).contains(h1.statusCode) else {
                        throw NSError(domain: "HTTP", code: h1.statusCode, userInfo: [NSLocalizedDescriptionKey: String(data: d1, encoding: .utf8) ?? ""])
                    }
                }
                let (cb, cbnd) = makeMultipartBody(
                    fields: ["type": "new_message", "property_id": propertyId.isEmpty ? "Unknown" : propertyId,
                             "engineer_name": firstName.isEmpty ? "Unknown Engineer" : firstName, "employee_code": employeeCode,
                             "message_text": "📌 Update for \"\(phasename)\"\n\n\(chatDetails)",
                             "visible_to_clients": sendTarget == .customer ? "true" : "false", "linked_ticket_id": ""],
                    files: preparedFiles, fileFieldName: "files")
                let (cd, ch) = try await requestData(path: "/property-chat/send", method: "POST", timeoutMs: CHAT_API_TIMEOUT_MS,
                    headers: mkObsHeaders().merging(["Accept": "application/json"]) { $1 },
                    body: cb, contentType: "multipart/form-data; boundary=\(cbnd)")
                guard (200...299).contains(ch.statusCode) else {
                    throw NSError(domain: "HTTP", code: ch.statusCode, userInfo: [NSLocalizedDescriptionKey: String(data: cd, encoding: .utf8) ?? ""])
                }
            }
            await fetchTaskUpdates(scheduleid: schedule.scheduleid, preferNetwork: true)
            await refreshScheduleDetails(schedule.scheduleid)
            await clearPendingLocal(scheduleid: schedule.scheduleid)
            await MainActor.run { loading = false; newUpdateText = ""; newUpdateFiles = [] }
        } catch {
            let ns = error as NSError
            let shouldQueue = isTransientNetError(error) || isRetryableStatus(ns.code)
            if !shouldQueue { throw error }
            do {
                var cached: [CachedFile] = []
                for f in preparedFiles { cached.append(try await OutboxManager.shared.cacheFileIfNeeded(CachedFile(uri: f.uri, name: f.name, type: f.type, localPath: f.localFilePath))) }
                try await OutboxManager.shared.enqueue(OutboxItem(scheduleId: schedule.scheduleid, taskId: tid,
                    propertyId: propertyId, engineerName: firstName.isEmpty ? "Unknown Engineer" : firstName,
                    employeeCode: employeeCode, phaseName: phasename, status: status,
                    startISODate: start, endISODate: end, applyToAll: applyToAll,
                    updateText: newUpdateText, sendTarget: sendTarget.rawValue, files: cached))
                let bubbleText = newUpdateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? chatDetails : newUpdateText
                await MainActor.run {
                    pendingLocal.append(TaskUpdateItem(update_id: FlexibleID("local_\(Int(Date().timeIntervalSince1970 * 1000))"),
                        engineer_name: firstName.isEmpty ? "Unknown Engineer" : firstName,
                        update_text: bubbleText, created_at: ISO8601DateFormatter().string(from: Date()),
                        files: preparedFiles.map { TaskAttachment(file_name: $0.name, file_url: $0.uri, uri: $0.uri, type: $0.type, localFilePath: $0.localFilePath) },
                        send_state: "pending"))
                    savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
                    newUpdateText = ""; newUpdateFiles = []
                }
            } catch {
                await MainActor.run {
                    pendingLocal.append(TaskUpdateItem(update_id: FlexibleID("failed_\(Int(Date().timeIntervalSince1970 * 1000))"),
                        engineer_name: firstName.isEmpty ? "Unknown Engineer" : firstName,
                        update_text: newUpdateText.isEmpty ? chatDetails : newUpdateText,
                        created_at: ISO8601DateFormatter().string(from: Date()),
                        files: preparedFiles.map { TaskAttachment(file_name: $0.name, file_url: $0.uri, uri: $0.uri, type: $0.type, localFilePath: $0.localFilePath) },
                        send_state: "failed"))
                    savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
                }
                showSimpleAlert("Queue Error", "Failed to queue. Please try again.")
            }
        }
    }

    // MARK: - Retry

    private func handleRetrySend(bubble: TaskUpdateItem) async {
        guard let schedule else { return }
        pendingLocal.removeAll { $0.localId == bubble.localId }
        savePendingLocal(scheduleid: schedule.scheduleid, items: pendingLocal)
        newUpdateText  = bubble.update_text ?? ""
        newUpdateFiles = (bubble.files ?? []).map {
            PickedLocalFile(uri: $0.uri ?? $0.file_url ?? "",
                            name: $0.file_name ?? "file_\(Int(Date().timeIntervalSince1970)).bin",
                            type: $0.type ?? (isImageUrl($0.uri ?? $0.file_url ?? "") ? "image/jpeg" : "application/octet-stream"),
                            localFilePath: $0.localFilePath)
        }
        await handleSend()
    }
}

// MARK: - Bubble Shape

struct BubbleShape: Shape {
    let isMine: Bool
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 18
        let tl: CGFloat = isMine ? r : 0; let tr: CGFloat = isMine ? 0 : r
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        return path
    }
}

// MARK: - Remote Image

struct AsyncRemoteImage: View {
    let url: URL
    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .empty:   ZStack { RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.15)); ProgressView() }
            case .success(let image): image.resizable().scaledToFill()
            case .failure: ZStack { RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.15)); Image(systemName: "photo").foregroundStyle(.gray) }
            @unknown default: RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.15))
            }
        }
    }
}

// MARK: - Zoomable Image

struct ZoomableImageView: View {
    let url: URL
    @State private var scale: CGFloat = 1; @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero; @State private var lastOffset: CGSize = .zero
    var body: some View {
        GeometryReader { geo in
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .success(let img):
                    img.resizable().scaledToFit().scaleEffect(scale).offset(offset)
                        .gesture(SimultaneousGesture(
                            MagnificationGesture()
                                .onChanged { scale = lastScale * $0 }
                                .onEnded { _ in lastScale = min(max(scale, 1), 3); scale = lastScale },
                            DragGesture()
                                .onChanged { offset = CGSize(width: lastOffset.width + $0.translation.width, height: lastOffset.height + $0.translation.height) }
                                .onEnded { _ in lastOffset = offset }
                        ))
                        .frame(width: geo.size.width, height: geo.size.height)
                case .failure: Text("Failed to load image").foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                @unknown default: EmptyView()
                }
            }
        }
    }
}

// MARK: - Data Helper

private extension Data {
    mutating func append(_ string: String) {
        if let data = string.data(using: .utf8) { append(data) }
    }
}

// MARK: - Preview

#Preview {
    let s = Schedule(scheduleid: 101, phasename: "Brickwork Phase 1", status: "In Progress",
                     remarks: "Sample", startdate: "2026-03-10", enddate: "2026-03-15",
                     property_id: "SG_Villa18", task_id: "TASK_1001")
    let json = String(data: try! JSONEncoder().encode(s), encoding: .utf8)!
    return TaskManagementFormView(
        params: TaskManagementFormRouteParams(
            propertyId: "SG_Villa18", schedule_id: "101", schedule: json,
            fromNotification: "0", first_name: "Jaswanth", last_name: "D",
            email: "jaswanth@example.com", job_title: "Engineer",
            employee_code: "EMP001", phone_number: "9999999999",
            projectId: "PRJ001", propertyName: "Serene Grande Villa 18",
            projectLocation: "Vijayawada"),
        onBack: {}, onHome: {}, onNavigateSection: { _, _, _, _, _ in })
}
