import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import Speech
import AVFoundation
import Combine

// MARK: - Local Request Model

struct EditInventoryRequest: Codable, Identifiable, Hashable {
    var id: String { request_id }

    let request_id: String
    let item_name: String?
    let status: String?
    let warehouse: String?
    let requested_quantity: Double?
    let project_name: String?
    let item_type: String?
    let property_name: String?
    let p_req_id: String?
    let deli_date: String?
    let created_at: String?

    let total_requested: Double?
    let total_issued: Double?
    let total_returned: Double?
    let total_used: Double?

    init(
        request_id: String,
        item_name: String? = nil,
        status: String? = nil,
        warehouse: String? = nil,
        requested_quantity: Double? = nil,
        project_name: String? = nil,
        item_type: String? = nil,
        property_name: String? = nil,
        p_req_id: String? = nil,
        deli_date: String? = nil,
        created_at: String? = nil,
        total_requested: Double? = nil,
        total_issued: Double? = nil,
        total_returned: Double? = nil,
        total_used: Double? = nil
    ) {
        self.request_id = request_id
        self.item_name = item_name
        self.status = status
        self.warehouse = warehouse
        self.requested_quantity = requested_quantity
        self.project_name = project_name
        self.item_type = item_type
        self.property_name = property_name
        self.p_req_id = p_req_id
        self.deli_date = deli_date
        self.created_at = created_at
        self.total_requested = total_requested
        self.total_issued = total_issued
        self.total_returned = total_returned
        self.total_used = total_used
    }
}

// MARK: - Preview Image Wrapper

struct PreviewImageItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
}

// MARK: - Remarks Models

struct RemarkFile: Decodable, Identifiable, Hashable {
    var id: String { file_url ?? UUID().uuidString }
    let file_url: String?
    let file_type: String?
    let file_name: String?
}

struct Remark: Decodable, Identifiable, Hashable {
    var id: String { remark_id ?? UUID().uuidString }
    let remark_id: String?
    let employee_code: String?
    let employee_name: String?
    let remark: String?
    let created_at: String
    let files: [RemarkFile]?
}

typealias RemarksEnvelope = [Remark]

// MARK: - Picked File

struct PickedFile: Identifiable, Hashable {
    var id: String { url.absoluteString }
    let url: URL
    let name: String
    let mime: String
    let isImage: Bool
}

// MARK: - Speech To Text

@MainActor
final class SpeechToTextManager: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var transcript = ""
    @Published var voiceError: String? = nil
    @Published var permissionGranted = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-IN"))

    func requestPermissions() async -> Bool {
        let speechAuth: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }

        let micGranted: Bool = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }

        let granted = (speechAuth == .authorized) && micGranted
        permissionGranted = granted

        if !granted {
            voiceError = "Microphone or speech recognition permission was denied."
        } else {
            voiceError = nil
        }

        return granted
    }

    func startListening(onText: @escaping (String) -> Void) async {
        voiceError = nil

        if isListening {
            stopListening()
            return
        }

        let granted = await requestPermissions()
        guard granted else { return }

        stopListening()

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            voiceError = "Speech recognition is not available right now."
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            guard let recognitionRequest = recognitionRequest else {
                voiceError = "Unable to create speech request."
                return
            }

            recognitionRequest.shouldReportPartialResults = true

            let inputNode = audioEngine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)

            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true

            recognitionTask = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
                guard let self else { return }

                if let result = result {
                    let text = result.bestTranscription.formattedString
                    self.transcript = text
                    onText(text)

                    if result.isFinal {
                        self.stopListening()
                    }
                }

                if let error = error {
                    self.voiceError = error.localizedDescription
                    self.stopListening()
                }
            }
        } catch {
            voiceError = error.localizedDescription
            stopListening()
        }
    }

    func stopListening() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }

        recognitionRequest?.endAudio()
        recognitionTask?.cancel()

        recognitionRequest = nil
        recognitionTask = nil
        isListening = false

        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // ignore
        }
    }

    deinit {
        // Hop onto the main actor before calling a main-actor isolated method.
        Task { @MainActor [weak self] in
            self?.stopListening()
        }
    }
}

// MARK: - Service

enum EditInventoryService {
    static let base = URL(string: "https://test.datso.io")!

    static func fetchRemarks(for requestId: String) async throws -> [Remark] {
        let url = URL(string: "/inventory-requests/\(requestId)/remarks", relativeTo: base)!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return (try? JSONDecoder().decode(RemarksEnvelope.self, from: data)) ?? []
    }

    struct UpdateBody: Encodable {
        let status: String
        let item_name: String
        let requested_quantity: Double
        let warehouse: String
    }

    static func update(requestId: String, body: UpdateBody) async throws {
        let url = URL(string: "/update-request/\(requestId)", relativeTo: base)!
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)

        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.cannotDecodeRawData)
        }
    }

    static func delete(requestId: String) async throws {
        let url = URL(string: "/delete-request/\(requestId)", relativeTo: base)!
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw NSError(
                domain: "Delete",
                code: status,
                userInfo: [NSLocalizedDescriptionKey: msg ?? "Delete failed"]
            )
        }
    }

    static func addRemark(
        requestId: String,
        employeeCode: String,
        remark: String,
        files: [PickedFile]
    ) async throws {
        let url = URL(string: "/inventory-requests/\(requestId)/add-remark", relativeTo: base)!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"

        let boundary = "Boundary-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()

        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField("employee_code", employeeCode)
        appendField("remark", remark)

        for file in files {
            guard let fileData = try? Data(contentsOf: file.url) else { continue }
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"files\"; filename=\"\(file.name)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(file.mime)\r\n\r\n".data(using: .utf8)!)
            body.append(fileData)
            body.append("\r\n".data(using: .utf8)!)
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        let (_, resp) = try await URLSession.shared.upload(for: req, from: body)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.cannotParseResponse)
        }
    }
}

// MARK: - Main View

struct EditDeleteInventoryView: View {
    let employeeCode: String
    let request: EditInventoryRequest

    var onBack: (() -> Void)? = nil
    var onGoHome: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @StateObject private var speechManager = SpeechToTextManager()

    @State private var isEditing = false
    @State private var itemName: String
    @State private var quantityText: String
    @State private var status: String
    @State private var warehouse: String

    @State private var dialogMessage = ""
    @State private var showSuccessDialog = false

    @State private var remarks: [Remark] = []
    @State private var newRemark = ""
    @State private var isSendingRemark = false

    @State private var detailsOpen = true

    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var files: [PickedFile] = []
    @State private var showFileImporter = false
    @State private var previewImageItem: PreviewImageItem? = nil

    @State private var isLoadingRemarks = false

    init(
        employeeCode: String,
        request: EditInventoryRequest,
        onBack: (() -> Void)? = nil,
        onGoHome: (() -> Void)? = nil
    ) {
        self.employeeCode = employeeCode
        self.request = request
        self.onBack = onBack
        self.onGoHome = onGoHome

        _itemName = State(initialValue: request.item_name ?? "")
        _quantityText = State(initialValue: request.requested_quantity.map { String($0) } ?? "")
        _status = State(initialValue: request.status ?? "")
        _warehouse = State(initialValue: request.warehouse ?? "Unknown Warehouse")
    }

    private var normalizedStatus: String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var canEdit: Bool {
        normalizedStatus == "requested" || normalizedStatus == "updated"
    }

    private var canWithdraw: Bool {
        normalizedStatus == "requested"
    }

    private var isLocked: Bool {
        normalizedStatus == "rejected"
    }

    private var statusTone: BadgeTone {
        switch normalizedStatus {
        case "issued": return .success
        case "rejected": return .danger
        case "updated": return .warning
        default: return .info
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView

            if isLocked {
                Text("REJECTED requests cannot be edited. Please raise a new request.")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color.editHex("#991B1B"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.editHex("#FEF2F2"))
            }

            toolbarView

            ScrollView {
                VStack(spacing: 14) {
                    formCard
                    if !isEditing {
                        remarksCard
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Color.editHex("#F5F7FB"))

            if isEditing {
                bottomActionBar
            }
        }
        .background(Color.editHex("#F5F7FB").ignoresSafeArea())
        .task {
            await loadRemarks()
        }
        .onDisappear {
            Task { @MainActor in
                speechManager.stopListening()
            }
        }
        .onChange(of: pickedPhotoItems) { _ in
            Task { await importPickedPhotos() }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handleImportedFiles(result)
        }
        .alert("Success", isPresented: $showSuccessDialog) {
            Button("OK") {
                if dialogMessage.localizedCaseInsensitiveContains("successfully") {
                    handleBack()
                }
            }
        } message: {
            Text(dialogMessage)
        }
        .sheet(item: $previewImageItem) { item in
            InventoryImagePreviewSheet(imageURL: item.url)
        }
        .navigationTitle("")
        .navigationBarBackButtonHidden(true)
    }

    // MARK: - Header

    private var headerView: some View {
        HStack {
            Button {
                handleBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Text("Edit / Delete Inventory")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Color.editHex("#222222"))

            Spacer()

            Button {
                if let onGoHome {
                    onGoHome()
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "house.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white)
        .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
    }

    private var toolbarView: some View {
        HStack {
            Spacer()

            Button {
                if !canEdit {
                    dialogMessage = "Edit is allowed only when status is \"requested\"."
                    showSuccessDialog = true
                    return
                }
                withAnimation(.easeInOut) {
                    isEditing.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "pencil")
                    Text(isEditing ? "Editing…" : "Edit")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(canEdit ? Color.editHex("#2563EB") : Color.editHex("#9CA3AF"))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(canEdit ? Color.editHex("#EFF6FF") : Color.editHex("#F3F4F6"))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .background(Color.editHex("#F5F7FB"))
    }

    // MARK: - Cards

    private var formCard: some View {
        VStack(spacing: 12) {
            LabeledField(title: "Item Name", text: $itemName, editable: false)
            LabeledField(
                title: "Requested Quantity",
                text: $quantityText,
                editable: isEditing,
                keyboard: .decimalPad
            )

            detailSection
        }
        .inventoryCard()
    }

    private var detailSection: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut) {
                    detailsOpen.toggle()
                }
            } label: {
                HStack {
                    Text("\(itemName) Details")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color.editHex("#222222"))

                    Spacer()

                    HStack(spacing: 8) {
                        InventoryBadge(label: normalizedStatus.uppercased(), tone: statusTone)
                        Image(systemName: detailsOpen ? "chevron.up" : "chevron.down")
                            .foregroundColor(Color.editHex("#5A5F6A"))
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.bottom, 10)

            if detailsOpen {
                VStack(spacing: 0) {
                    DetailRow(k: "Request ID", v: request.request_id, mono: true)
                    DetailRow(k: "Warehouse", v: warehouse)
                    DetailRow(k: "Delivery By", v: fmtDateDMY(request.deli_date))
                    DetailRow(k: "Created At", v: fmtDateDMY(request.created_at))
                    DetailRow(k: "Item Type", v: (request.item_type ?? "").uppercased())
                    DetailRow(k: "Total Requested", v: safeNum(request.total_requested, fallback: "0"))
                    DetailRow(k: "Total Issued", v: safeNum(request.total_issued, fallback: "0"))
                    DetailRow(k: "Total Returned", v: safeNum(request.total_returned, fallback: "0"))
                    DetailRow(k: "Total Used", v: safeNum(request.total_used, fallback: "0"))
                }
            }
        }
        .padding(12)
        .background(Color.editHex("#FBFDFF"))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.editHex("#E5E7EB"), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var remarksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Remarks")
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                if isLoadingRemarks {
                    ProgressView()
                        .scaleEffect(0.8)
                }
            }

            if remarks.isEmpty && !isLoadingRemarks {
                Text("No remarks yet.")
                    .foregroundColor(.secondary)
                    .font(.system(size: 13))
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(remarks) { remark in
                            RemarkBubbleSwift(
                                remark: remark,
                                currentEmployee: employeeCode
                            ) { url in
                                previewImageItem = PreviewImageItem(url: url)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 280)
            }

            composeRow

            if !files.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(files) { file in
                            ZStack(alignment: .topTrailing) {
                                if file.isImage {
                                    Button {
                                        previewImageItem = PreviewImageItem(url: file.url)
                                    } label: {
                                        AsyncImage(url: file.url) { image in
                                            image
                                                .resizable()
                                                .scaledToFill()
                                        } placeholder: {
                                            Color.gray.opacity(0.15)
                                        }
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    VStack {
                                        Image(systemName: "doc")
                                            .font(.system(size: 18))
                                        Text(String(file.name.prefix(18)))
                                            .font(.system(size: 10))
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                    }
                                    .frame(width: 64, height: 64)
                                    .background(Color.editHex("#EEEEEE"))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }

                                Button {
                                    files.removeAll { $0.id == file.id }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(5)
                                        .background(Color.red)
                                        .clipShape(Circle())
                                }
                                .offset(x: 6, y: -6)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .padding(.top, 4)
            }
        }
        .inventoryCard()
    }

    private var composeRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                TextField("Type your remark...", text: $newRemark, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22)
                            .stroke(Color.editHex("#E5E7EB"), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 22))

                PhotosPicker(selection: $pickedPhotoItems, matching: .images) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(Color.editHex("#2563EB"))
                        .padding(8)
                }


                Button {
                    toggleListening()
                } label: {
                    Image(systemName: speechManager.isListening ? "mic.fill" : "mic")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(speechManager.isListening ? Color.editHex("#EF4444") : Color.editHex("#2563EB"))
                        .padding(10)
                        .background(
                            Circle()
                                .fill(speechManager.isListening ? Color.editHex("#FEF2F2") : Color.clear)
                        )
                }

                Button {
                    Task { await sendRemark() }
                } label: {
                    Image(systemName: "paperplane.fill")
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.editHex("#2563EB"))
                        .clipShape(Capsule())
                }
                .disabled(isSendingRemark || (newRemark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty))
            }

            if speechManager.isListening {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.editHex("#EF4444"))
                        .frame(width: 8, height: 8)

                    Text("Listening…")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color.editHex("#B42318"))

                    Button {
                        Task { @MainActor in
                            speechManager.stopListening()
                        }
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .foregroundColor(Color.editHex("#EF4444"))
                            .font(.system(size: 18))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.editHex("#FFF1F1"))
                .overlay(
                    RoundedRectangle(cornerRadius: 999)
                        .stroke(Color.editHex("#FFD0D0"), lineWidth: 1)
                )
                .clipShape(Capsule())
            }

            if let voiceError = speechManager.voiceError, !voiceError.isEmpty {
                Text(voiceError)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color.editHex("#B91C1C"))
            }
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            Button {
                Task { await onSave() }
            } label: {
                HStack {
                    Image(systemName: "square.and.arrow.down")
                    Text("Save")
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.editHex("#2563EB"))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if canWithdraw {
                Button {
                    Task { await onDelete() }
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text("Withdraw")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.editHex("#EF4444"))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(12)
        .background(Color.white)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.black.opacity(0.08))
                .frame(height: 1)
        }
    }

    // MARK: - Actions

    private func handleBack() {
        if let onBack {
            onBack()
        } else {
            dismiss()
        }
    }

    private func toggleListening() {
        Task {
            if speechManager.isListening {
                await MainActor.run {
                    speechManager.stopListening()
                }
            } else {
                await speechManager.startListening { recognizedText in
                    let cleaned = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { return }
                    newRemark = cleaned
                }
            }
        }
    }

    private func stopListeningIfNeeded() {
        if speechManager.isListening {
            Task { @MainActor in
                speechManager.stopListening()
            }
        }
    }

    private func loadRemarks() async {
        isLoadingRemarks = true
        defer { isLoadingRemarks = false }

        do {
            remarks = try await EditInventoryService.fetchRemarks(for: request.request_id)
        } catch {
            remarks = []
        }
    }

    private func onSave() async {
        guard canEdit else {
            dialogMessage = "Edit is allowed only when status is \"requested\"."
            showSuccessDialog = true
            return
        }

        guard let qty = Double(quantityText) else {
            dialogMessage = "Please enter a valid quantity."
            showSuccessDialog = true
            return
        }

        do {
            let body = EditInventoryService.UpdateBody(
                status: status,
                item_name: itemName,
                requested_quantity: qty,
                warehouse: warehouse
            )
            try await EditInventoryService.update(requestId: request.request_id, body: body)
            dialogMessage = "Inventory request updated successfully!"
            showSuccessDialog = true
            isEditing = false
        } catch {
            dialogMessage = "Failed to update item. Please try again."
            showSuccessDialog = true
        }
    }

    private func onDelete() async {
        guard canWithdraw else {
            dialogMessage = "Only \"requested\" items can be withdrawn."
            showSuccessDialog = true
            return
        }

        do {
            try await EditInventoryService.delete(requestId: request.request_id)
            dialogMessage = "Inventory request deleted successfully!"
            showSuccessDialog = true
        } catch {
            dialogMessage = (error as NSError).localizedDescription
            showSuccessDialog = true
        }
    }

    private func sendRemark() async {
        guard !isSendingRemark else { return }

        stopListeningIfNeeded()

        let msg = newRemark.trimmingCharacters(in: .whitespacesAndNewlines)
        if msg.isEmpty && files.isEmpty { return }

        isSendingRemark = true
        defer { isSendingRemark = false }

        do {
            try await EditInventoryService.addRemark(
                requestId: request.request_id,
                employeeCode: employeeCode,
                remark: msg,
                files: files
            )
            newRemark = ""
            files = []
            speechManager.transcript = ""
            await loadRemarks()
        } catch {
            dialogMessage = "Failed to post remark."
            showSuccessDialog = true
        }
    }

    private func importPickedPhotos() async {
        var newFiles: [PickedFile] = []

        for item in pickedPhotoItems {
            if let data = try? await item.loadTransferable(type: Data.self) {
                let filename = "image_\(UUID().uuidString).jpg"
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
                try? data.write(to: tmp)

                newFiles.append(
                    PickedFile(
                        url: tmp,
                        name: filename,
                        mime: "image/jpeg",
                        isImage: true
                    )
                )
            }
        }

        files.append(contentsOf: newFiles)
        pickedPhotoItems = []
    }

    private func handleImportedFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var imported: [PickedFile] = []

            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }

                let ext = url.pathExtension.lowercased()
                let isImage = ["jpg", "jpeg", "png", "gif", "webp", "heic"].contains(ext)
                let mime = mimeType(for: ext)

                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)_\(url.lastPathComponent)")
                do {
                    let data = try Data(contentsOf: url)
                    try data.write(to: tmp)
                    imported.append(
                        PickedFile(
                            url: tmp,
                            name: url.lastPathComponent,
                            mime: mime,
                            isImage: isImage
                        )
                    )
                } catch {
                    continue
                }
            }

            files.append(contentsOf: imported)

        case .failure:
            break
        }
    }

    // MARK: - Helpers

    private func fmtDateDMY(_ value: String?) -> String {
        guard let value, value.count >= 10 else { return "" }
        let yyyy = value.prefix(4)
        let mm = value.dropFirst(5).prefix(2)
        let dd = value.dropFirst(8).prefix(2)
        return "\(dd)/\(mm)/\(yyyy)"
    }

    private func safeNum(_ v: Double?, fallback: String = "") -> String {
        guard let v else { return fallback }
        if floor(v) == v { return String(Int(v)) }
        return String(v)
    }

    private func mimeType(for ext: String) -> String {
        switch ext {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "pdf": return "application/pdf"
        case "doc": return "application/msword"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "xls": return "application/vnd.ms-excel"
        case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - UI Bits

private enum BadgeTone {
    case info, success, danger, warning
}

private struct InventoryBadge: View {
    let label: String
    let tone: BadgeTone

    var body: some View {
        let colors: (bg: Color, fg: Color) = {
            switch tone {
            case .info:
                return (Color.editHex("#EEF2FF"), Color.editHex("#2563EB"))
            case .success:
                return (Color.editHex("#ECFDF5"), Color.editHex("#16A34A"))
            case .danger:
                return (Color.editHex("#FEF2F2"), Color.editHex("#EF4444"))
            case .warning:
                return (Color.editHex("#FFFBEB"), Color.editHex("#F59E0B"))
            }
        }()

        return Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(colors.fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(colors.bg)
            .clipShape(Capsule())
    }
}

private struct LabeledField: View {
    let title: String
    @Binding var text: String
    let editable: Bool

    enum KBType { case `default`, decimalPad }
    var keyboard: KBType = .default

    private var binding: Binding<String> { $text }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color.editHex("#5A5F6A"))

            TextField("", text: binding)
                .disabled(!editable)
                .keyboardType(keyboard == .decimalPad ? .decimalPad : .default)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(editable ? Color.white : Color.editHex("#F3F4F6"))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.editHex("#E5E7EB"), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .foregroundColor(Color.editHex("#222222"))
                .font(.system(size: 13))
        }
    }
}

private struct DetailRow: View {
    let k: String
    let v: String
    var mono: Bool = false

    var body: some View {
        HStack(alignment: .center) {
            Text(k)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color.editHex("#5A5F6A"))
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(v.isEmpty ? "-" : v)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color.editHex("#222222"))
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.editHex("#EEF2F7"))
                .frame(height: 1)
        }
    }
}

private struct RemarkBubbleSwift: View {
    let remark: Remark
    let currentEmployee: String
    let onOpenImage: (URL) -> Void

    private var mine: Bool {
        (remark.employee_code ?? "") == currentEmployee
    }

    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            HStack {
                if mine { Spacer(minLength: 30) }

                VStack(alignment: .leading, spacing: 6) {
                    Text(remark.employee_name ?? "Unknown")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(colorForName(remark.employee_name ?? "Unknown"))

                    if let txt = remark.remark, !txt.isEmpty {
                        Text(txt)
                            .font(.system(size: 12))
                            .foregroundColor(.primary)
                    }

                    if let files = remark.files, !files.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(files) { file in
                                if let urlStr = file.file_url, let url = URL(string: urlStr) {
                                    let isImage = (file.file_type ?? "").hasPrefix("image/")
                                    if isImage {
                                        Button {
                                            onOpenImage(url)
                                        } label: {
                                            AsyncImage(url: url) { image in
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            } placeholder: {
                                                Color.gray.opacity(0.15)
                                            }
                                            .frame(width: 84, height: 84)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        Link(destination: url) {
                                            Text(file.file_name ?? url.lastPathComponent)
                                                .font(.system(size: 11))
                                                .foregroundColor(Color.editHex("#2563EB"))
                                                .underline()
                                                .lineLimit(2)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
                .background(mine ? Color.editHex("#E8F1FF") : Color.editHex("#F3F4F6"))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.editHex("#E5E7EB"), lineWidth: 1)
                )

                if !mine { Spacer(minLength: 30) }
            }

            Text(formatDate(remark.created_at))
                .font(.system(size: 10))
                .foregroundColor(Color.editHex("#9CA3AF"))
        }
    }

    private func colorForName(_ name: String) -> Color {
        let colors: [Color] = [
            Color.editHex("#D32F2F"),
            Color.editHex("#1976D2"),
            Color.editHex("#388E3C"),
            Color.editHex("#F57C00"),
            Color.editHex("#7B1FA2"),
            Color.editHex("#0097A7"),
            Color.editHex("#FBC02D"),
            Color.editHex("#5D4037"),
            Color.editHex("#0288D1"),
            Color.editHex("#C2185B")
        ]

        let hash = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return colors[hash % colors.count]
    }

    private func formatDate(_ input: String) -> String {
        if let d = ISO8601DateFormatter().date(from: input) {
            return d.formatted(date: .abbreviated, time: .shortened)
        }
        return input
    }
}

private struct InventoryImagePreviewSheet: View {
    let imageURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                AsyncImage(url: imageURL) { image in
                    image
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoom)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    zoom = max(1, min(value, 4))
                                }
                        )
                } placeholder: {
                    ProgressView()
                        .tint(.white)
                }
                .padding()
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundColor(.white)
                    .padding()
            }
        }
    }
}

// MARK: - Helpers

private extension View {
    func inventoryCard() -> some View {
        self
            .padding(14)
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.editHex("#E5E7EB"), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
    }
}

private extension Color {
    static func editHex(_ hex: String) -> Color {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, ((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }

        return Color(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Preview

#Preview("Requested (editable)") {
    NavigationStack {
        EditDeleteInventoryView(
            employeeCode: "EMP_CON_004",
            request: EditInventoryRequest(
                request_id: "REQ_20250301_120000",
                item_name: "Steel Rod 12mm",
                status: "requested",
                warehouse: "Central WH",
                requested_quantity: 10,
                project_name: "Lakecitys",
                item_type: "general",
                property_name: "Villa 12",
                p_req_id: nil,
                deli_date: "2025-10-25T00:00:00Z",
                created_at: "2025-02-28T08:30:00Z",
                total_requested: 10,
                total_issued: 0,
                total_returned: 0,
                total_used: 0
            )
        )
    }
}

#Preview("Updated (editable)") {
    NavigationStack {
        EditDeleteInventoryView(
            employeeCode: "EMP_CON_004",
            request: EditInventoryRequest(
                request_id: "REQ_20250301_120001",
                item_name: "Cement 50kg",
                status: "updated",
                warehouse: "Yard WH",
                requested_quantity: 25,
                project_name: "Lakecitys",
                item_type: "general",
                property_name: "Villa 35",
                p_req_id: nil,
                deli_date: "2025-11-10T00:00:00Z",
                created_at: "2025-03-01T09:00:00Z",
                total_requested: 25,
                total_issued: 5,
                total_returned: 0,
                total_used: 5
            )
        )
    }
}

#Preview("Rejected (locked)") {
    NavigationStack {
        EditDeleteInventoryView(
            employeeCode: "EMP_CON_004",
            request: EditInventoryRequest(
                request_id: "REQ_20250301_120002",
                item_name: "Bricks",
                status: "rejected",
                warehouse: "Block A WH",
                requested_quantity: 1000,
                project_name: "Lakecitys",
                item_type: "general",
                property_name: "Villa 42",
                p_req_id: nil,
                deli_date: "2025-12-01T00:00:00Z",
                created_at: "2025-03-02T10:15:00Z",
                total_requested: 1000,
                total_issued: 0,
                total_returned: 0,
                total_used: 0
            )
        )
    }
}
