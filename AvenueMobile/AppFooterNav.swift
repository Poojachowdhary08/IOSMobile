import SwiftUI

// MARK: - Model

struct AppFooterNavItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let iconName: String?
}

// MARK: - Colors Config
// NOTE: Removed Hashable — Color is not Hashable in all SwiftUI versions
// and structs containing closures cannot safely conform to Hashable.

struct AppFooterNavColors {
    let border: Color
    let accent: Color
    let accentSoft: Color
    let muted: Color
    let disabledText: Color
}

// MARK: - View

struct AppFooterNav: View {
    let items: [AppFooterNavItem]
    let selectedSection: Int
    let online: Bool
    let isDisabledOffline: (Int) -> Bool
    let onSelect: (AppFooterNavItem) -> Void
    let colors: AppFooterNavColors

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                footerButton(for: item)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(Color.white)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(red: 234/255, green: 234/255, blue: 234/255))
                .frame(height: 1)
        }
    }

    // Extracted into a separate method to avoid closure-capture issues
    // that can trigger abort() inside SwiftUI's diffing engine.
    @ViewBuilder
    private func footerButton(for item: AppFooterNavItem) -> some View {
        let active   = selectedSection == item.id
        let disabled = item.id != 0 && isDisabledOffline(item.id)

        Button {
            guard !disabled else { return }
            onSelect(item)
        } label: {
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            active
                                ? colors.accentSoft
                                : Color(red: 244/255, green: 247/255, blue: 251/255)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(colors.border, lineWidth: 1)
                        )
                        .frame(width: 38, height: 38)

                    Image(systemName: mapIoniconToSF(item.iconName))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(
                            disabled
                                ? colors.disabledText
                                : (active ? colors.accent : colors.disabledText)
                        )
                }

                Text(item.title)
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundColor(
                        disabled
                            ? colors.disabledText
                            : (active ? colors.accent : colors.muted)
                    )
                    .lineLimit(1)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .opacity(disabled ? 0.5 : 1.0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - Icon Mapping

    private func mapIoniconToSF(_ ionicon: String?) -> String {
        switch ionicon {
        case "arrow-back-outline":   return "arrow.backward"
        case "calendar-outline":     return "calendar"
        case "list-outline":         return "list.bullet"
        case "people-outline":       return "person.2"
        case "document-text-outline":return "doc.text"
        case "construct-outline":    return "hammer"
        case "home-outline":         return "house"
        case "home":                 return "house.fill"
        case "search-outline":       return "magnifyingglass"
        case "settings-outline":     return "gearshape"
        default:                     return "circle"
        }
    }
}
