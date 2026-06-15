import SwiftUI
import Combine
import Network

// MARK: - Connectivity Monitor

@MainActor
final class ConnectivityMonitor: ObservableObject {
    @Published var isOnline: Bool = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "ConnectivityMonitorQueue")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.isOnline = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}

// MARK: - View

struct MultipleRequestMasterItemView: View {
    @StateObject private var vm: VM
    @StateObject private var connectivity = ConnectivityMonitor()

    @Environment(\.dismiss) private var dismiss

    @State private var showAlert = false
    @State private var alertText = ""

    init(
        employeeCode: String?,
        initialSelected: [Item],
        projectId: String? = nil,
        propertyId: String? = nil,
        propertyName: String = "",
        projectLocation: String = ""
    ) {
        // Break up the heavy expression to help the type checker
        let model = VM(
            employeeCode: employeeCode,
            initialSelected: initialSelected,
            initialProjectId: projectId,
            initialPropertyId: propertyId,
            propertyName: propertyName,
            projectLocation: projectLocation
        )
        _vm = StateObject(wrappedValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if !connectivity.isOnline {
                offlinePill
            }

            ScrollView {
                VStack(spacing: 0) {
                    block {
                        fieldLabel("Project ID")
                        readOnlyBox(vm.projectId ?? "")
                    }

                    block {
                        fieldLabel("Property ID")
                        readOnlyBox(vm.propertyId ?? "")
                    }

                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 0) {
                            fieldLabel("Select Phase")
                            selectorBox(
                                value: vm.selectedPhaseLabel,
                                placeholder: "Select Phase",
                                disabled: vm.phaseOptions.isEmpty || vm.submitting
                            ) {
                                let options: [OptionKV] = vm.phaseOptions.isEmpty
                                ? [OptionKV(key: "none", label: "No in-progress phases")]
                                : vm.phaseOptions
                                ForEach(options) { option in
                                    Button(option.label) {
                                        if option.key == "none" {
                                            vm.selectedScheduleId = nil
                                            vm.selectedPhaseLabel = "No in-progress phases"
                                        } else {
                                            vm.selectedScheduleId = option.key
                                            vm.selectedPhaseLabel = option.label
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            fieldLabel("Type")
                            selectorBox(
                                value: vm.typeLabel,
                                placeholder: "Type",
                                disabled: vm.submitting
                            ) {
                                ForEach(VM.typeOptions) { option in
                                    Button(option.label) {
                                        vm.type = option.key
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 10)

                    if let propertyId = vm.propertyId, !propertyId.isEmpty, vm.phaseOptions.isEmpty {
                        Text("You must have an in-progress phase to request items.")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(Color.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }

                    block {
                        fieldLabel("Approximate Date")

                        #if os(iOS)
                        Button {
                            vm.showDatePicker.toggle()
                        } label: {
                            HStack {
                                Text(vm.formattedHashDate)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                                Spacer()
                                Image(systemName: "calendar")
                                    .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.white)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
                            )
                        }

                        if vm.showDatePicker {
                            let range: ClosedRange<Date> = Date()...Date.distantFuture
                            DatePicker(
                                "",
                                selection: $vm.startDate,
                                in: range,
                                displayedComponents: .date
                            )
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .padding(.top, 8)
                        }
                        #else
                        let range: ClosedRange<Date> = Date()...Date.distantFuture
                        DatePicker(
                            "",
                            selection: $vm.startDate,
                            in: range,
                            displayedComponents: .date
                        )
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        #endif
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("Add Item")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))

                            Spacer()

                            Button {
                                vm.showAddItemSheet = true
                                Task {
                                    await vm.loadMasterItemsForAdd(forceRemote: connectivity.isOnline)
                                }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(Color(red: 37/255, green: 99/255, blue: 235/255))
                                    )
                            }
                            .disabled(vm.submitting)
                        }
                        .padding(.bottom, 10)

                        HStack {
                            Text("Item Name")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Text("Qty")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                                .frame(width: 90, alignment: .center)

                            Color.clear.frame(width: 34, height: 1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color(red: 243/255, green: 244/255, blue: 246/255))
                        )

                        ForEach(Array(vm.items.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 10) {
                                Text(item.item_name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                TextField(
                                    "Qty",
                                    text: Binding(
                                        get: { vm.items[index].requested_quantity },
                                        set: { newValue in
                                            vm.items[index].requested_quantity = VM.cleanDecimalInput(newValue)
                                        }
                                    )
                                )
                                .multilineTextAlignment(.center)
                                .frame(width: 90, height: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(red: 234/255, green: 242/255, blue: 1.0))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color(red: 199/255, green: 219/255, blue: 1.0), lineWidth: 1)
                                )
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif

                                Button {
                                    vm.items.remove(at: index)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(Color.red)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Circle()
                                                .fill(Color.white)
                                        )
                                        .overlay(
                                            Circle()
                                                .stroke(Color(red: 252/255, green: 165/255, blue: 165/255), lineWidth: 1)
                                        )
                                }
                                .disabled(vm.submitting)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 10)
                            .overlay(Divider(), alignment: .bottom)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color(red: 238/255, green: 242/255, blue: 247/255), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 10, x: 0, y: 4)
                    .padding(.top, 14)

                    block {
                        fieldLabel("Description")
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.white)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
                                )

                            TextEditor(text: $vm.remarks)
                                .frame(minHeight: 90)
                                .padding(8)
                                .scrollContentBackground(.hidden)
                                .background(Color.clear)
                                .disabled(vm.submitting)

                            if vm.remarks.isEmpty {
                                Text("Enter description...")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(red: 156/255, green: 163/255, blue: 175/255))
                                    .padding(.top, 16)
                                    .padding(.leading, 14)
                            }
                        }
                        .frame(minHeight: 90)
                    }

                    Button {
                        Task {
                            await vm.handleSubmitRequest(isOnline: connectivity.isOnline) { msg in
                                alertText = msg
                                showAlert = true
                            }
                        }
                    } label: {
                        Text(vm.submitting ? "Submitting…" : "Submit")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(red: 59/255, green: 130/255, blue: 246/255))
                            )
                    }
                    .disabled(!vm.canSubmit || vm.submitting)
                    .opacity((!vm.canSubmit || vm.submitting) ? 0.6 : 1.0)
                    .padding(.top, 18)
                    .padding(.bottom, 22)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 26)
            }

            footerBar
        }
        .background(Color.white)
        .task {
            await vm.initialLoad(isOnline: connectivity.isOnline)
        }
        .onChange(of: connectivity.isOnline) { online in
            Task {
                await vm.handleConnectivityChange(isOnline: online)
            }
        }
        .sheet(isPresented: $vm.showAddItemSheet) {
            addItemSheet
        }
        .sheet(isPresented: $vm.progressVisible) {
            progressSheet
                .presentationDetents([.medium])
                .interactiveDismissDisabled(!vm.submitDone)
        }
        .alert("Inventory Request", isPresented: $showAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(alertText)
        }
        .navigationBarBackButtonHidden(true)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(red: 243/255, green: 244/255, blue: 246/255))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
                    )
            }
            .disabled(vm.submitting)

            Spacer()

            VStack(spacing: 2) {
                Text("Multi Request")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                Text(connectivity.isOnline ? " " : "Offline mode")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
            }

            Spacer()

            Button {
                // hook home navigation from parent if needed
            } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(red: 243/255, green: 244/255, blue: 246/255))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
                    )
            }
            .disabled(vm.submitting)
        }
        .frame(height: 58)
        .padding(.horizontal, 12)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }

    private var offlinePill: some View {
        HStack(spacing: 6) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(red: 146/255, green: 64/255, blue: 14/255))
            Text("Offline")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(red: 146/255, green: 64/255, blue: 14/255))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color(red: 1.0, green: 251/255, blue: 235/255))
        )
        .overlay(
            Capsule()
                .stroke(Color(red: 245/255, green: 158/255, blue: 11/255), lineWidth: 1)
        )
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: Footer

    private let footerItems: [AppFooterNavItem] = [
        .init(id: 0, title: "Back", iconName: "arrow-back-outline"),
        .init(id: 2, title: "Schedules", iconName: "calendar-outline"),
        .init(id: 3, title: "Inventory", iconName: "list-outline"),
        .init(id: 4, title: "Labour", iconName: "people-outline"),
        .init(id: 5, title: "Documents", iconName: "document-text-outline"),
        .init(id: 7, title: "Review", iconName: "construct-outline"),
    ]

    private var footerBar: some View {
        AppFooterNav(
            items: footerItems,
            selectedSection: vm.selectedSection,
            online: connectivity.isOnline,
            isDisabledOffline: { id in
                !connectivity.isOnline && (id == 5 || id == 7)
            },
            onSelect: { item in
                if item.id == 0 {
                    dismiss()
                    return
                }
                vm.selectedSection = item.id
            },
            colors: AppFooterNavColors(
                border: Color(red: 229/255, green: 231/255, blue: 235/255),
                accent: Color(red: 44/255, green: 123/255, blue: 229/255),
                accentSoft: Color(red: 232/255, green: 241/255, blue: 1.0),
                muted: Color(red: 156/255, green: 163/255, blue: 175/255),
                disabledText: Color(red: 154/255, green: 160/255, blue: 166/255)
            )
        )
        .background(Color.white)
    }

    // MARK: Add Item Sheet

    private var addItemSheet: some View {
        NavigationStack {
            VStack(spacing: 8) {
                TextField("Search items...", text: $vm.itemSearch)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 243/255, green: 244/255, blue: 246/255))
                    )
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    #endif

                List {
                    ForEach(vm.filteredAddableItems) { option in
                        let alreadyAdded = vm.items.contains(where: { $0.item_name == option.label })

                        Button {
                            if !alreadyAdded {
                                vm.addItemByName(option.label)
                            }
                        } label: {
                            HStack {
                                Text(option.label)
                                Spacer()
                                if alreadyAdded {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                        .disabled(alreadyAdded || vm.submitting)
                    }
                }
                .listStyle(.plain)
            }
            .padding()
            .navigationTitle("Search Item")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Close") {
                        vm.showAddItemSheet = false
                        vm.itemSearch = ""
                    }
                }
            }
            .task {
                await vm.loadMasterItemsForAdd(forceRemote: connectivity.isOnline)
            }
        }
    }

    // MARK: Progress Sheet

    private var progressSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vm.submitDone ? "Submission Complete" : "Submitting Requests")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))

            if !vm.submitDone {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(vm.currentIndex)/\(vm.totalCount) processed")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Please wait…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 12)
            } else {
                Text("Submitted \(vm.successCount) of \(vm.totalCount) item(s)\(vm.errorCount > 0 ? " — \(vm.errorCount) failed (queued for later)." : ".")")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))
                    .padding(.top, 12)

                HStack {
                    Spacer()
                    Button {
                        vm.progressVisible = false
                        vm.submitDone = false
                    } label: {
                        Text("OK")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color(red: 37/255, green: 99/255, blue: 235/255))
                            )
                    }
                    .padding(.top, 12)
                }
            }

            Spacer()
        }
        .padding(20)
    }

    // MARK: Small UI helpers

    private func block<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
            .padding(.bottom, 8)
    }

    private func readOnlyBox(_ value: String) -> some View {
        HStack {
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 11))
                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
        )
    }

    private func selectorBox<MenuContent: View>(
        value: String,
        placeholder: String,
        disabled: Bool,
        @ViewBuilder menuContent: () -> MenuContent
    ) -> some View {
        ZStack(alignment: .trailing) {
            Menu {
                menuContent()
            } label: {
                HStack {
                    Text(value.isEmpty ? placeholder : value)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
                )
            }
            .disabled(disabled)

            Image(systemName: "chevron.down")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                .padding(.trailing, 12)
        }
        .opacity(disabled ? 0.6 : 1.0)
    }
}

// MARK: - Scoped Types

extension MultipleRequestMasterItemView {
    struct Item: Identifiable, Hashable, Codable {
        var id: Int
        var item_id: String?
        var item_name: String
        var item_type: String
        var quantity: Int
        var minimum_quantity: Int
        var requested_quantity: String
    }

    // add Codable here because we cache them
    struct OptionKV: Identifiable, Hashable, Codable {
        var id: String { key }
        let key: String
        let label: String
    }

    struct TypeOption: Identifiable, Hashable {
        var id: String { key }
        let key: String
        let label: String
    }

    struct OutboxRequest: Identifiable, Codable, Hashable {
        let id: String
        let when: String
        let payload: RequestPayload
    }

    struct RequestPayload: Codable, Hashable {
        let item_name: String
        let requested_quantity: Double
        let project_name: String
        let property_name: String
        let deli_date: String
        let employee_code: String
        let initial_remark: String
        let item_type: String
        let schedule_id: String
    }

    @MainActor
    final class VM: ObservableObject {
        // Incoming
        let employeeCode: String?
        let propertyName: String
        let projectLocation: String

        // IDs
        @Published var projectId: String?
        @Published var propertyId: String?

        // Phase
        @Published var phaseOptions: [OptionKV] = []
        @Published var selectedScheduleId: String? = nil
        @Published var selectedPhaseLabel: String = "Select Phase"

        // Form
        @Published var items: [Item]
        @Published var type: String = "general"
        @Published var startDate: Date = Date()
        @Published var remarks: String = ""
        @Published var showDatePicker: Bool = false

        // Add item sheet
        @Published var showAddItemSheet: Bool = false
        @Published var allMasterItems: [OptionKV] = []
        @Published var itemSearch: String = ""

        // Submit progress
        @Published var progressVisible: Bool = false
        @Published var submitting: Bool = false
        @Published var submitDone: Bool = false
        @Published var currentIndex: Int = 0
        @Published var totalCount: Int = 0
        @Published var successCount: Int = 0
        @Published var errorCount: Int = 0

        // Footer
        @Published var selectedSection: Int = 3

        // constants
        private let base = "https://test.datso.io"
        private let delayMs: UInt64 = 3_000_000_000

        // cache keys
        private let cacheMasterItems = "cache:masteritems:v1"
        private let cachePhasesPrefix = "cache:phases:prop:"
        private let outboxKey = "outbox:inventoryRequests:v1"

        static let typeOptions: [TypeOption] = [
            .init(key: "general", label: "General"),
            .init(key: "avenue_add_on", label: "Avenue Add On"),
            .init(key: "customer_add_on", label: "Customer Add On"),
        ]

        init(
            employeeCode: String?,
            initialSelected: [Item],
            initialProjectId: String?,
            initialPropertyId: String?,
            propertyName: String,
            projectLocation: String
        ) {
            self.employeeCode = employeeCode
            self.items = initialSelected.map {
                var copy = $0
                if copy.requested_quantity.isEmpty { copy.requested_quantity = "" }
                return copy
            }
            self.projectId = initialProjectId
            self.propertyId = initialPropertyId
            self.propertyName = propertyName
            self.projectLocation = projectLocation
        }

        var filteredAddableItems: [OptionKV] {
            if itemSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return allMasterItems
            }
            return allMasterItems.filter {
                $0.label.lowercased().contains(itemSearch.lowercased())
            }
        }

        var typeLabel: String {
            Self.typeOptions.first(where: { $0.key == type })?.label ?? "General"
        }

        var formattedHashDate: String {
            let cal = Calendar.current
            let d = cal.component(.day, from: startDate)
            let m = cal.component(.month, from: startDate)
            let y = cal.component(.year, from: startDate)
            return "#\(String(format: "%02d", d))-\(String(format: "%02d", m)))-\(y)"
        }

        var canSubmit: Bool {
            guard
                let projectId, !projectId.isEmpty,
                let propertyId, !propertyId.isEmpty,
                let selectedScheduleId, !selectedScheduleId.isEmpty,
                !items.isEmpty,
                !submitting
            else { return false }

            return items.allSatisfy { !$0.item_name.isEmpty && (Double($0.requested_quantity) ?? 0) > 0 }
        }

        // MARK: Initial load

        func initialLoad(isOnline: Bool) async {
            await hydrateMasterItems()
            if let propertyId, !propertyId.isEmpty {
                await hydratePhases(for: propertyId)
            }

            if isOnline {
                await flushOutbox()
                await loadMasterItemsForAdd(forceRemote: true)
                if let propertyId, !propertyId.isEmpty {
                    await fetchSchedulePhases(for: propertyId, silent: true)
                }
            }
        }

        func handleConnectivityChange(isOnline: Bool) async {
            if isOnline {
                await flushOutbox()
                await loadMasterItemsForAdd(forceRemote: true)
                if let propertyId, !propertyId.isEmpty {
                    await fetchSchedulePhases(for: propertyId, silent: true)
                }
            }
        }

        // MARK: Caching helpers

        private func saveJSON<T: Codable>(_ value: T, forKey key: String) {
            do {
                let data = try JSONEncoder().encode(value)
                UserDefaults.standard.set(data, forKey: key)
            } catch {
                // silence. because apparently logs are too mainstream.
            }
        }

        private func loadJSON<T: Codable>(_ type: T.Type, forKey key: String, fallback: T) -> T {
            guard let data = UserDefaults.standard.data(forKey: key) else { return fallback }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                return fallback
            }
        }

        // MARK: Offline queue

        func enqueueOutbox(_ payload: RequestPayload) async {
            var box = loadJSON([OutboxRequest].self, forKey: outboxKey, fallback: [])
            let entry = OutboxRequest(
                id: "\(Date().timeIntervalSince1970)_\(Int.random(in: 1000...999999))",
                when: ISO8601DateFormatter().string(from: Date()),
                payload: payload
            )
            box.insert(entry, at: 0)
            if box.count > 300 {
                box = Array(box.prefix(300))
            }
            saveJSON(box, forKey: outboxKey)
        }

        func flushOutbox() async {
            var box = loadJSON([OutboxRequest].self, forKey: outboxKey, fallback: [])
            guard !box.isEmpty else { return }

            var stillPending: [OutboxRequest] = []

            for req in box {
                let ok = await postPayload(req.payload)
                if !ok {
                    stillPending.append(req)
                }
            }

            saveJSON(stillPending, forKey: outboxKey)
        }

        // MARK: Master items cache + fetch

        func hydrateMasterItems() async {
            let cached = loadJSON([OptionKV].self, forKey: cacheMasterItems, fallback: [])
            if !cached.isEmpty {
                allMasterItems = cached
            }
        }

        func loadMasterItemsForAdd(forceRemote: Bool) async {
            if !forceRemote {
                await hydrateMasterItems()
                return
            }

            guard let url = URL(string: "\(base)/get-all-masteritems-new-non-paginated") else { return }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }

                struct Payload: Decodable { let items: [AddableItem]? }
                struct AddableItem: Decodable { let id: Int?; let item_name: String? }

                let decoded = try JSONDecoder().decode(Payload.self, from: data)
                let mapped: [OptionKV] = (decoded.items ?? []).compactMap { item in
                    guard let name = item.item_name, !name.isEmpty else { return nil }
                    return OptionKV(
                        key: String(item.id ?? Int.random(in: 1000...999999)),
                        label: name
                    )
                }

                allMasterItems = mapped
                saveJSON(mapped, forKey: cacheMasterItems)
            } catch {
                await hydrateMasterItems()
            }
        }

        // MARK: Phase cache + fetch

        func hydratePhases(for propertyId: String) async {
            let cacheKey = "\(cachePhasesPrefix)\(propertyId)"
            let cached = loadJSON([OptionKV].self, forKey: cacheKey, fallback: [])
            if !cached.isEmpty {
                phaseOptions = cached
            }
        }

        func fetchSchedulePhases(for propertyId: String, silent: Bool) async {
            guard let url = URL(string: "\(base)/properties/\(propertyId)/schedule") else { return }
            let cacheKey = "\(cachePhasesPrefix)\(propertyId)"

            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }

                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let dataArray = (json?["schedule"] as? [Any]) ?? (try? JSONSerialization.jsonObject(with: data) as? [Any]) ?? []

                let formatted: [OptionKV] = dataArray.compactMap { any in
                    guard let dict = any as? [String: Any] else { return nil }
                    guard Self.isInProgressStrict(dict) else { return nil }

                    let idAny = dict["scheduleid"] ?? dict["schedule_id"] ?? dict["id"]
                    let labelAny = dict["phasename"]

                    guard let idAny, let labelAny else { return nil }
                    return OptionKV(
                        key: String(describing: idAny),
                        label: String(describing: labelAny)
                    )
                }

                phaseOptions = formatted
                saveJSON(formatted, forKey: cacheKey)

                if formatted.isEmpty {
                    selectedScheduleId = nil
                    selectedPhaseLabel = "No in-progress phases"
                } else {
                    if let current = selectedScheduleId, formatted.contains(where: { $0.key == current }) {
                        // keep
                    } else {
                        selectedScheduleId = nil
                    }

                    if formatted.contains(where: { $0.label == selectedPhaseLabel }) {
                        // keep
                    } else {
                        selectedPhaseLabel = "Select Phase"
                    }
                }
            } catch {
                await hydratePhases(for: propertyId)
                if !silent, phaseOptions.isEmpty {
                    selectedScheduleId = nil
                    selectedPhaseLabel = "No in-progress phases"
                }
            }
        }

        static func isInProgressStrict(_ row: [String: Any]) -> Bool {
            let raw =
                row["status"] ??
                row["phase_status"] ??
                row["phaseStatus"] ??
                row["status_name"] ??
                row["statusName"] ??
                ""

            let norm = String(describing: raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "\\s+", with: "_", options: .regularExpression)

            return norm == "in_progress" || norm == "in-progress"
        }

        // MARK: Add / Reset

        func addItemByName(_ label: String) {
            guard !items.contains(where: { $0.item_name == label }) else { return }
            items.append(
                Item(
                    id: Int.random(in: 1000...9999999),
                    item_id: nil,
                    item_name: label,
                    item_type: "general",
                    quantity: 0,
                    minimum_quantity: 0,
                    requested_quantity: ""
                )
            )
        }

        func resetForm() {
            items = items.map { item in
                var copy = item
                copy.requested_quantity = ""
                return copy
            }
            selectedScheduleId = nil
            selectedPhaseLabel = "Select Phase"
            startDate = Date()
            remarks = ""
            type = "general"
        }

        // MARK: Submit

        static func cleanDecimalInput(_ input: String) -> String {
            let filtered = input.replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression)
            let cleaned = filtered.replacingOccurrences(of: "(\\..*)\\.", with: "$1", options: .regularExpression)
            return cleaned
        }

        private var deliveryDate: String {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: startDate)
        }

        private func buildPayload(for item: Item) -> RequestPayload? {
            guard
                let projectId, !projectId.isEmpty,
                let propertyId, !propertyId.isEmpty,
                let selectedScheduleId, !selectedScheduleId.isEmpty,
                let employeeCode, !employeeCode.isEmpty
            else {
                return nil
            }

            return RequestPayload(
                item_name: item.item_name,
                requested_quantity: Double(item.requested_quantity) ?? 0,
                project_name: projectId,
                property_name: propertyId,
                deli_date: deliveryDate,
                employee_code: employeeCode,
                initial_remark: remarks.isEmpty ? "—" : remarks,
                item_type: type.uppercased(),
                schedule_id: selectedScheduleId
            )
        }

        private func postPayload(_ payload: RequestPayload) async -> Bool {
            guard let url = URL(string: "\(base)/request-inventory") else { return false }

            do {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.timeoutInterval = 30
                request.httpBody = try JSONEncoder().encode(payload)

                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { return false }
                guard (200..<300).contains(http.statusCode) else { return false }

                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                if let success = json?["success"] as? Bool, success == false {
                    return false
                }
                return true
            } catch {
                return false
            }
        }

        func handleSubmitRequest(isOnline: Bool, onSummary: @escaping (String) -> Void) async {
            guard let projectId, !projectId.isEmpty,
                  let propertyId, !propertyId.isEmpty else {
                onSummary("Missing Fields. Please ensure Project and Property are selected.")
                return
            }

            guard let selectedScheduleId, !selectedScheduleId.isEmpty else {
                onSummary("Missing Phase. Please select an in-progress Phase.")
                return
            }

            let validItems = items.filter {
                !$0.item_name.isEmpty && (Double($0.requested_quantity) ?? 0) > 0
            }

            guard !validItems.isEmpty else {
                onSummary("No Items. Please add at least one item with quantity > 0.")
                return
            }

            guard let employeeCode, !employeeCode.isEmpty else {
                onSummary("Employee code not found.")
                return
            }

            _ = projectId
            _ = propertyId
            _ = selectedScheduleId
            _ = employeeCode

            if !isOnline {
                var queued = 0
                for item in validItems {
                    if let payload = buildPayload(for: item) {
                        await enqueueOutbox(payload)
                        queued += 1
                    }
                }
                resetForm()
                onSummary("Saved offline. Queued \(queued) request(s). I’ll auto-send them when you’re back online.")
                return
            }

            progressVisible = true
            submitting = true
            submitDone = false
            currentIndex = 0
            totalCount = validItems.count
            successCount = 0
            errorCount = 0

            do {
                for (index, item) in validItems.enumerated() {
                    currentIndex = index + 1

                    guard let payload = buildPayload(for: item) else {
                        errorCount += 1
                        continue
                    }

                    let ok = await postPayload(payload)
                    if ok {
                        successCount += 1
                    } else {
                        await enqueueOutbox(payload)
                        errorCount += 1
                    }

                    if index < validItems.count - 1 {
                        try? await Task.sleep(nanoseconds: delayMs)
                    }
                }

                submitDone = true
                resetForm()
            } catch {
                onSummary("Failed to submit the queue. Requests (if any) were queued for later.")
            }

            submitting = false
        }
    }
}

// MARK: - Preview

#Preview {
    MultipleRequestMasterItemView(
        employeeCode: "EMP_CON_004",
        initialSelected: [
            .init(id: 1, item_id: "A1", item_name: "Cement", item_type: "general", quantity: 0, minimum_quantity: 0, requested_quantity: ""),
            .init(id: 2, item_id: "B2", item_name: "Steel Rod", item_type: "general", quantity: 0, minimum_quantity: 0, requested_quantity: "")
        ],
        projectId: "PRJ_001",
        propertyId: "PROP_001"
    )
}
