


import SwiftUI
import Combine
import PhotosUI
import UniformTypeIdentifiers
import Speech
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif // MARK: - Models struct FileAttachment: Identifiable, Hashable, Codable { var id: String { name + (uri ?? UUID().uuidString) } var uri: St

import SwiftUI
import Combine
import PhotosUI
import UniformTypeIdentifiers
import Speech
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif
 
// MARK: - Models
 
struct FileAttachment: Identifiable, Hashable, Codable {
    var id: String { name + (uri ?? UUID().uuidString) }
    var uri: String?
    var name: String
    var type: String
}
 
enum TicketPriority: String, Codable, CaseIterable, Identifiable {
    case High, Medium, Low
    var id: String { rawValue }
}
 
enum TicketType: String, Codable, CaseIterable, Identifiable {
    case customer
    case internalType
 
    var id: String { rawValue }
 
    var label: String {
        switch self {
        case .customer: return "customer"
        case .internalType: return "internal"
        }
    }
 
    var display: String {
        switch self {
        case .customer: return "Customer"
        case .internalType: return "Team"
        }
    }
}
 
struct LinkedTicketInfo: Codable, Hashable {
    var priority: TicketPriority?
    var status: String?
    var issue_type_name: String?
}
 
struct PropertyChatMessage: Identifiable, Codable, Hashable {
    var id: Int { message_id }
 
    var is_temp: Bool
    var reply_to_engineer_name: String?
    var message_id: Int
    var property_id: String
    var project_id: String
    var reply_to_message_id: Int?
    var reply_to_text: String?
    var employee_name: String
    var engineer_name: String
    var employee_code: String
    var message_text: String
    var created_at: String
    var files: [FileAttachment]
    var reactions: [String: [String]]?
    var is_starred: Bool?
    var is_pinned: Bool?
    var is_ticket: Bool?
    var ticket_status: String?
    var ticket_priority: String?
    var ticket_number: String?
    var ticket_raised_by: String?
    var linked_ticket_id: String?
    var ticket_title: String?
    var message: String?
    var priority: TicketPriority?
    var ticket_id: Int?
    var ticket_type: String
    var sender: String?
    var linked_ticket_info: LinkedTicketInfo?
}
 
struct ChatTicket: Identifiable, Codable, Hashable {
    var id: String { issue_id }
 
    let issue_id: String
    let description: String?
    let ticket_title: String?
    let ticket_type: String?
    let status: String?
    let priority: String?
    let assigned_to_employee_code: String?
}
 
struct ChatUserDetails: Codable, Hashable {
    var employee_code: String
    var first_name: String
    var last_name: String?
    var email: String
 
    var fullName: String {
        if let l = last_name, !l.isEmpty {
            return "\(first_name) \(l)"
        }
        return first_name
    }
}
 
enum MessageFilter: String, CaseIterable, Identifiable {
    case all, starred, pinned, tagged
    var id: String { rawValue }
 
    var label: String {
        switch self {
        case .all: return "All"
        case .starred: return "Starred"
        case .pinned: return "Pinned"
        case .tagged: return "Tagged"
        }
    }
 
    var icon: String {
        switch self {
        case .all: return ""
        case .starred: return "flag.fill"
        case .pinned: return "pin.fill"
        case .tagged: return "ticket.fill"
        }
    }
}
 
// MARK: - API
 
struct API {
    static let base = URL(string: "https://prod.datso.io")!
 
    static func url(_ path: String) -> URL {
        if path.hasPrefix("/") {
            return base.appendingPathComponent(String(path.dropFirst()))
        }
        return base.appendingPathComponent(path)
    }
 
    static let jsonDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        return decoder
    }()
}
 
// MARK: - Utilities
 
extension String {
    var safeTicketTabKey: String {
        guard !isEmpty, self != "#null", self != "#undefined" else { return "general" }
        return self
    }
}
 
extension Date {
    static func fromCustomOrISO(_ input: String) -> Date {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: input) { return d }
 
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "dd-MM-yyyy, hh:mm:ss a"
        if let d = df.date(from: input) { return d }
 
        return Date()
    }
}
 
extension URLRequest {
    static func formRequest(_ url: URL, form: [String: String], files: [FileAttachment] = []) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
 
        let boundary = "----Boundary-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
 
        var body = Data()
 
        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
 
        for (key, value) in form {
            appendField(name: key, value: value)
        }
 
        for file in files {
            guard let uri = file.uri else { continue }
 
            let fileURL: URL?
            if uri.hasPrefix("file://") {
                fileURL = URL(string: uri)
            } else {
                fileURL = URL(fileURLWithPath: uri)
            }
 
            guard let finalURL = fileURL,
                  let data = try? Data(contentsOf: finalURL) else { continue }
 
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"files\"; filename=\"\(file.name)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(file.type)\r\n\r\n".data(using: .utf8)!)
            body.append(data)
            body.append("\r\n".data(using: .utf8)!)
        }
 
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body
        return req
    }
}
 
private extension Sequence {
    func uniqued<Key: Hashable>(by keyPath: KeyPath<Element, Key>) -> [Element] {
        var seen = Set<Key>()
        var result: [Element] = []
        for element in self {
            let key = element[keyPath: keyPath]
            if seen.insert(key).inserted {
                result.append(element)
            }
        }
        return result
    }
}
 
// MARK: - Speech Recognizer
 
final class SpeechRecognizer: NSObject, ObservableObject {
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
 
    @Published var transcript: String = ""
    @Published var isRecording: Bool = false
    @Published var permissionDenied: Bool = false
 
    override init() {
        super.init()
    }
 
    func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                if status != .authorized { self?.permissionDenied = true }
            }
        }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                if !granted { self?.permissionDenied = true }
            }
        }
    }
 
    func startRecording(onText: @escaping (String) -> Void) {
        if isRecording { return }
        transcript = ""
        permissionDenied = false
 
        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            guard let self else { return }
            AVAudioSession.sharedInstance().requestRecordPermission { micGranted in
                DispatchQueue.main.async {
                    guard speechStatus == .authorized, micGranted else {
                        self.permissionDenied = true
                        return
                    }
                    self.beginSession(onText: onText)
                }
            }
        }
    }
 
    private func beginSession(onText: @escaping (String) -> Void) {
        recognitionTask?.cancel()
        recognitionTask = nil
 
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { return }
 
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest else { return }
        recognitionRequest.shouldReportPartialResults = true
 
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            recognitionRequest.append(buffer)
        }
 
        audioEngine.prepare()
        do { try audioEngine.start() } catch { return }
 
        isRecording = true
 
        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self else { return }
            if let result = result {
                let text = result.bestTranscription.formattedString
                DispatchQueue.main.async {
                    self.transcript = text
                    onText(text)
                }
                if result.isFinal { self.stopRecording() }
            }
            if error != nil { self.stopRecording() }
        }
    }
 
    func stopRecording() {
        guard isRecording else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
    }
}
 
// MARK: - WebSocket
 
final class WSClient: ObservableObject {
    private var task: URLSessionWebSocketTask?
 
    var onMessage: ((PropertyChatMessage) -> Void)?
    var onReaction: ((Int, [String: [String]]?) -> Void)?
    var onStarUpdate: ((Int, Bool, [String]?) -> Void)?
 
    func connect(propertyId: String, employeeCode: String, engineerName: String) {
        guard let url = URL(string: "wss://prod.datso.io/ws/property-chat/\(propertyId)?employee_code=\(employeeCode)&engineer_name=\(engineerName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? engineerName)") else { return }
        let session = URLSession(configuration: .default)
        task = session.webSocketTask(with: url)
        task?.resume()
        receive()
    }
 
    func disconnect() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
 
    func send(json: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        task.send(.data(data)) { _ in }
    }
 
    private func receive() {
        task?.receive { [weak self] result in
            defer { self?.receive() }
            switch result {
            case .failure: return
            case .success(let message):
                switch message {
                case .data(let data):
                    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let type = obj["type"] as? String else { return }
 
                    if type == "new_message",
                       let payload = obj["data"],
                       let payloadData = try? JSONSerialization.data(withJSONObject: payload),
                       let decoded = try? API.jsonDecoder.decode(PropertyChatMessage.self, from: payloadData) {
                        DispatchQueue.main.async { self?.onMessage?(decoded) }
                    } else if type == "reaction_update" {
                        let messageId = obj["message_id"] as? Int ?? -1
                        let reactions = obj["reactions"] as? [String: [String]]
                        DispatchQueue.main.async { self?.onReaction?(messageId, reactions) }
                    } else if type == "star_update" {
                        let messageId = obj["message_id"] as? Int ?? -1
                        let isStarred = obj["is_starred"] as? Bool ?? false
                        let starredBy = obj["starred_by"] as? [String]
                        DispatchQueue.main.async { self?.onStarUpdate?(messageId, isStarred, starredBy) }
                    }
                case .string: return
                @unknown default: return
                }
            }
        }
    }
}
 
// MARK: - ViewModel
 
@MainActor
final class PropertyChatsVM: ObservableObject {
    let propertyId: String
    let projectId: String
    let userDetails: ChatUserDetails
 
    @Published var messages: [PropertyChatMessage] = []
    @Published var externalTicketChats: [String: [PropertyChatMessage]] = [:]
    @Published var externalTickets: [ChatTicket] = []
    @Published var closedTickets: Set<String> = []
 
    @Published var selectedTab: String = "general"
    @Published var filter: MessageFilter = .all
    @Published var searchQuery: String = ""
    @Published var newMessage: String = ""
    @Published var newFiles: [FileAttachment] = []
 
    @Published var loading = false
    @Published var hasMore = true
 
    @Published var replyToMessage: PropertyChatMessage?
 
    @Published var selectedSendTarget: TicketType = .internalType
    @Published var showRecipientSelector = false
 
    @Published var showTicketModal = false
    @Published var ticketTitle: String = ""
    @Published var ticketDescription: String = ""
    @Published var ticketPriority: TicketPriority = .Medium
    @Published var selectedAssignee: (key: String, label: String)?
    @Published var assignedToOptions: [(key: String, label: String)] = []
 
    @Published var showTagSelector = false
    @Published var availableTickets: [ChatTicket] = []
    @Published var messageToTag: PropertyChatMessage?
 
    @Published var isEditingTitle = false
    @Published var editedTitle: String = ""
 
    @Published var onlineUsers: [String] = []
 
    private var seenIds = Set<Int>()
    private var lastFetchedBeforeId: Int?
    private var cancellables = Set<AnyCancellable>()
    private let searchDebounce = PassthroughSubject<String, Never>()
 
    let ws = WSClient()
 
    init(propertyId: String, projectId: String, userDetails: ChatUserDetails) {
        self.propertyId = propertyId
        self.projectId = projectId
        self.userDetails = userDetails
 
        searchDebounce
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .sink { [weak self] query in Task { await self?.performSearch(query) } }
            .store(in: &cancellables)
 
        ws.onMessage = { [weak self] message in Task { await self?.handleWSNewMessage(message) } }
 
        ws.onReaction = { [weak self] messageId, reactions in
            guard let self else { return }
            self.messages = self.messages.map { msg in
                guard msg.message_id == messageId else { return msg }
                var u = msg; u.reactions = reactions; return u
            }
            for key in self.externalTicketChats.keys {
                self.externalTicketChats[key] = self.externalTicketChats[key, default: []].map { msg in
                    guard msg.message_id == messageId else { return msg }
                    var u = msg; u.reactions = reactions; return u
                }
            }
        }
 
        ws.onStarUpdate = { [weak self] messageId, isStarred, _ in
            guard let self else { return }
            self.messages = self.messages.map { msg in
                guard msg.message_id == messageId else { return msg }
                var u = msg; u.is_starred = isStarred; return u
            }
            for key in self.externalTicketChats.keys {
                self.externalTicketChats[key] = self.externalTicketChats[key, default: []].map { msg in
                    guard msg.message_id == messageId else { return msg }
                    var u = msg; u.is_starred = isStarred; return u
                }
            }
        }
    }
 
    func onAppear() {
        ws.connect(propertyId: propertyId, employeeCode: userDetails.employee_code, engineerName: userDetails.fullName)
        Task {
            await fetchCustomerTickets()
            await fetchMessages(initialLoad: true)
        }
    }
 
    func onDisappear() { ws.disconnect() }
 
    struct ChatSelectorItem: Identifiable, Hashable {
        let key: String
        let label: String
        let closed: Bool
        var id: String { key }
    }
 
    var chatSelectorItems: [ChatSelectorItem] {
        var map: [String: ChatSelectorItem] = [
            "general": ChatSelectorItem(key: "general", label: "General", closed: false)
        ]
        for ticket in externalTickets {
            let issueId = ticket.issue_id
            let number = issueId.split(separator: "_").last.map(String.init) ?? issueId
            let isInternal = (ticket.ticket_type ?? "") == "internal"
            let label = isInternal ? "E #\(number)" : "#\(number)"
            map["#\(issueId)"] = ChatSelectorItem(key: "#\(issueId)", label: label, closed: closedTickets.contains(issueId))
        }
        for issueId in externalTicketChats.keys {
            let key = "#\(issueId)"
            if map[key] == nil {
                let number = issueId.split(separator: "_").last.map(String.init) ?? issueId
                map[key] = ChatSelectorItem(key: key, label: "E #\(number)", closed: closedTickets.contains(issueId))
            }
        }
        let general = map["general"]!
        let others = map.values.filter { $0.key != "general" }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        return [general] + others
    }
 
    var selectedDropdownLabel: String {
        chatSelectorItems.first(where: { $0.key == selectedTab })?.label ?? "General"
    }
 
    private func makeMessage(from item: [String: Any]) -> PropertyChatMessage? {
        guard let mid = item["message_id"] as? Int else { return nil }
        let filesArr = (item["files"] as? [[String: Any]] ?? []).map { file in
            FileAttachment(uri: file["file_url"] as? String ?? file["uri"] as? String, name: file["file_name"] as? String ?? "file", type: file["file_type"] as? String ?? "application/octet-stream")
        }
        let engineer = (item["engineer_name"] as? String) ?? (item["employee_name"] as? String) ?? "Unknown"
        let ticketType = (item["ticket_type"] as? String) ?? "internal"
        let linkedInfoRaw = item["linked_ticket_info"] as? [String: Any] ?? [:]
        let linkedPriority = (linkedInfoRaw["priority"] as? String).flatMap(TicketPriority.init(rawValue:))
        return PropertyChatMessage(
            is_temp: false,
            reply_to_engineer_name: item["reply_to_engineer_name"] as? String,
            message_id: mid,
            property_id: item["property_id"] as? String ?? propertyId,
            project_id: item["project_id"] as? String ?? projectId,
            reply_to_message_id: item["reply_to_message_id"] as? Int,
            reply_to_text: item["reply_to_text"] as? String,
            employee_name: item["employee_name"] as? String ?? engineer,
            engineer_name: engineer,
            employee_code: item["employee_code"] as? String ?? "",
            message_text: item["message_text"] as? String ?? "",
            created_at: item["created_at"] as? String ?? "",
            files: filesArr,
            reactions: item["reactions"] as? [String: [String]] ?? [:],
            is_starred: item["is_starred"] as? Bool ?? false,
            is_pinned: item["is_pinned"] as? Bool ?? false,
            is_ticket: item["is_ticket"] as? Bool ?? false,
            ticket_status: item["ticket_status"] as? String,
            ticket_priority: item["ticket_priority"] as? String,
            ticket_number: item["ticket_number"] as? String,
            ticket_raised_by: item["ticket_raised_by"] as? String,
            linked_ticket_id: (item["linked_ticket_id"] as? String) ?? (item["issue_id"] as? String),
            ticket_title: item["ticket_title"] as? String,
            message: item["message"] as? String,
            priority: { if let p = item["priority"] as? String { return TicketPriority(rawValue: p) }; return nil }(),
            ticket_id: item["ticket_id"] as? Int,
            ticket_type: ticketType,
            sender: item["sender"] as? String,
            linked_ticket_info: LinkedTicketInfo(priority: linkedPriority, status: linkedInfoRaw["status"] as? String, issue_type_name: linkedInfoRaw["issue_type_name"] as? String)
        )
    }
 
    func handleTabChange(_ key: String) async {
        let tabKey = key.safeTicketTabKey
        guard tabKey != selectedTab else { return }
        selectedTab = tabKey
        if tabKey == "general" {
            seenIds.removeAll(); messages.removeAll(); hasMore = true; lastFetchedBeforeId = nil
            await fetchMessages(initialLoad: true)
            return
        }
        if tabKey.hasPrefix("#") {
            let ticketId = String(tabKey.dropFirst())
            if externalTicketChats[ticketId] == nil { await loadTicketChat(ticketId) }
        }
    }
 
    func fetchMessages(initialLoad: Bool = false, beforeId: Int? = nil) async {
        if loading || (!hasMore && !initialLoad) { return }
        loading = true
        defer { loading = false }
        do {
            var endpoint = "/property-chat/\(propertyId)"
            if filter == .starred { endpoint = "/property-chat/\(propertyId)/starred" }
            else if filter == .pinned { endpoint = "/property-chat/\(propertyId)/pinned" }
            var components = URLComponents(url: API.url(endpoint), resolvingAgainstBaseURL: false)!
            var items: [URLQueryItem] = []
            if filter == .all { items.append(URLQueryItem(name: "limit", value: "50")) }
            if let beforeId { items.append(URLQueryItem(name: "before_message_id", value: "\(beforeId)")) }
            components.queryItems = items.isEmpty ? nil : items
            let (data, _) = try await URLSession.shared.data(from: components.url!)
            let jsonAny = try JSONSerialization.jsonObject(with: data)
            let rows: [[String: Any]]
            if let arr = jsonAny as? [[String: Any]] { rows = arr }
            else if let dict = jsonAny as? [String: Any], let arr = dict["messages"] as? [[String: Any]] { rows = arr }
            else { rows = [] }
            let rawList = rows.compactMap { makeMessage(from: $0) }
            let normalized = rawList.map { message -> PropertyChatMessage in
                var u = message
                if u.engineer_name.isEmpty { u.engineer_name = u.employee_name }
                if u.reactions == nil { u.reactions = [:] }
                return u
            }
            let newMessages = normalized.filter { !seenIds.contains($0.message_id) }
            newMessages.forEach { seenIds.insert($0.message_id) }
            if initialLoad { messages = newMessages.sorted { $0.message_id < $1.message_id } }
            else { messages = (messages + newMessages).uniqued(by: \.message_id).sorted { $0.message_id < $1.message_id } }
            if newMessages.count < 20 { hasMore = false }
            let linkedIds = Set(newMessages.compactMap { $0.linked_ticket_id })
            for ticketId in linkedIds where externalTicketChats[ticketId] == nil { await loadTicketChat(ticketId) }
        } catch { print("fetchMessages error:", error.localizedDescription) }
    }
 
    func loadTicketChat(_ ticketId: String) async {
        do {
            let (data, _) = try await URLSession.shared.data(from: API.url("/customer-ticket-chat/\(ticketId)"))
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let messagesRaw = root?["messages"] as? [[String: Any]] ?? []
            let ticketRaw = root?["ticket"] as? [String: Any]
            let priority = ticketRaw?["priority"] as? String ?? "Medium"
            let status = ticketRaw?["status"] as? String ?? "Open"
            let description = ticketRaw?["description"] as? String ?? "Customer Ticket"
            let chatMessages: [PropertyChatMessage] = messagesRaw.compactMap { item in
                guard let mid = item["message_id"] as? Int else { return nil }
                let files = (item["files"] as? [[String: Any]] ?? []).map { file in
                    FileAttachment(uri: file["file_url"] as? String, name: file["file_name"] as? String ?? "file", type: file["file_type"] as? String ?? "application/octet-stream")
                }
                return PropertyChatMessage(is_temp: false, reply_to_engineer_name: item["reply_to_engineer_name"] as? String, message_id: mid, property_id: propertyId, project_id: projectId, reply_to_message_id: item["reply_to_message_id"] as? Int, reply_to_text: item["reply_to_text"] as? String, employee_name: item["employee_name"] as? String ?? "Unknown", engineer_name: (item["engineer_name"] as? String) ?? (item["employee_name"] as? String) ?? "Unknown", employee_code: item["employee_code"] as? String ?? "", message_text: item["message_text"] as? String ?? "", created_at: item["created_at"] as? String ?? "", files: files, reactions: item["reactions"] as? [String: [String]] ?? [:], is_starred: item["is_starred"] as? Bool ?? false, is_pinned: item["is_pinned"] as? Bool ?? false, is_ticket: false, ticket_status: status, ticket_priority: priority, ticket_number: nil, ticket_raised_by: nil, linked_ticket_id: ticketId, ticket_title: description, message: nil, priority: nil, ticket_id: nil, ticket_type: (item["ticket_type"] as? String) ?? "customer", sender: nil, linked_ticket_info: nil)
            }.sorted { $0.message_id < $1.message_id }
            externalTicketChats[ticketId] = chatMessages
        } catch { print("loadTicketChat error:", error.localizedDescription) }
    }
 
    func fetchCustomerTickets() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: API.url("/tickets/property/\(propertyId)"))
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let rows = root?["tickets"] as? [[String: Any]] ?? []
            let list: [ChatTicket] = rows.map { row in
                ChatTicket(issue_id: row["issue_id"] as? String ?? "", description: row["description"] as? String, ticket_title: row["ticket_title"] as? String, ticket_type: row["ticket_type"] as? String, status: row["status"] as? String, priority: row["priority"] as? String, assigned_to_employee_code: row["assigned_to_employee_code"] as? String)
            }
            externalTickets = list
            closedTickets = Set(list.filter { ($0.status ?? "").lowercased() == "closed" }.map(\.issue_id))
        } catch { print("fetchCustomerTickets error:", error.localizedDescription) }
    }
 
    func updateSearch(_ query: String) {
        searchQuery = query
        searchDebounce.send(query)
    }
 
    private func performSearch(_ query: String) async {
        if filter == .tagged { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if selectedTab.hasPrefix("#") { await reloadTicketTab() }
            else { seenIds.removeAll(); hasMore = true; lastFetchedBeforeId = nil; await fetchMessages(initialLoad: true) }
            return
        }
        do {
            let isTicketTab = selectedTab.hasPrefix("#")
            let endpoint = isTicketTab ? "/property-chat/search-by-ticket" : "/property-chat/search"
            var components = URLComponents(url: API.url(endpoint), resolvingAgainstBaseURL: false)!
            if isTicketTab {
                let ticketId = String(selectedTab.dropFirst())
                components.queryItems = [URLQueryItem(name: "issue_id", value: ticketId), URLQueryItem(name: "query", value: trimmed)]
            } else {
                components.queryItems = [URLQueryItem(name: "property_id", value: propertyId), URLQueryItem(name: "query", value: trimmed)]
            }
            let (data, _) = try await URLSession.shared.data(from: components.url!)
            let results: [PropertyChatMessage]
            if let arr = try? JSONDecoder().decode([PropertyChatMessage].self, from: data) { results = arr }
            else if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = obj["messages"] as? [[String: Any]], let encoded = try? JSONSerialization.data(withJSONObject: rows), let arr = try? JSONDecoder().decode([PropertyChatMessage].self, from: encoded) { results = arr }
            else { results = [] }
            let normalized = results.map { msg -> PropertyChatMessage in var u = msg; if u.engineer_name.isEmpty { u.engineer_name = u.employee_name }; if u.reactions == nil { u.reactions = [:] }; return u }.sorted { $0.message_id < $1.message_id }
            if isTicketTab { let ticketId = String(selectedTab.dropFirst()); externalTicketChats[ticketId] = normalized }
            else { messages = normalized }
            hasMore = false
        } catch { print("performSearch error:", error.localizedDescription) }
    }
 
    private func reloadTicketTab() async {
        guard selectedTab.hasPrefix("#") else { return }
        let ticketId = String(selectedTab.dropFirst())
        await loadTicketChat(ticketId)
    }
 
    func toggleStar(_ messageId: Int) async {
        do {
            let request = URLRequest.formRequest(API.url("/property-chat/\(messageId)/star"), form: ["employee_code": userDetails.employee_code])
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
            messages = messages.map { msg in guard msg.message_id == messageId else { return msg }; var u = msg; u.is_starred = !(msg.is_starred ?? false); return u }
            for key in externalTicketChats.keys {
                externalTicketChats[key] = externalTicketChats[key, default: []].map { msg in guard msg.message_id == messageId else { return msg }; var u = msg; u.is_starred = !(msg.is_starred ?? false); return u }
            }
            if filter == .starred { messages.removeAll { $0.message_id == messageId } }
            ws.send(json: ["type": "star_update", "message_id": messageId, "employee_code": userDetails.employee_code])
        } catch { print("toggleStar error:", error.localizedDescription) }
    }
 
    func sendMessage() async {
        let text = newMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let filesToSend = newFiles
        guard !text.isEmpty || !filesToSend.isEmpty else { return }
        let visibleToClients = selectedSendTarget == .customer
        var form: [String: String] = ["property_id": propertyId, "engineer_name": userDetails.fullName, "employee_code": userDetails.employee_code, "message_text": text, "ticket_type": selectedSendTarget.label, "visible_to_clients": String(visibleToClients)]
        if let reply = replyToMessage { form["reply_to_message_id"] = String(reply.message_id) }
        if selectedTab != "general", selectedTab.hasPrefix("#") { form["linked_ticket_id"] = String(selectedTab.dropFirst()) } else { form["linked_ticket_id"] = "" }
        let tempId = Int(Date().timeIntervalSince1970 * 1000)
        let now: String = { let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "dd-MM-yyyy, hh:mm:ss a"; return df.string(from: Date()) }()
        let optimistic = PropertyChatMessage(is_temp: true, reply_to_engineer_name: replyToMessage?.engineer_name, message_id: tempId, property_id: propertyId, project_id: projectId, reply_to_message_id: replyToMessage?.message_id, reply_to_text: replyToMessage?.message_text, employee_name: userDetails.fullName, engineer_name: userDetails.fullName, employee_code: userDetails.employee_code, message_text: text, created_at: now, files: filesToSend, reactions: [:], is_starred: false, is_pinned: false, is_ticket: false, ticket_status: nil, ticket_priority: nil, ticket_number: nil, ticket_raised_by: nil, linked_ticket_id: selectedTab != "general" && selectedTab.hasPrefix("#") ? String(selectedTab.dropFirst()) : nil, ticket_title: nil, message: nil, priority: nil, ticket_id: nil, ticket_type: selectedSendTarget.label, sender: nil, linked_ticket_info: nil)
        if selectedTab != "general", selectedTab.hasPrefix("#") {
            let ticketId = String(selectedTab.dropFirst())
            var arr = externalTicketChats[ticketId, default: []]; arr.append(optimistic); arr.sort { $0.message_id < $1.message_id }; externalTicketChats[ticketId] = arr
        } else {
            messages.append(optimistic); messages.sort { $0.message_id < $1.message_id }
        }
        newMessage = ""; newFiles = []; replyToMessage = nil; selectedSendTarget = .internalType
        do {
            let request = URLRequest.formRequest(API.url("/property-chat/send"), form: form, files: filesToSend)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
        } catch { print("sendMessage error:", error.localizedDescription) }
    }
 
    func handleCloseTicket(_ ticketId: String) async {
        guard let ticket = externalTickets.first(where: { $0.issue_id == ticketId }) else { return }
        guard ticket.assigned_to_employee_code == userDetails.employee_code else { return }
        do {
            let request = URLRequest.formRequest(API.url("/tickets/\(ticketId)/close"), form: ["employee_code": userDetails.employee_code])
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
            closedTickets.insert(ticketId)
            externalTickets = externalTickets.map { item in guard item.issue_id == ticketId else { return item }; return ChatTicket(issue_id: item.issue_id, description: item.description, ticket_title: item.ticket_title, ticket_type: item.ticket_type, status: "Closed", priority: item.priority, assigned_to_employee_code: item.assigned_to_employee_code) }
        } catch { print("handleCloseTicket error:", error.localizedDescription) }
    }
 
    func handleReopenTicket(_ ticketId: String) async {
        do {
            let request = URLRequest.formRequest(API.url("/tickets/\(ticketId)/reopen"), form: ["employee_code": userDetails.employee_code])
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
            closedTickets.remove(ticketId)
            externalTickets = externalTickets.map { item in guard item.issue_id == ticketId else { return item }; return ChatTicket(issue_id: item.issue_id, description: item.description, ticket_title: item.ticket_title, ticket_type: item.ticket_type, status: "Open", priority: item.priority, assigned_to_employee_code: item.assigned_to_employee_code) }
        } catch { print("handleReopenTicket error:", error.localizedDescription) }
    }
 
    func fetchAssigneesIfNeeded() async {
        if !assignedToOptions.isEmpty { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: API.url("/assigned-employees/\(propertyId)"))
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let rows = root?["employees"] as? [[String: Any]] ?? []
            assignedToOptions = rows.map { row in (row["employee_code"] as? String ?? "", row["full_name"] as? String ?? row["email"] as? String ?? "") }
        } catch { print("fetchAssigneesIfNeeded error:", error.localizedDescription) }
    }
 
    func raiseTicketFromMessage(_ message: PropertyChatMessage, type: TicketType) async {
        let form: [String: String] = ["project_id": projectId, "property_id": message.property_id, "message_id": String(message.message_id), "reported_by_email": userDetails.email, "created_by_employee_code": userDetails.employee_code, "priority": ticketPriority.rawValue, "severity": "Major", "issue_type": "4", "approximate_date": ISO8601DateFormatter().string(from: Date()), "assigned_to_employee_code": selectedAssignee?.key ?? "", "ticket_type": type.label, "ticket_title": ticketTitle, "description": ticketDescription]
        do {
            let request = URLRequest.formRequest(API.url("/tickets/create-from-message"), form: form)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let issueId = obj?["issue_id"] as? String ?? ""
            let linkedMessageId = obj?["linked_message_id"] as? Int
            await fetchCustomerTickets(); await fetchMessages(initialLoad: true)
            if let linkedMessageId {
                messages = messages.map { msg in guard msg.message_id == linkedMessageId else { return msg }; var u = msg; u.is_ticket = true; u.linked_ticket_id = issueId; u.ticket_number = issueId.split(separator: "_").last.map(String.init); return u }
            }
        } catch { print("raiseTicketFromMessage error:", error.localizedDescription) }
    }
 
    func loadAvailableTickets() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: API.url("/tickets/property/\(propertyId)"))
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let rows = root?["tickets"] as? [[String: Any]] ?? []
            availableTickets = rows.map { row in ChatTicket(issue_id: row["issue_id"] as? String ?? "", description: row["description"] as? String, ticket_title: row["ticket_title"] as? String, ticket_type: row["ticket_type"] as? String, status: row["status"] as? String, priority: row["priority"] as? String, assigned_to_employee_code: row["assigned_to_employee_code"] as? String) }
        } catch { print("loadAvailableTickets error:", error.localizedDescription) }
    }
 
    func tagMessage(_ message: PropertyChatMessage, to ticketId: String, ticketLabel: String) async {
        do {
            let request = URLRequest.formRequest(API.url("/property-chat/link-ticket"), form: ["message_id": String(message.message_id), "linked_ticket_id": ticketId, "property_id": propertyId, "updated_by": userDetails.employee_code, "source": "app"])
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
            messages = messages.map { msg in guard msg.message_id == message.message_id else { return msg }; var u = msg; u.linked_ticket_id = ticketId; u.ticket_status = "Open"; u.ticket_priority = "Medium"; u.ticket_title = ticketLabel; return u }
            for key in externalTicketChats.keys {
                externalTicketChats[key] = externalTicketChats[key, default: []].map { msg in guard msg.message_id == message.message_id else { return msg }; var u = msg; u.linked_ticket_id = ticketId; u.ticket_status = "Open"; u.ticket_priority = "Medium"; u.ticket_title = ticketLabel; return u }
            }
        } catch { print("tagMessage error:", error.localizedDescription) }
    }
 
    func updateTicketTitle(_ ticketId: String, to newTitle: String) async {
        do {
            var req = URLRequest(url: API.url("/tickets/update-title"))
            req.httpMethod = "POST"; req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["issue_id": ticketId, "ticket_title": newTitle, "updated_by_employee_code": userDetails.employee_code])
            let (_, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode ?? 500 < 300 else { return }
            externalTickets = externalTickets.map { ticket in guard ticket.issue_id == ticketId else { return ticket }; return ChatTicket(issue_id: ticket.issue_id, description: newTitle, ticket_title: newTitle, ticket_type: ticket.ticket_type, status: ticket.status, priority: ticket.priority, assigned_to_employee_code: ticket.assigned_to_employee_code) }
        } catch { print("updateTicketTitle error:", error.localizedDescription) }
    }
 
    private func handleWSNewMessage(_ msg: PropertyChatMessage) async {
        var message = msg
        if let ticketId = message.linked_ticket_id {
            do {
                let (data, _) = try await URLSession.shared.data(from: API.url("/customer-ticket-chat/\(ticketId)"))
                let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let ticket = root?["ticket"] as? [String: Any]
                message.ticket_status = ticket?["status"] as? String
                message.ticket_priority = ticket?["priority"] as? String
                message.ticket_title = (ticket?["description"] as? String) ?? "Customer Ticket"
            } catch {}
            var arr = externalTicketChats[ticketId, default: []]
            if let idx = arr.firstIndex(where: { $0.is_temp && $0.message_text == message.message_text && $0.employee_code == message.employee_code }) { arr[idx] = message }
            else if !arr.contains(where: { $0.message_id == message.message_id }) { arr.append(message) }
            arr.sort { $0.message_id < $1.message_id }
            externalTicketChats[ticketId] = arr
        } else {
            if let idx = messages.firstIndex(where: { $0.is_temp && $0.message_text == message.message_text && $0.employee_code == message.employee_code }) { messages[idx] = message }
            else if !messages.contains(where: { $0.message_id == message.message_id }) { messages.append(message) }
            messages.sort { $0.message_id < $1.message_id }
        }
    }
 
    func colorForName(_ name: String) -> Color {
        let palette: [Color] = [.red, .blue, .green, .orange, .purple, .teal, .pink, .brown, .cyan]
        let hash = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[hash % palette.count]
    }
 
    var displayedMessages: [PropertyChatMessage] {
        if selectedTab == "general" {
            switch filter {
            case .tagged: return messages.filter { ($0.linked_ticket_id ?? "").hasPrefix("ISS_") }
            case .starred: return messages.filter { $0.is_starred == true }
            case .pinned: return messages.filter { $0.is_pinned == true }
            case .all: return messages
            }
        } else if selectedTab.hasPrefix("#") {
            let ticketId = String(selectedTab.dropFirst())
            return externalTicketChats[ticketId] ?? []
        } else {
            return messages
        }
    }
 
    func isTicketClosed(_ ticketId: String) -> Bool { closedTickets.contains(ticketId) }
 
    func loadMoreIfNeeded(firstItemId: Int?) async {
        guard selectedTab == "general", let topId = firstItemId, !loading, hasMore, messages.first?.message_id == topId, lastFetchedBeforeId != topId else { return }
        lastFetchedBeforeId = topId
        await fetchMessages(initialLoad: false, beforeId: topId)
    }
}
 
// MARK: - Pickers
 
#if canImport(UIKit)
struct PropertyDocumentPicker: UIViewControllerRepresentable {
    var onPick: (URL, String, String) -> Void
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.data], asCopy: true)
        picker.delegate = context.coordinator; picker.allowsMultipleSelection = true; return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL, String, String) -> Void
        init(onPick: @escaping (URL, String, String) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            for url in urls { let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"; onPick(url, url.lastPathComponent, type) }
        }
    }
}
#else
struct PropertyDocumentPicker: View {
    var onPick: (URL, String, String) -> Void
    var body: some View { EmptyView() }
}
#endif
 
#if canImport(UIKit)
struct PropertyCameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController(); picker.sourceType = .camera; picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onImage: (UIImage) -> Void
        init(onImage: @escaping (UIImage) -> Void) { self.onImage = onImage }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let image = info[.originalImage] as? UIImage { onImage(image) }
            picker.dismiss(animated: true)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
    }
}
#endif
 
private struct ImagePreviewItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
}
 
// MARK: - Main View
 
struct PropertyChatsView: View {
    @StateObject private var vm: PropertyChatsVM
    @StateObject private var speech = SpeechRecognizer()
 
    @State private var showCamera = false
    @State private var showImagePicker = false
    @State private var photosPickerItems: [PhotosPickerItem] = []
 
    @State private var previewItem: ImagePreviewItem?
    @State private var previewImageURL: URL?
    @State private var showDocumentImporter = false
    @State private var didInitialScroll = false
    @State private var lastBottomId: Int?
 
    @Environment(\.dismiss) private var dismiss
 
    init(propertyId: String, projectId: String, userDetails: ChatUserDetails) {
        _vm = StateObject(wrappedValue: PropertyChatsVM(propertyId: propertyId, projectId: projectId, userDetails: userDetails))
    }
 
    var body: some View {
        VStack(spacing: 0) {
            header
            dropdownSelector
            content
            composer
        }
        .background(Color(white: 0.96))
        .navigationBarBackButtonHidden(true)
        .onAppear { vm.onAppear(); speech.requestPermissions() }
        .onDisappear { vm.onDisappear(); speech.stopRecording() }
        .sheet(item: $previewItem) { item in ZoomImageView(url: item.url) }
        .sheet(isPresented: $showDocumentImporter) {
            PropertyDocumentPicker { url, name, type in vm.newFiles.append(FileAttachment(uri: url.absoluteString, name: name, type: type)) }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $showCamera) {
            PropertyCameraPicker { image in
                if let data = image.jpegData(compressionQuality: 0.85) {
                    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("camera_\(UUID().uuidString).jpg")
                    try? data.write(to: tempURL)
                    vm.newFiles.append(FileAttachment(uri: tempURL.absoluteString, name: tempURL.lastPathComponent, type: "image/jpeg"))
                }
            }
        }
        #endif
        .sheet(isPresented: $showImagePicker) {
            PhotosPicker(selection: $photosPickerItems, maxSelectionCount: 10, matching: .images) {
                VStack { Text("Select Images").font(.headline) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onChange(of: photosPickerItems) { items in
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("gallery_\(UUID().uuidString).jpg")
                            try? data.write(to: tempURL)
                            vm.newFiles.append(FileAttachment(uri: tempURL.absoluteString, name: tempURL.lastPathComponent, type: "image/jpeg"))
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $vm.showTicketModal) { RaiseTicketSheet(vm: vm).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $vm.showTagSelector) { TagTicketSheet(vm: vm).presentationDetents([.medium, .large]) }
        .alert("Voice Permission Needed", isPresented: $speech.permissionDenied) { Button("OK", role: .cancel) {} } message: { Text("Please enable Microphone and Speech Recognition permissions in Settings.") }
        .onChange(of: previewImageURL) { url in previewItem = url.map { ImagePreviewItem(url: $0) } }
    }
 
    // MARK: Header
    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.primary)
                    .padding(8)
            }
            Spacer()
            Text("Property chats")
                .font(.system(size: 17, weight: .semibold))
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.primary)
                    .padding(8)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }
 
    // MARK: Dropdown
    private var dropdownSelector: some View {
        Menu {
            ForEach(vm.chatSelectorItems) { item in
                Button {
                    Task { didInitialScroll = false; await vm.handleTabChange(item.key) }
                } label: {
                    HStack { Text(item.label); if item.closed { Text("(Closed)") } }
                }
            }
        } label: {
            HStack {
                Text(vm.selectedDropdownLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(white: 0.5))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(white: 0.88), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }
 
    // MARK: Content
    private var content: some View {
        VStack(spacing: 0) {
            if vm.selectedTab.hasPrefix("#") {
                ticketBanner.padding(.top, 8)
            }
 
            SearchAndFiltersBar(vm: vm, didInitialScroll: $didInitialScroll)
                .padding(.vertical, 8)
 
            MessagesListView(
                vm: vm,
                previewImageURL: $previewImageURL,
                previewItem: $previewItem,
                didInitialScroll: $didInitialScroll,
                lastBottomId: $lastBottomId
            )
 
            if let reply = vm.replyToMessage {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Replying to \(reply.engineer_name)")
                            .font(.system(size: 13, weight: .bold))
                        Text(reply.message_text)
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    Spacer()
                    Button { vm.replyToMessage = nil } label: { Image(systemName: "xmark").foregroundStyle(.blue) }
                }
                .padding(10)
                .background(Color(red: 0.93, green: 0.95, blue: 0.98))
                .overlay(Rectangle().fill(Color.blue).frame(width: 4), alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 12)
            }
        }
        .background(Color(white: 0.97))
    }
 
    private var ticketBanner: some View {
        let ticketId = String(vm.selectedTab.dropFirst())
        let closed = vm.isTicketClosed(ticketId)
        return HStack(spacing: 10) {
            if let ticket = vm.externalTickets.first(where: { $0.issue_id == ticketId }) {
                let label = ticket.ticket_title ?? ticket.description ?? "Ticket #\(ticketId)"
                if vm.isEditingTitle {
                    HStack(spacing: 8) {
                        TextField("Enter new title", text: $vm.editedTitle).textFieldStyle(.roundedBorder)
                        Button { Task { await vm.updateTicketTitle(ticketId, to: vm.editedTitle); vm.isEditingTitle = false } } label: { Image(systemName: "checkmark.circle.fill").foregroundColor(.green) }
                        Button { vm.isEditingTitle = false } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.red) }
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(closed ? "\(label) (Closed)" : label)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(red: 0.16, green: 0.21, blue: 0.39))
                            .lineLimit(2)
                        Button { vm.editedTitle = label; vm.isEditingTitle = true } label: { Image(systemName: "pencil").foregroundColor(.blue) }
                    }
                }
            } else {
                Text("Ticket #\(ticketId)").font(.system(size: 14, weight: .bold))
            }
            Spacer()
            Menu {
                if closed { Button("Reopen Ticket") { Task { await vm.handleReopenTicket(ticketId) } } }
                else { Button("Close Ticket") { Task { await vm.handleCloseTicket(ticketId) } } }
            } label: {
                Image(systemName: "ellipsis").foregroundColor(.secondary).padding(8)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(closed ? Color(red: 0.97, green: 0.86, blue: 0.86) : Color(red: 0.91, green: 0.94, blue: 0.99))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
    }
 
    // MARK: Composer
    private var composer: some View {
        VStack(spacing: 0) {
            Divider()
 
            if !vm.newMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { vm.showRecipientSelector = true } label: {
                    HStack {
                        Image(systemName: vm.selectedSendTarget == .customer ? "person" : "person.2").foregroundStyle(.secondary)
                        Text(vm.selectedSendTarget.display).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text("Tap to change").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10).background(Color(white: 0.96))
                }
                .confirmationDialog("Select Recipient", isPresented: $vm.showRecipientSelector, titleVisibility: .visible) {
                    Button("Team") { vm.selectedSendTarget = .internalType }
                    Button("Customer") { vm.selectedSendTarget = .customer }
                    Button("Cancel", role: .cancel) {}
                }
            }
 
            HStack(spacing: 10) {
                TextField("Share your updates...", text: $vm.newMessage, axis: .vertical)
                    .font(.system(size: 15))
                    .lineLimit(1...5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(white: 0.95))
                    .clipShape(RoundedRectangle(cornerRadius: 24))
 
                Menu {
                    #if canImport(UIKit)
                    Button("Camera") { showCamera = true }
                    #endif
                    Button("Gallery") { showImagePicker = true }
                    Button("Documents") { showDocumentImporter = true }
                } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(white: 0.45))
                }
 
                Button {
                    if speech.isRecording { speech.stopRecording() }
                    else { speech.startRecording { text in vm.newMessage = text } }
                } label: {
                    Image(systemName: speech.isRecording ? "mic.fill" : "mic")
                        .font(.system(size: 20))
                        .foregroundColor(speech.isRecording ? .red : Color(white: 0.45))
                }
 
                Button {
                    speech.stopRecording()
                    Task { await vm.sendMessage() }
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(Color(red: 0.22, green: 0.50, blue: 1.0))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white)
 
            if !vm.newFiles.isEmpty {
                AttachmentGrid(files: vm.newFiles, onRemove: { vm.newFiles.remove(at: $0) }, onPreview: { previewImageURL = $0 })
                    .padding(.horizontal, 12).padding(.bottom, 8).background(Color.white)
            }
        }
    }
}
 
// MARK: - Search / Filters Bar
 
private struct SearchAndFiltersBar: View {
    @ObservedObject var vm: PropertyChatsVM
    @Binding var didInitialScroll: Bool
 
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(white: 0.6))
                    .font(.system(size: 14))
                TextField("Search...", text: Binding(get: { vm.searchQuery }, set: { vm.updateSearch($0) }))
                    .font(.system(size: 14))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(white: 0.88), lineWidth: 1))
 
            if vm.selectedTab == "general" {
                HStack(spacing: 6) {
                    // "All" pill button
                    Button {
                        vm.filter = .all; vm.updateSearch(""); didInitialScroll = false
                        Task { await vm.fetchMessages(initialLoad: true) }
                    } label: {
                        Text("All")
                            .font(.system(size: 13, weight: vm.filter == .all ? .bold : .regular))
                            .foregroundStyle(vm.filter == .all ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(vm.filter == .all ? Color(red: 0.22, green: 0.50, blue: 1.0) : Color.white)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(vm.filter == .all ? Color.clear : Color(white: 0.88), lineWidth: 1))
                    }
 
                    // Icon-only circle buttons for other filters
                    ForEach([MessageFilter.tagged, .starred, .pinned]) { filterCase in
                        Button {
                            vm.filter = filterCase; vm.updateSearch(""); didInitialScroll = false
                            Task { await vm.fetchMessages(initialLoad: true) }
                        } label: {
                            Image(systemName: filterCase.icon)
                                .font(.system(size: 14))
                                .foregroundStyle(vm.filter == filterCase ? Color(red: 0.22, green: 0.50, blue: 1.0) : Color(white: 0.45))
                                .frame(width: 36, height: 36)
                                .background(vm.filter == filterCase ? Color(red: 0.22, green: 0.50, blue: 1.0).opacity(0.1) : Color.white)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(vm.filter == filterCase ? Color.clear : Color(white: 0.88), lineWidth: 1))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
    }
}
 
// MARK: - Messages List
 
private struct MessagesListView: View {
    @ObservedObject var vm: PropertyChatsVM
    @Binding var previewImageURL: URL?
    @Binding var previewItem: ImagePreviewItem?
    @Binding var didInitialScroll: Bool
    @Binding var lastBottomId: Int?
 
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(vm.displayedMessages) { msg in
                        MessageRow(
                            msg: msg,
                            isMine: msg.employee_code == vm.userDetails.employee_code,
                            nameColor: vm.colorForName(msg.engineer_name),
                            onPreviewImage: { url in previewItem = ImagePreviewItem(url: url); previewImageURL = url },
                            onToggleStar: { Task { await vm.toggleStar(msg.message_id) } },
                            onRaiseTicket: {
                                vm.replyToMessage = msg
                                vm.ticketTitle = msg.message_text.isEmpty ? "New Ticket" : msg.message_text
                                vm.ticketDescription = msg.message_text
                                Task { await vm.fetchAssigneesIfNeeded() }
                                vm.showTicketModal = true
                            },
                            onTagTicket: {
                                vm.messageToTag = msg
                                Task { await vm.loadAvailableTickets() }
                                vm.showTagSelector = true
                            },
                            onReply: { vm.replyToMessage = msg }
                        )
                        .id(msg.id)
                        .task {
                            if msg.id == vm.messages.first?.id { await vm.loadMoreIfNeeded(firstItemId: msg.id) }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            .background(Color(white: 0.97))
            .onChange(of: vm.displayedMessages.count) { _ in
                guard let last = vm.displayedMessages.last?.id else { return }
                if !didInitialScroll || lastBottomId != last {
                    didInitialScroll = true; lastBottomId = last
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.22)) { proxy.scrollTo(last, anchor: .bottom) }
                    }
                }
            }
        }
    }
}
 
// MARK: - Message Row (Image 2 style: name • time inline, right-aligned for own messages)
 
struct MessageRow: View {
    let msg: PropertyChatMessage
    let isMine: Bool
    let nameColor: Color
 
    var onPreviewImage: (URL) -> Void
    var onToggleStar: () -> Void
    var onRaiseTicket: () -> Void
    var onTagTicket: () -> Void
    var onReply: () -> Void
 
    private var displayName: String {
        msg.engineer_name.isEmpty ? "Unknown" : msg.engineer_name
    }
 
    var body: some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
            // ── Name · Time header row ──
            HStack(spacing: 4) {
                if isMine { Spacer() }
 
                Text(isMine ? "You" : displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isMine ? Color(white: 0.4) : nameColor)
 
                Text("·")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.6))
 
                Text(MessageRow.formatTime(msg.created_at))
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.55))
 
                if !isMine { Spacer() }
            }
            .padding(.horizontal, 2)
 
            // ── Bubble ──
            HStack(alignment: .bottom, spacing: 0) {
                if isMine { Spacer(minLength: 52) }
 
                bubbleContent
 
                if !isMine { Spacer(minLength: 52) }
            }
        }
        .padding(.vertical, 4)
    }
 
    private var bubbleContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Ticket title
            if let ticketTitle = msg.ticket_title, !ticketTitle.isEmpty {
                Text("📌 \(ticketTitle)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 0.22, green: 0.29, blue: 0.46))
                    .lineLimit(2)
            }
 
            // Linked ticket badge row
            if let linkedTicketId = msg.linked_ticket_id {
                HStack(spacing: 6) {
                    Text("🎫 \(linkedTicketId.split(separator: "_").last.map(String.init) ?? linkedTicketId)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.blue)
                    if let status = msg.ticket_status {
                        Text(status)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(status.lowercased() == "closed" ? Color.red.opacity(0.15) : Color.green.opacity(0.15))
                            .foregroundStyle(status.lowercased() == "closed" ? .red : .green)
                            .clipShape(Capsule())
                    }
                    if let priority = msg.ticket_priority {
                        Text(priority)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.15))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }
                }
            }
 
            // Reply-to snippet
            if let replyText = msg.reply_to_text, !replyText.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Replying to \(msg.reply_to_engineer_name ?? "message")")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text(replyText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(8)
                .background(Color.black.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
 
            // Message text
            if !msg.message_text.isEmpty {
                Text(msg.message_text)
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)
            }
 
            // Files
            if !msg.files.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(msg.files) { file in
                        if let uri = file.uri, let url = URL(string: uri), file.type.hasPrefix("image") {
                            Button { onPreviewImage(url) } label: {
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .success(let image): image.resizable().scaledToFill()
                                    default: Rectangle().fill(Color(white: 0.92)).overlay(Image(systemName: "photo"))
                                    }
                                }
                                .frame(width: 200, height: 140)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        } else if let uri = file.uri, let url = URL(string: uri) {
                            Link(destination: url) {
                                HStack(spacing: 8) { Image(systemName: "doc.fill"); Text(file.name).lineLimit(1) }
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                }
            }
 
            // Reactions
            if let reactions = msg.reactions, !reactions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(reactions.keys.sorted(), id: \.self) { emoji in
                        let count = reactions[emoji]?.count ?? 0
                        Text("\(emoji) \(count)")
                            .font(.system(size: 11))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.black.opacity(0.06))
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(bubbleBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Menu {
                Button { onReply() } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                Button { onToggleStar() } label: { Label(msg.is_starred == true ? "Unflag" : "Flag", systemImage: msg.is_starred == true ? "flag.slash" : "flag") }
                Button { onRaiseTicket() } label: { Label("Raise Ticket", systemImage: "ticket") }
                Button { onTagTicket() } label: { Label("Tag to Ticket", systemImage: "tag") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(white: 0.45))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .padding(.trailing, 8)
        }
    }
 
    private var bubbleBackground: Color {
        if msg.ticket_type == "customer" { return Color(red: 1.0, green: 0.97, blue: 0.88) }
        return isMine ? Color(red: 0.87, green: 0.93, blue: 1.0) : Color.white
    }
 
    static func formatTime(_ input: String) -> String {
        let date = Date.fromCustomOrISO(input)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMM yyyy, HH:mm"
        return formatter.string(from: date)
    }
}
 
// MARK: - Attachment Grid
 
struct AttachmentGrid: View {
    let files: [FileAttachment]
    var onRemove: (Int) -> Void
    var onPreview: (URL) -> Void
 
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 10)], spacing: 10) {
            ForEach(Array(files.enumerated()), id: \.offset) { index, file in
                ZStack(alignment: .topTrailing) {
                    if let uri = file.uri, let url = URL(string: uri), file.type.hasPrefix("image") {
                        Button { onPreview(url) } label: {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image): image.resizable().scaledToFill()
                                default: Rectangle().fill(Color(white: 0.92))
                                }
                            }
                            .frame(width: 80, height: 80)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "doc.fill").font(.system(size: 28)).foregroundStyle(.secondary)
                            Text(file.name).font(.system(size: 11)).lineLimit(1)
                        }
                        .frame(width: 80, height: 80)
                        .background(Color(white: 0.95))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    Button { onRemove(index) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.white, .red)
                    }
                    .offset(x: 4, y: -4)
                }
            }
        }
    }
}
 
// MARK: - Raise Ticket Sheet
 
private struct RaiseTicketSheet: View {
    @ObservedObject var vm: PropertyChatsVM
    @Environment(\.dismiss) private var dismiss
    @State private var selectedType: TicketType = .internalType
 
    var body: some View {
        NavigationView {
            Form {
                Section("Ticket Type") {
                    Picker("Type", selection: $selectedType) { ForEach(TicketType.allCases) { Text($0.display).tag($0) } }.pickerStyle(.segmented)
                }
                Section("Title") { TextField("Enter title", text: $vm.ticketTitle) }
                Section("Description") { TextField("Enter description", text: $vm.ticketDescription, axis: .vertical).lineLimit(3...6) }
                Section("Priority") {
                    Picker("Priority", selection: $vm.ticketPriority) { ForEach(TicketPriority.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                }
                Section("Assign To") {
                    if vm.assignedToOptions.isEmpty {
                        Text("No assignees loaded").foregroundStyle(.secondary)
                    } else {
                        Picker("Assignee", selection: Binding(get: { vm.selectedAssignee?.key ?? "" }, set: { newValue in vm.selectedAssignee = vm.assignedToOptions.first(where: { $0.key == newValue }) })) {
                            Text("Select").tag("")
                            ForEach(vm.assignedToOptions, id: \.key) { Text($0.label).tag($0.key) }
                        }
                    }
                }
            }
            .navigationTitle("Raise Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard let msg = vm.replyToMessage else { return }
                        Task { await vm.raiseTicketFromMessage(msg, type: selectedType); vm.showTicketModal = false; dismiss() }
                    }
                    .disabled(vm.ticketTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { Task { await vm.fetchAssigneesIfNeeded() } }
        }
    }
}
 
// MARK: - Tag Ticket Sheet
 
private struct TagTicketSheet: View {
    @ObservedObject var vm: PropertyChatsVM
    @Environment(\.dismiss) private var dismiss
 
    var body: some View {
        NavigationView {
            List {
                ForEach(vm.availableTickets) { ticket in
                    Button {
                        guard let msg = vm.messageToTag else { return }
                        let label = ticket.ticket_title ?? ticket.description ?? ticket.issue_id
                        Task { await vm.tagMessage(msg, to: ticket.issue_id, ticketLabel: label); vm.showTagSelector = false; dismiss() }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ticket.ticket_title ?? ticket.description ?? "Untitled Ticket").font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                                Text(ticket.issue_id).font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if (ticket.status ?? "").lowercased() == "closed" {
                                Text("Closed").font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 4).background(Color.red.opacity(0.12)).foregroundStyle(.red).clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tag to Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
 
// MARK: - Zoom View
 
struct ZoomImageView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
 
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.96).ignoresSafeArea()
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty: ProgressView().tint(.white)
                case .success(let image):
                    image.resizable().scaledToFit().scaleEffect(scale)
                        .gesture(MagnificationGesture().onChanged { scale = $0 }.onEnded { _ in withAnimation { scale = min(max(scale, 1), 4) } })
                        .padding()
                case .failure: Image(systemName: "exclamationmark.triangle").foregroundStyle(.white)
                @unknown default: EmptyView()
                }
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundStyle(.white).padding()
            }
        }
    }
}
 
// MARK: - Preview
 
struct PropertyChatsView_Previews: PreviewProvider {
    static var previews: some View {
        PropertyChatsView(
            propertyId: "LAK_RES_001_LuxuryVilla",
            projectId: "PROJECT_123",
            userDetails: ChatUserDetails(employee_code: "EMP001", first_name: "Jaswanth", last_name: "D", email: "j@x.com")
        )
    }
}
 


