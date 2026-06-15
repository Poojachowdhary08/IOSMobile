import SwiftUI
import MapKit
import CoreLocation
import Combine
#if os(iOS)
import UIKit
#endif

// MARK: - Models

struct PropertyDetails: Decodable {
    let propertyid: String?
    let location: String?
    let owner: String?
    let ownerType: String?
    let dimensions: String?
    let remarks: String?
    let constructionphases: String?
    let subtype: String?
    let type: String?
}

struct PropertyEnvelope: Decodable {
    let property: PropertyDetails?
}

// MARK: - ViewModel

@MainActor
final class PropertyDetailsVM: ObservableObject {
    @Published var details: PropertyDetails?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var coordinate: CLLocationCoordinate2D?
    
    let propertyId: String
    let providedLocation: String?
    
    init(propertyId: String, providedLocation: String?) {
        self.propertyId = propertyId
        self.providedLocation = providedLocation
    }
    
    func onAppear() {
        Task {
            await loadProperty()
            await geocodeIfNeeded()
        }
    }
    
    private func loadProperty() async {
        isLoading = true; defer { isLoading = false }
        do {
            let url = URL(string: "https://prod.datso.io/properties/\(propertyId)")!
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let env = try JSONDecoder().decode(PropertyEnvelope.self, from: data)
            self.details = env.property
        } catch {
            self.errorMessage = "Failed to load property details."
        }
    }
    
    private func geocodeIfNeeded() async {
        // Prefer explicit location passed from parent; otherwise try backend field
        let query = providedLocation ?? details?.location
        guard let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        let geocoder = CLGeocoder()
        do {
            let placemarks = try await geocoder.geocodeAddressString(query)
            if let loc = placemarks.first?.location {
                self.coordinate = loc.coordinate
            }
        } catch {
            // Gracefully ignore geocode errors; UI shows fallback
        }
    }
    
    func openDirections() {
        let coord = coordinate ?? CLLocationCoordinate2D(latitude: 16.4634167, longitude: 80.7547222)
        let placemark = MKPlacemark(coordinate: coord)
        let item = MKMapItem(placemark: placemark)
        item.name = details?.propertyid ?? "Destination"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

// MARK: - View

struct PropertyDetailsView: View {
    let propertyId: String
    let propertyLocation: String? // from hub
    
    @StateObject private var vm: PropertyDetailsVM
    
    init(propertyId: String, propertyLocation: String?) {
        self.propertyId = propertyId
        self.propertyLocation = propertyLocation
        _vm = StateObject(wrappedValue: PropertyDetailsVM(propertyId: propertyId, providedLocation: propertyLocation))
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                // Details Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Property Details")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundColor(.primary)
                    
                    DetailRow(icon: "doc.text", label: "Property Name", value: vm.details?.propertyid ?? "–")
                    DetailRow(icon: "square.stack.3d.down.right", label: "Sub Type", value: vm.details?.subtype ?? "–")
                    DetailRow(icon: "tag", label: "Property Type", value: vm.details?.type ?? "–")
                    DetailRow(icon: "wrench.and.screwdriver", label: "Phases", value: vm.details?.constructionphases ?? "–")
                    DetailRow(icon: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", label: "Dimensions", value: vm.details?.dimensions ?? "–")
                }
                .cardStyle()
                
                // Map Card
                VStack(alignment: .leading, spacing: 10) {
                    if let coord = vm.coordinate {
                        Map(position: .constant(.region(MKCoordinateRegion(
                            center: coord,
                            span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
                        )))) {
                            Marker(vm.details?.propertyid ?? "Location", coordinate: coord)
                        }
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(systemGray5)
                        )
                        
                        Button(action: vm.openDirections) {
                            HStack {
                                Image(systemName: "location.north.line")
                                Text("Get Directions").fontWeight(.bold)
                            }
                            .foregroundColor(.white)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(Color.blue)
                            .cornerRadius(12)
                        }
                    } else {
                        Text("📍 Unable to locate address\(propertyLocation.map { ": \"\($0)\"" } ?? "")")
                            .foregroundColor(.red)
                            .font(.callout)
                            .padding(.vertical, 8)
                    }
                }
                .cardStyle()
            }
            .padding(14)
        }
        // Keep background without ignoring safe area so it doesn’t peek under the nav bar.
        .background(groupedBackground)
        // Force inline title to remove large-title extra top inset.
        .onAppear { vm.onAppear() }
        .overlay {
            if vm.isLoading {
                ZStack {
                    Color.black.opacity(0.15).ignoresSafeArea()
                    ProgressView("Loading property details…")
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.15), radius: 20, x: 0, y: 10)
                }
            }
        }
    }
    
    // Cross-platform colors
    private var groupedBackground: Color {
        #if os(iOS)
        Color(UIColor.systemGroupedBackground)
        #else
        Color.gray.opacity(0.08)
        #endif
    }
    private var systemGray5: Color {
        #if os(iOS)
        Color(UIColor.systemGray5)
        #else
        Color.gray.opacity(0.3)
        #endif
    }
}

// MARK: - Bits

private extension View {
    func cardStyle() -> some View {
        self
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        {
                            #if os(iOS)
                            Color(UIColor.systemGray5)
                            #else
                            Color.gray.opacity(0.3)
                            #endif
                        }()
                    )
            )
            .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
    }
}

private struct DetailRow: View {
    let icon: String
    let label: String
    let value: String
    
    var body: some View {
        HStack(alignment: .center) {
            HStack(spacing: 10) {
                #if os(iOS)
                Image(systemName: icon).foregroundColor(Color(UIColor.systemGray))
                #else
                Image(systemName: icon).foregroundColor(Color.gray)
                #endif
                Text(label).font(.system(size: 15, weight: .semibold))
            }
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            #if os(iOS)
            Rectangle().fill(Color(UIColor.systemGray5)).frame(height: 1)
            #else
            Rectangle().fill(Color.gray.opacity(0.3)).frame(height: 1)
            #endif
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        PropertyDetailsView(propertyId: "PROP_001", propertyLocation: "Vijayawada, Andhra Pradesh")
            .navigationTitle("Preview")
    }
}
