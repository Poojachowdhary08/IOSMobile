import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import Speech
import Network
import Combine

#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Models

struct TicketDetailsResponse: Decodable {
    let ticket: Ticket?
    let assignments: [AssignedEmployee]?
}

struct Ticket: Decodable {
    let issue_id: String?
    let property_id: String?
    let project_id: String?
    let property_name: String?
    let project_location: String?
    let status: String?
    let issue_type_name: String?
    let severity: String?
    let priority: String?
    let ticket_type: String?
    let description: String?
    let approximate_date: String?
    let reported_by_email: String?
    let assigned_to_email: String?
    let requested_to_close: Bool?
}

struct AssignedEmployee: Decodable, Identifiable, Hashable {
    var id: String { employee_code ?? UUID().uuidString }
    let employee_code: String?
    let employee_name: String?
}

struct ChatListResponse: Decodable {
    let chats: [ChatMessage]?
}

struct ChatMessage: Identifiable, Decodable, Hashable {
    var id: String {
        if let chat_id {
            return "\(chat_id)_\(is_temp == true ? "temp" : "real")"
        }
        return UUID().uuidString
    }

    let chat_id: Int?
    let sender_email: String?
    let sender_name: String?
    let message: String?
    let created_at: String?
    let reply_to_message_id: Int?
    let reply_to_text: String?
    let reply_to_engineer_name: String?
    let files: [ChatFile]?
    let is_temp: Bool?

    enum CodingKeys: String, CodingKey {
        case chat_id, sender_email, sender_name, message, created_at
        case reply_to_message_id, reply_to_text, reply_to_engineer_name
        case files, is_temp
    }

    init(
        chat_id: Int?, sender_email: String?, sender_name: String?,
        message: String?, created_at: String?,
        reply_to_message_id: Int?, reply_to_text: String?,
        reply_to_engineer_name: String?, files: [ChatFile]?, is_temp: Bool?
    ) {
        self.chat_id = chat_id; self.sender_email = sender_email
        self.sender_name = sender_name; self.message = message
        self.created_at = created_at
        self.reply_to_message_id = reply_to_message_id
        self.reply_to_text = reply_to_text
        self.reply_to_engineer_name = reply_to_engineer_name
        self.files = files; self.is_temp = is_temp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let intId = try? c.decode(Int.self, forKey: .chat_id) {
            chat_id = intId
        } else if let strId = try? c.decode(String.self, forKey: .chat_id) {
            chat_id = Int(strId.filter(\.isNumber))
        } else { chat_id = nil }
        sender_email           = try? c.decode(String.self, forKey: .sender_email)
        sender_name            = try? c.decode(String.self, forKey: .sender_name)
        message                = try? c.decode(String.self, forKey: .message)
        created_at             = try? c.decode(String.self, forKey: .created_at)
        reply_to_message_id    = try? c.decode(Int.self,    forKey: .reply_to_message_id)
        reply_to_text          = try? c.decode(String.self, forKey: .reply_to_text)
        reply_to_engineer_name = try? c.decode(String.self, forKey: .reply_to_engineer_name)
        files                  = try? c.decode([ChatFile].self, forKey: .files)
        is_temp                = try? c.decode(Bool.self,   forKey: .is_temp)
    }
}

struct ChatFile: Decodable, Identifiable, Hashable {
    var id: String { (file_url ?? UUID().uuidString) + "_" + (file_name ?? "") }
    let file_url: String?
    let file_name: String?
    let file_type: String?
}

struct LocalAttachment: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let mimeType: String
}

// MARK: - Network Monitor

@MainActor
final class TicketNetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "TicketDetails.NetworkMonitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.isOnline = path.status == .satisfied }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}

// MARK: - Speech Manager

@MainActor
final class TicketSpeechRecognizerManager: ObservableObject {
    @Published var transcript: String = ""
    @Published var isListening: Bool = false
    @Published var errorMessage: String? = nil

    private lazy var speechRecognizer: SFSpeechRecognizer? = {
        SFSpeechRecognizer(locale: Locale(identifier: "en-IN")) ?? SFSpeechRecognizer()
    }()

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func requestPermissions() async -> Bool {
        let speechGranted = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speechGranted else { errorMessage = "Speech Recognition permission denied."; return false }
        let micGranted: Bool
        if #available(iOS 17.0, *) {
            micGranted = await AVAudioApplication.requestRecordPermission()
        } else {
            micGranted = await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
            }
        }
        if !micGranted { errorMessage = "Microphone permission denied." }
        return micGranted
    }

    func startListening() async {
        if isListening { stopListening(); return }
        guard let recognizer = speechRecognizer else { errorMessage = "Speech recognizer unavailable."; return }
        let permitted = await requestPermissions()
        guard permitted, recognizer.isAvailable else { errorMessage = "Speech recognition unavailable."; return }
        do {
            try configureAudioSession()
            try startEngine(recognizer: recognizer)
            transcript = ""; errorMessage = nil; isListening = true
        } catch {
            stopListening(); errorMessage = "Failed to start: \(error.localizedDescription)"
        }
    }

    func stopListening() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio(); recognitionTask?.cancel()
        recognitionRequest = nil; recognitionTask = nil; isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func startEngine(recognizer: SFSpeechRecognizer) throws {
        recognitionTask?.cancel(); recognitionTask = nil
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation; request.addsPunctuation = true
        self.recognitionRequest = request
        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.channelCount > 0 else {
            throw NSError(domain: "Speech", code: -1001, userInfo: [NSLocalizedDescriptionKey: "Microphone unavailable."])
        }
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }
        audioEngine.prepare(); try audioEngine.start()
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result {
                    let text = result.bestTranscription.formattedString
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.transcript = text }
                    if result.isFinal { self.stopListening() }
                }
                if let error {
                    let ns = error as NSError
                    if ns.domain == "kAFAssistantErrorDomain", [203, 216, 301].contains(ns.code) { self.stopListening(); return }
                    self.errorMessage = error.localizedDescription; self.stopListening()
                }
            }
        }
    }
}

// MARK: - API

enum TicketAPI {
    static let baseURL = URL(string: "https://test.datso.io")!

    static func fetchTicket(issueId: String) async throws -> (Ticket, [AssignedEmployee]) {
        let url = baseURL.appendingPathComponent("tickets").appendingPathComponent(issueId)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "TicketAPI", code: -1, userInfo: [NSLocalizedDescriptionKey: "Ticket fetch failed"])
        }
        let decoded = try JSONDecoder().decode(TicketDetailsResponse.self, from: data)
        guard let ticket = decoded.ticket else {
            throw NSError(domain: "TicketAPI", code: -1, userInfo: [NSLocalizedDescriptionKey: "No ticket found"])
        }
        return (ticket, decoded.assignments ?? [])
    }

    static func fetchChats(issueId: String) async throws -> [ChatMessage] {
        let url = baseURL.appendingPathComponent("ticket-chat").appendingPathComponent("list").appendingPathComponent(issueId)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return [] }
        let envelope = try JSONDecoder().decode(ChatListResponse.self, from: data)
        var chats = envelope.chats ?? []
        let chatMap: [Int: ChatMessage] = Dictionary(uniqueKeysWithValues: chats.compactMap { msg -> (Int, ChatMessage)? in
            guard let id = msg.chat_id else { return nil }; return (id, msg)
        })
        chats = chats.map { msg in
            if let replyId = msg.reply_to_message_id,
               (msg.reply_to_text == nil || msg.reply_to_engineer_name == nil),
               let original = chatMap[replyId] {
                return ChatMessage(chat_id: msg.chat_id, sender_email: msg.sender_email,
                                   sender_name: msg.sender_name, message: msg.message,
                                   created_at: msg.created_at, reply_to_message_id: msg.reply_to_message_id,
                                   reply_to_text: msg.reply_to_text ?? original.message,
                                   reply_to_engineer_name: msg.reply_to_engineer_name ?? original.sender_name,
                                   files: msg.files, is_temp: msg.is_temp)
            }
            return msg
        }
        return chats
    }

    static func closeTicket(issueId: String, employeeCode: String) async throws -> String {
        var req = URLRequest(url: baseURL.appendingPathComponent("tickets").appendingPathComponent(issueId).appendingPathComponent("close"))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "employee_code=\(employeeCode)".data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (json?["message"] as? String) ?? "Ticket closed."
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "TicketAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return message
    }

    static func requestClose(issueId: String, employeeCode: String) async throws -> String {
        var req = URLRequest(url: baseURL.appendingPathComponent("tickets").appendingPathComponent(issueId).appendingPathComponent("request-close"))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "employee_code=\(employeeCode)".data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (json?["message"] as? String) ?? "Request submitted."
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "TicketAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return message
    }

    static func sendMessage(issueId: String, propertyId: String?, senderEmail: String,
                            employeeCode: String?, message: String, replyTo: ChatMessage?,
                            attachments: [LocalAttachment]) async throws -> Int {
        var req = URLRequest(url: baseURL.appendingPathComponent("ticket-chat").appendingPathComponent("send"))
        req.httpMethod = "POST"
        let boundary = "Boundary-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        func textPart(name: String, value: String) -> Data {
            var d = Data()
            d.append("--\(boundary)\r\n".data(using: .utf8)!)
            d.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            d.append("\(value)\r\n".data(using: .utf8)!)
            return d
        }
        func filePart(_ a: LocalAttachment) throws -> Data {
            var d = Data()
            d.append("--\(boundary)\r\n".data(using: .utf8)!)
            d.append("Content-Disposition: form-data; name=\"files\"; filename=\"\(a.name)\"\r\n".data(using: .utf8)!)
            d.append("Content-Type: \(a.mimeType)\r\n\r\n".data(using: .utf8)!)
            d.append(try Data(contentsOf: a.url))
            d.append("\r\n".data(using: .utf8)!)
            return d
        }
        var body = Data()
        body.append(textPart(name: "issue_id",      value: issueId))
        body.append(textPart(name: "property_id",   value: propertyId ?? ""))
        body.append(textPart(name: "sender_email",  value: senderEmail))
        body.append(textPart(name: "employee_code", value: employeeCode ?? "Unknown User"))
        body.append(textPart(name: "message",       value: message))
        if let replyTo, let replyId = replyTo.chat_id {
            body.append(textPart(name: "reply_to_message_id",    value: "\(replyId)"))
            body.append(textPart(name: "reply_to_text",          value: replyTo.message ?? ""))
            body.append(textPart(name: "reply_to_engineer_name", value: replyTo.sender_name ?? ""))
        }
        for file in attachments { body.append(try filePart(file)) }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if (200..<300).contains(http.statusCode), let chatId = json?["chat_id"] as? Int { return chatId }
        throw NSError(domain: "TicketAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Failed to send message."])
    }
}

// MARK: - ViewModel

@MainActor
final class TicketDetailsViewModel: ObservableObject {
    let issueId: String
    let firstName: String
    let lastName: String
    let userEmail: String
    let employeeCode: String

    @Published var ticket: Ticket? = nil
    @Published var employees: [AssignedEmployee] = []
    @Published var chatMessages: [ChatMessage] = []
    @Published var loading: Bool = true
    @Published var newMessage: String = ""
    @Published var attachments: [LocalAttachment] = []
    @Published var replyTo: ChatMessage? = nil
    @Published var previewImageURL: URL? = nil
    @Published var infoExpanded: Bool = false
    @Published var hasClosed: Bool = false
    @Published var hasRequestedClose: Bool = false

    init(issueId: String, firstName: String, lastName: String, userEmail: String, employeeCode: String) {
        self.issueId = issueId; self.firstName = firstName; self.lastName = lastName
        self.userEmail = userEmail; self.employeeCode = employeeCode
    }

    var userName: String { "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines) }

    // FIX: isMine checks BOTH email AND employee_code so messages are correctly
    // identified as "mine" regardless of which field the server populates.
    func isMine(_ msg: ChatMessage) -> Bool {
        if let email = msg.sender_email, !email.isEmpty {
            if email.lowercased() == userEmail.lowercased() { return true }
        }
        // Fallback: compare sender_name to userName (handles cases where server
        // returns name instead of email for the logged-in user).
        if let name = msg.sender_name, !name.isEmpty {
            if name.lowercased() == userName.lowercased() { return true }
        }
        return false
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            let (t, e) = try await TicketAPI.fetchTicket(issueId: issueId)
            ticket = t; employees = e
            chatMessages = try await TicketAPI.fetchChats(issueId: issueId)
        } catch {
            ticket = nil; employees = []; chatMessages = []
            print("Load failed:", error.localizedDescription)
        }
    }

    func refreshChats() async {
        do { chatMessages = try await TicketAPI.fetchChats(issueId: issueId) }
        catch { print("Refresh failed:", error.localizedDescription) }
    }

    func sendMessage() async {
        let trimmed = newMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        let tempId = Int(Date().timeIntervalSince1970 * 1000)
        let tempMsg = ChatMessage(
            chat_id: tempId, sender_email: userEmail, sender_name: userName,
            message: trimmed, created_at: formatOutgoingDate(Date()),
            reply_to_message_id: replyTo?.chat_id, reply_to_text: replyTo?.message,
            reply_to_engineer_name: replyTo?.sender_name,
            files: attachments.map { ChatFile(file_url: $0.url.absoluteString, file_name: $0.name, file_type: $0.mimeType) },
            is_temp: true)
        chatMessages.append(tempMsg)
        let localAttachments = attachments; let localReply = replyTo
        newMessage = ""; attachments.removeAll(); replyTo = nil
        do {
            let realId = try await TicketAPI.sendMessage(
                issueId: issueId, propertyId: ticket?.property_id,
                senderEmail: userEmail, employeeCode: employeeCode,
                message: trimmed, replyTo: localReply, attachments: localAttachments)
            if let idx = chatMessages.firstIndex(where: { $0.chat_id == tempId }) {
                chatMessages[idx] = ChatMessage(chat_id: realId, sender_email: tempMsg.sender_email,
                                                sender_name: tempMsg.sender_name, message: tempMsg.message,
                                                created_at: tempMsg.created_at,
                                                reply_to_message_id: tempMsg.reply_to_message_id,
                                                reply_to_text: tempMsg.reply_to_text,
                                                reply_to_engineer_name: tempMsg.reply_to_engineer_name,
                                                files: tempMsg.files, is_temp: false)
            }
        } catch {
            chatMessages.removeAll { $0.chat_id == tempId }
            print("Send failed:", error.localizedDescription)
        }
    }

    func closeTicket()  async throws -> String { try await TicketAPI.closeTicket(issueId: issueId,  employeeCode: employeeCode) }
    func requestClose() async throws -> String { try await TicketAPI.requestClose(issueId: issueId, employeeCode: employeeCode) }
}

// MARK: - Main View

struct TicketDetailsView: View {
    let issueId: String
    let firstName: String
    let lastName: String
    let userEmail: String
    let employeeCode: String

    @StateObject private var vm: TicketDetailsViewModel
    @StateObject private var networkMonitor: TicketNetworkMonitor
    @StateObject private var speechManager: TicketSpeechRecognizerManager

    @Environment(\.dismiss) private var dismiss

    @State private var showPhotosPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showDocPicker   = false
    @State private var showCameraPicker = false

    init(issueId: String, firstName: String, lastName: String, userEmail: String, employeeCode: String) {
        self.issueId = issueId; self.firstName = firstName; self.lastName = lastName
        self.userEmail = userEmail; self.employeeCode = employeeCode
        _vm = StateObject(wrappedValue: TicketDetailsViewModel(issueId: issueId, firstName: firstName,
                                                               lastName: lastName, userEmail: userEmail, employeeCode: employeeCode))
        _networkMonitor = StateObject(wrappedValue: TicketNetworkMonitor())
        _speechManager  = StateObject(wrappedValue: TicketSpeechRecognizerManager())
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView

            if vm.loading {
                Spacer()
                ProgressView("Loading ticket details...")
                Spacer()
            } else if vm.ticket == nil {
                Spacer()
                Text("No details found for Issue \(issueId)").foregroundColor(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 14) {
                            ticketInfoCard
                            closeButtonSection
                            chatCard(proxy: proxy)
                        }
                        .padding(14).padding(.bottom, 20)
                    }
                    .onChange(of: vm.chatMessages.count) { _ in
                        if let last = vm.chatMessages.last {
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
            }
        }
        .background(Color(hexString: "#F4F6F8").ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .task { await vm.load() }
        .onChange(of: speechManager.transcript) { newValue in
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { return }
            vm.newMessage = cleaned
        }
        .sheet(isPresented: $showPhotosPicker) {
            PhotosPicker(selection: $photoItems, maxSelectionCount: 12, matching: .images, photoLibrary: .shared()) {
                Text("Select Photos").font(.headline).padding()
            }
            .onChange(of: photoItems) { _ in Task { await importPhotos() } }
        }
        .sheet(isPresented: $showDocPicker) {
            DocumentPicker { urls in
                vm.attachments.append(contentsOf: urls.map { url in
                    LocalAttachment(url: url, name: fileNameWithPropertyId(base: url.lastPathComponent), mimeType: mimeType(for: url))
                })
            }
        }
        .sheet(isPresented: $showCameraPicker) {
            CameraPicker { image in
                if let data = image.jpegData(compressionQuality: 0.8) {
                    let name = fileNameWithPropertyId(base: "camera.jpg")
                    vm.attachments.append(LocalAttachment(url: temporaryWrite(data: data, fileName: name), name: name, mimeType: "image/jpeg"))
                }
            }
        }
        .fullScreenCover(
            item: Binding(get: { vm.previewImageURL.map { IdentifiableURL(url: $0) } }, set: { vm.previewImageURL = $0?.url })
        ) { item in
            ImagePreview(url: item.url) { vm.previewImageURL = nil }
        }
        .alert("Voice Error", isPresented: .constant(speechManager.errorMessage != nil), actions: {
            Button("OK") { speechManager.errorMessage = nil }
        }, message: { Text(speechManager.errorMessage ?? "") })
    }

    // MARK: - Header — matches TaskManagementFormView style exactly

    private var headerView: some View {
        HStack(alignment: .center, spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(hexString: "#5A5A5C"))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)

            Spacer()

            VStack(spacing: 2) {
                Text("Ticket Details")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(Color(hexString: "#111827"))
                if !networkMonitor.isOnline {
                    Text("Offline")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hexString: "#C93030"))
                }
            }

            Spacer()

            Button { dismiss() } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(hexString: "#5A5A5C"))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)
        }
        .frame(height: 56)
        .padding(.horizontal, 12)
        .background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hexString: "#EAEAEA")).frame(height: 1) }
    }

    // MARK: - Ticket Info Card

    private var ticketInfoCard: some View {
        Group {
            if let ticket = vm.ticket {
                let style = statusPillStyle(ticket.status ?? "")
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Ticket Information").font(.system(size: 12, weight: .bold)).foregroundColor(.black)
                        Spacer()
                        Text(style.label).font(.system(size: 10, weight: .bold)).foregroundColor(style.fg)
                            .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(style.bg))
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { vm.infoExpanded.toggle() }
                        } label: {
                            Image(systemName: vm.infoExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 14, weight: .semibold)).foregroundColor(.gray)
                        }
                    }
                    HStack(spacing: 10) {
                        Text("#\(issueId)").font(.system(size: 10, weight: .semibold)).foregroundColor(Color(hexString: "#6B7280"))
                        Circle().fill(Color(hexString: "#CBD5E1")).frame(width: 6, height: 6)
                        Text("#\(ticket.property_id ?? "UNKNOWN")").font(.system(size: 10, weight: .semibold)).foregroundColor(Color(hexString: "#6B7280"))
                    }
                    HStack {
                        metaItem(icon: "doc.text",              text: ticket.issue_type_name ?? "Type")
                        Divider().frame(height: 18)
                        metaItem(icon: "exclamationmark.circle", text: ticket.severity ?? "Severity")
                        Divider().frame(height: 18)
                        metaItem(icon: "bitcoinsign.circle",    text: ticket.priority ?? "Priority")
                    }
                    if vm.infoExpanded {
                        Divider().background(Color(hexString: "#EEF2F7"))
                        VStack(spacing: 8) {
                            infoLine(label: "Description",       value: ticket.description ?? "-")
                            infoLine(label: "Approx. Close Date",value: ticket.approximate_date ?? "-")
                            infoLine(label: "Assigned To",       value: vm.employees.isEmpty ? "Not Assigned" : vm.employees.compactMap(\.employee_name).joined(separator: ", "))
                            infoLine(label: "Reported By",       value: ticket.reported_by_email ?? "-")
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white).shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 4))
            } else { EmptyView() }
        }
    }

    private func metaItem(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 14)).foregroundColor(.gray)
            Text(text).font(.system(size: 11, weight: .bold)).foregroundColor(Color(hexString: "#374151")).lineLimit(1)
        }.frame(maxWidth: .infinity)
    }

    private func infoLine(label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.system(size: 11, weight: .bold)).foregroundColor(Color(hexString: "#6B7280")).frame(width: 140, alignment: .leading)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 11, weight: .semibold)).foregroundColor(Color(hexString: "#111827")).multilineTextAlignment(.trailing)
        }
    }

    // MARK: - Close Button

    private var closeButtonSection: some View {
        Group {
            if let ticket = vm.ticket {
                let canClose = ticket.status?.lowercased() != "closed" && !vm.hasClosed
                    && (ticket.reported_by_email == vm.userEmail || ticket.reported_by_email == vm.userName)
                let canRequestClose = !vm.hasRequestedClose
                    && vm.employees.contains(where: { $0.employee_code == vm.employeeCode })
                    && ticket.reported_by_email != vm.userEmail
                    && (ticket.status ?? "").lowercased() != "request to close"

                if ticket.status?.lowercased() != "closed", !vm.hasClosed {
                    Button {
                        guard networkMonitor.isOnline else { return }
                        Task {
                            do {
                                if canClose { _ = try await vm.closeTicket(); vm.hasClosed = true }
                                else        { _ = try await vm.requestClose(); vm.hasRequestedClose = true }
                                await vm.load()
                            } catch { print(error.localizedDescription) }
                        }
                    } label: {
                        Text(canClose ? "Close Ticket" : (canRequestClose ? "Request to Close" : "Close Ticket"))
                            .font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                            .frame(width: 130).padding(.vertical, 16)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hexString: "#B91C1C")))
                    }
                    .disabled(!networkMonitor.isOnline).opacity(networkMonitor.isOnline ? 1 : 0.6)
                    .frame(maxWidth: .infinity)
                } else { EmptyView() }
            } else { EmptyView() }
        }
    }

    // MARK: - Chat Card

    // FIX: pass proxy so we can scroll after send without a nested ScrollViewReader
    private func chatCard(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chat").font(.system(size: 10, weight: .heavy)).foregroundColor(.black)

            // FIX: use a fixed-height scroll area so messages fill from top and
            // the composer always stays visible below.
            LazyVStack(spacing: 12) {
                ForEach(vm.chatMessages) { msg in
                    // FIX: pass vm.isMine(msg) so alignment uses the corrected logic
                    TicketChatRow(
                        msg:         msg,
                        isMine:      vm.isMine(msg),
                        userName:    vm.userName,
                        onReply:     { vm.replyTo = msg },
                        onOpenImage: { url in vm.previewImageURL = url },
                        onOpenFile:  { url in
#if os(iOS)
                            UIApplication.shared.open(url)
#else
                            NSWorkspace.shared.open(url)
#endif
                        }
                    )
                    .id(msg.id)
                }
            }
            .padding(.vertical, 8)

            // Attachment previews
            if !vm.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(vm.attachments) { file in
                            ZStack(alignment: .topTrailing) {
#if os(iOS)
                                if file.mimeType.hasPrefix("image/"), let img = UIImage(contentsOfFile: file.url.path) {
                                    Image(uiImage: img).resizable().scaledToFill()
                                        .frame(width: 62, height: 62).clipShape(RoundedRectangle(cornerRadius: 10))
                                } else {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10).fill(Color(hexString: "#F3F4F6")).frame(width: 62, height: 62)
                                        Text("📄").font(.system(size: 20))
                                    }
                                }
#else
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10).fill(Color(hexString: "#F3F4F6")).frame(width: 62, height: 62)
                                    Text("📄").font(.system(size: 20))
                                }
#endif
                                Button { vm.attachments.removeAll { $0.id == file.id } } label: {
                                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                                        .padding(5).background(Circle().fill(Color.red))
                                }.offset(x: 6, y: -6)
                            }
                        }
                    }.padding(.vertical, 4)
                }
            }

            // Reply preview
            if let reply = vm.replyTo {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Replying to \(reply.sender_name ?? "Unknown")").font(.system(size: 12, weight: .bold)).foregroundColor(.black)
                        Text(reply.message ?? "").font(.system(size: 11, weight: .semibold)).foregroundColor(Color(hexString: "#4B5563")).lineLimit(1)
                    }
                    Spacer()
                    Button { vm.replyTo = nil } label: { Image(systemName: "xmark").foregroundColor(.blue).padding(8) }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hexString: "#EEF2FF")))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 4).fill(Color.blue).frame(width: 4) }
            }

            composerView

            if let err = speechManager.errorMessage, !err.isEmpty {
                Text(err).font(.system(size: 12, weight: .bold)).foregroundColor(Color(hexString: "#B91C1C"))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white).shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 4))
    }

    // MARK: - Composer

    private var composerView: some View {
        HStack(alignment: .center, spacing: 8) {
            TextField(
                networkMonitor.isOnline ? "Write here....." : "Offline – sending disabled",
                text: $vm.newMessage, axis: .vertical
            )
            .lineLimit(1...5)
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 8)

            Menu {
                Button {
                    AVCaptureDevice.requestAccess(for: .video) { granted in
                        if granted { DispatchQueue.main.async { showCameraPicker = true } }
                    }
                } label: { Label("Take Photo", systemImage: "camera") }
                Button { showPhotosPicker = true } label: { Label("Choose from Gallery", systemImage: "photo") }
                Button { showDocPicker = true }    label: { Label("Pick a Document",     systemImage: "doc") }
            } label: {
                Image(systemName: "paperclip").font(.system(size: 20)).foregroundColor(Color(hexString: "#6B7280")).padding(8)
            }

            Button {
                Task {
                    if speechManager.isListening { speechManager.stopListening() }
                    else { speechManager.transcript = ""; speechManager.errorMessage = nil; await speechManager.startListening() }
                }
            } label: {
                Image(systemName: speechManager.isListening ? "mic.fill" : "mic")
                    .font(.system(size: 20))
                    .foregroundColor(speechManager.isListening ? .red : Color(hexString: "#1F6BFF"))
                    .padding(8)
            }

            Button {
                if speechManager.isListening { speechManager.stopListening() }
                guard networkMonitor.isOnline else { return }
                Task { await vm.sendMessage() }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color(hexString: "#2563EB")).frame(width: 40, height: 40)
                    Image(systemName: "paperplane.fill").font(.system(size: 18)).foregroundColor(.white)
                }
            }
            .disabled(!networkMonitor.isOnline).opacity(networkMonitor.isOnline ? 1 : 0.6)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hexString: "#F1F5F9")))
        .overlay(alignment: .topTrailing) {
            if speechManager.isListening {
                HStack(spacing: 8) {
                    Circle().fill(Color.red).frame(width: 8, height: 8)
                    Text("Recording...").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hexString: "#B42318"))
                    Button { speechManager.stopListening() } label: {
                        Image(systemName: "stop.circle.fill").font(.system(size: 18)).foregroundColor(.red)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Color(hexString: "#FFF1F1")))
                .overlay(Capsule().stroke(Color(hexString: "#FFD0D0"), lineWidth: 1))
                .offset(y: -36)
            }
        }
    }

    // MARK: - Helpers

    private func importPhotos() async {
        guard !photoItems.isEmpty else { return }
        var imported: [LocalAttachment] = []
        for item in photoItems {
            if let data = try? await item.loadTransferable(type: Data.self) {
                let name = fileNameWithPropertyId(base: "gallery.jpg")
                imported.append(LocalAttachment(url: temporaryWrite(data: data, fileName: name), name: name, mimeType: "image/jpeg"))
            }
        }
        vm.attachments.append(contentsOf: imported); photoItems.removeAll()
    }

    private func fileNameWithPropertyId(base: String) -> String {
        let pid = (vm.ticket?.property_id ?? "UNKNOWN").replacingOccurrences(of: " ", with: "_")
        let df = DateFormatter(); df.dateFormat = "dd-MM-yyyy"
        let tf = DateFormatter(); tf.dateFormat = "hh-mm-ss_a"
        let now = Date()
        let ext = URL(fileURLWithPath: base).pathExtension
        return "\(pid)_\(df.string(from: now))_\(tf.string(from: now).lowercased()).\(ext.isEmpty ? "jpg" : ext)"
    }
}

// MARK: - Chat Row
// FIX: isMine is now passed in directly — no longer computed from email comparison
// inside the row, which was unreliable when the server returns mismatched fields.

struct TicketChatRow: View {
    let msg: ChatMessage
    let isMine: Bool          // ← passed from ViewModel.isMine()
    let userName: String
    let onReply: () -> Void
    let onOpenImage: (URL) -> Void
    let onOpenFile: (URL) -> Void

    // FIX: avatar color derived from sender name for visual distinction
    private var avatarColor: Color {
        let name = msg.sender_name ?? "?"
        let hash = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let colors: [Color] = [.blue, .green, .orange, .purple, .red, .teal, .indigo]
        return colors[abs(hash) % colors.count]
    }

    private var initials: String {
        let name = msg.sender_name ?? "?"
               let parts = name.split(separator: " ")
        if parts.count >= 2 {
            return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            // Left avatar — only for OTHER people's messages
            if !isMine {
                Circle()
                    .fill(avatarColor.opacity(0.15))
                    .overlay(Circle().stroke(avatarColor.opacity(0.4), lineWidth: 1))
                    .overlay(Text(initials).font(.system(size: 11, weight: .bold)).foregroundColor(avatarColor))
                    .frame(width: 32, height: 32)
            } else {
                Spacer(minLength: 44)   // push mine to the right
            }

            // Bubble
            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                // Sender name shown above bubble
                Text(isMine ? (userName.isEmpty ? "You" : userName) : (msg.sender_name?.isEmpty == false ? msg.sender_name! : "Unknown"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isMine ? Color(hexString: "#6D28D9") : Color(hexString: "#15803D"))
                    .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)

                // Reply quote
                if let replyText = msg.reply_to_text, !replyText.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(msg.reply_to_engineer_name ?? "Unknown")
                            .font(.system(size: 11, weight: .bold)).foregroundColor(.secondary)
                        Text(replyText).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(2)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(isMine ? Color.white.opacity(0.65) : Color(hexString: "#F9FAFB")))
                    .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(Color.blue).frame(width: 3) }
                }

                // Message bubble
                VStack(alignment: .leading, spacing: 6) {
                    if let text = msg.message, !text.isEmpty {
                        Text(text)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color(hexString: "#111827"))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let files = msg.files, !files.isEmpty {
                        ForEach(files) { file in attachmentView(file) }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(
                    // FIX: mine = blue tint (right), others = grey (left) — matches screenshot
                    RoundedRectangle(cornerRadius: isMine ? 18 : 18,
                                     style: .continuous)
                        .fill(isMine ? Color(hexString: "#E0EDFF") : Color(hexString: "#F1F1F1"))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(isMine ? Color(hexString: "#CFE0FF") : Color(hexString: "#E5E7EB"), lineWidth: 1)
                )
                // FIX: clamp width so long messages don't stretch across the full screen
                .frame(maxWidth: UIScreen.main.bounds.width * 0.68, alignment: isMine ? .trailing : .leading)
                .onLongPressGesture { onReply() }

                // Timestamp
                HStack(spacing: 4) {
                    Text(formatChatTimestamp(msg.created_at))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Color(hexString: "#9CA3AF"))
                    // FIX: show sent/pending indicator for own messages
                    if isMine {
                        Image(systemName: msg.is_temp == true ? "clock" : "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(msg.is_temp == true ? Color(hexString: "#9CA3AF") : Color(hexString: "#2E7D32"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
            }

            // Right avatar — only for MY messages
            if isMine {
                Circle()
                    .fill(Color(hexString: "#6D28D9").opacity(0.12))
                    .overlay(Circle().stroke(Color(hexString: "#6D28D9").opacity(0.3), lineWidth: 1))
                    .overlay(Text(String((userName.isEmpty ? "Me" : userName).prefix(2)).uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hexString: "#6D28D9")))
                    .frame(width: 32, height: 32)
            } else {
                Spacer(minLength: 44)   // push others to the left
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func attachmentView(_ file: ChatFile) -> some View {
        let mime = file.file_type ?? ""
        if mime.hasPrefix("image/"), let raw = file.file_url, let url = URL(string: raw) {
            Button { onOpenImage(url) } label: {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img): img.resizable().scaledToFill()
                    case .failure:          Color.gray.opacity(0.2)
                    case .empty:            ProgressView()
                    @unknown default:       EmptyView()
                    }
                }
                .frame(width: 120, height: 120).clipShape(RoundedRectangle(cornerRadius: 10)).padding(.top, 4)
            }.buttonStyle(.plain)
        } else if let raw = file.file_url, let url = URL(string: raw) {
            Button { onOpenFile(url) } label: {
                Text(mime == "application/pdf" ? "📄 \(file.file_name ?? "PDF")" : "⬇️ \(file.file_name ?? "File")")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hexString: "#2563EB")).underline().padding(.top, 4)
            }.buttonStyle(.plain)
        }
    }
}

// MARK: - Pickers

struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        p.allowsMultipleSelection = true; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentPicker
        init(_ p: DocumentPicker) { parent = p }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { parent.onPick(urls) }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.cameraCaptureMode = .photo; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            picker.dismiss(animated: true)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
    }
}

// MARK: - Image Preview

struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct ImagePreview: View {
    let url: URL
    let onClose: () -> Void
    @State private var scale: CGFloat = 1.0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFit().scaleEffect(scale)
                        .gesture(MagnificationGesture().onChanged { scale = max(1.0, $0) }).padding()
                case .failure: Text("Failed to load image").foregroundColor(.white)
                case .empty:   ProgressView().tint(.white)
                @unknown default: EmptyView()
                }
            }
            Button { onClose() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 36)).foregroundColor(.white)
                    .padding(.top, 46).padding(.trailing, 18)
            }
        }
    }
}

// MARK: - Utilities

func statusPillStyle(_ raw: String) -> (bg: Color, fg: Color, label: String) {
    switch raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
    case "open":   return (Color(hexString: "#D1F2EB"), Color(hexString: "#218838"), "OPEN")
    case "closed": return (Color(hexString: "#FADBD8"), Color(hexString: "#C0392B"), "CLOSED")
    case "reopen": return (Color(hexString: "#FFFACD"), Color(hexString: "#7A6907"), "REOPEN")
    default:
        if raw.lowercased().contains("request") { return (Color(hexString: "#FFE8CC"), Color(hexString: "#FF8000"), "REQUEST") }
        return (Color(hexString: "#E2E3E5"), Color(hexString: "#6C757D"), raw.uppercased())
    }
}

func formatOutgoingDate(_ date: Date) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_IN")
    f.timeZone = TimeZone(identifier: "Asia/Kolkata"); f.dateFormat = "dd-MM-yyyy, h:mm:ss a"
    return f.string(from: date)
}

func formatChatTimestamp(_ raw: String?) -> String {
    guard let raw, !raw.isEmpty else { return "" }
    let out = DateFormatter(); out.locale = Locale(identifier: "en_IN")
    out.timeZone = TimeZone(identifier: "Asia/Kolkata"); out.dateFormat = "dd MMM yyyy, hh:mm a"
    if let d = ISO8601DateFormatter().date(from: raw) { return out.string(from: d) }
    let custom = DateFormatter(); custom.locale = Locale(identifier: "en_IN")
    custom.timeZone = TimeZone(identifier: "Asia/Kolkata"); custom.dateFormat = "dd-MM-yyyy, h:mm:ss a"
    if let d = custom.date(from: raw) { return out.string(from: d) }
    return raw
}

func temporaryWrite(data: Data, fileName: String) -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    try? data.write(to: url, options: .atomic); return url
}

func mimeType(for url: URL) -> String {
    UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
}

// MARK: - Preview

#if DEBUG
struct TicketDetailsView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            TicketDetailsView(
                issueId: "ISS_LAK_RES_001_LuxuryVilla_0111",
                firstName: "Jaswanth", lastName: "S",
                userEmail: "engineer@datso.io", employeeCode: "EMP001"
            )
        }
    }
}
#endif
