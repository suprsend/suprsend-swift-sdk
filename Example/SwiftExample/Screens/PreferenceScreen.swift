import SwiftUI
import SuprSend
import Combine

@MainActor
final class PreferenceViewModel: ObservableObject {
    @Published var preferenceData: SuprSend.PreferenceData?
    @Published var loading: Bool = true

    private let tenant: String? = nil
    private let tags: PreferenceTags? = .dictionary(["exists": true])
    private var listeners: [SuprSend.Emitter.Listener] = []

    deinit {
        listeners.forEach { SuprSend.shared.emitter.off($0) }
    }

    func load() {
        Task { @MainActor in
            loading = true
            let response = await SuprSend.shared.user.preferences.getPreferences(
                args: .init(tenantId: tenant, locale: "fr")
            )
            if let body = response.body {
                preferenceData = body
            } else if let message = response.error?.message {
                print("[Preferences] load error: \(message)")
            }
            loading = false
            subscribe()
        }
    }

    private func subscribe() {
        listeners.forEach { SuprSend.shared.emitter.off($0) }
        listeners = [
            SuprSend.shared.emitter.on(.preferencesUpdated) { [weak self] resp in
                Task { @MainActor in
                    if let body = resp?.body {
                        self?.preferenceData = body
                    }
                }
            },
            SuprSend.shared.emitter.on(.preferencesError) { resp in
                print("[Preferences] update error: \(resp?.error?.message ?? "unknown")")
            },
        ]
    }

    func updateCategory(_ category: SuprSend.Category, optIn: Bool) {
        let resp = SuprSend.shared.user.preferences.updateCategoryPreference(
            category: category.category,
            preference: optIn ? .optIn : .optOut,
            args: .init(tenantId: tenant)
        )
        if let body = resp.body { preferenceData = body }
    }

    func updateChannelInCategory(_ channel: SuprSend.CategoryChannel, in category: SuprSend.Category) {
        guard channel.isEditable else { return }
        let next: PreferenceOptions = channel.preference == .optIn ? .optOut : .optIn
        let resp = SuprSend.shared.user.preferences.updateChannelPreferenceInCategory(
            channel: channel.channel,
            preference: next,
            category: category.category,
            args: .init(tenantId: tenant)
        )
        if let body = resp.body { preferenceData = body }
    }

    // Not debounced like the toggles: the SDK sends it right away, merges the server's reply into the local
    // data and fires `.preferencesUpdated`, which refreshes the screen.
    func updateDigestSchedule(_ schedule: SuprSend.CategoryDigestSchedule, in category: SuprSend.Category) {
        Task { @MainActor in
            let response = await SuprSend.shared.user.preferences.updateDigestScheduleInCategory(
                category: category.category,
                digestSchedule: .init(id: schedule.id),
                args: .init(tenantId: tenant)
            )
            ToastCenter.shared.show(
                response.status == .success
                    ? "Digest set to \(schedule.label)"
                    : response.error?.message ?? "Couldn't update the digest schedule")
        }
    }

    func updateOverallChannel(_ channel: SuprSend.ChannelPreference, restricted: Bool) {
        let resp = SuprSend.shared.user.preferences.updateOverallChannelPreference(
            channel: channel.channel,
            preference: restricted ? .required : .all
        )
        if let body = resp.body { preferenceData = body }
    }
}

struct PreferenceScreen: View {
    @StateObject private var viewModel = PreferenceViewModel()

    var body: some View {
        Group {
            if viewModel.loading {
                VStack { ProgressView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let data = viewModel.preferenceData {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notification Preferences")
                            .font(.system(size: 20, weight: .bold))
                            .padding(.bottom, 16)

                        if let sections = data.sections {
                            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                                SectionView(section: section, viewModel: viewModel)
                            }
                        }

                        ChannelLevelPreferencesView(data: data, viewModel: viewModel)
                    }
                    .padding(16)
                }
            } else {
                Text("Failed to load preferences.")
                    .foregroundColor(.secondary)
            }
        }
        .onAppear { viewModel.load() }
    }
}

private struct SectionView: View {
    let section: SuprSend.Section
    @ObservedObject var viewModel: PreferenceViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let name = section.name {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))
                    if let desc = section.description {
                        Text(desc)
                            .font(.system(size: 13))
                            .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.98, green: 0.98, blue: 0.98))
                .cornerRadius(6)
                .padding(.bottom, 12)
            }

            if let subcategories = section.subcategories {
                ForEach(Array(subcategories.enumerated()), id: \.offset) { _, subcategory in
                    SubcategoryRow(subcategory: subcategory, viewModel: viewModel)
                }
            }
        }
        .padding(.bottom, 24)
    }
}

private struct SubcategoryRow: View {
    @ObservedObject var viewModel: PreferenceViewModel
    let subcategory: SuprSend.Category

    init(subcategory: SuprSend.Category, viewModel: PreferenceViewModel) {
        self.subcategory = subcategory
        self.viewModel = viewModel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(subcategory.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))
                    if let desc = subcategory.description {
                        Text(desc)
                            .font(.system(size: 13))
                            .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
                    }
                }
                .padding(.trailing, 12)
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { subcategory.preference == .optIn },
                        set: { viewModel.updateCategory(subcategory, optIn: $0) }
                    )
                )
                .labelsHidden()
                .disabled(!subcategory.isEditable)
            }

            if let channels = subcategory.channels {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(channels.enumerated()), id: \.offset) { _, channel in
                            ChannelCheckbox(channel: channel) {
                                viewModel.updateChannelInCategory(channel, in: subcategory)
                            }
                        }
                    }
                }
                .padding(.top, 12)
            }

            if let options = subcategory.digestScheduleOptions, !options.isEmpty {
                DigestScheduleView(options: options, inEffect: subcategory.digestSchedule) { option in
                    viewModel.updateDigestSchedule(option, in: subcategory)
                }
                .padding(.top, 12)
            }

            if let properties = subcategory.propertyList, !properties.isEmpty {
                PropertyListView(properties: properties)
                    .padding(.top, 12)
            }
        }
        .padding(.top, 18)
        .padding(.bottom, 12)
        .overlay(Divider(), alignment: .bottom)
    }
}

private struct DigestScheduleView: View {
    let options: [SuprSend.CategoryDigestSchedule]
    let inEffect: SuprSend.CategoryDigestSchedule?
    let onSelect: (SuprSend.CategoryDigestSchedule) -> Void

    // The user's choice, or the category's default schedule until they make one.
    private var selectedID: String? {
        (options.first(where: \.isUserSelected) ?? options.first(where: \.isDefault))?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Digest")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        DigestScheduleChip(label: option.label, selected: option.id == selectedID) {
                            onSelect(option)
                        }
                    }
                }
            }

            if let inEffect {
                Text("In effect: \(inEffect.label) (\(Self.detail(inEffect)))")
                    .font(.system(size: 12))
                    .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
            }
        }
    }

    private static func detail(_ schedule: SuprSend.CategoryDigestSchedule) -> String {
        var parts = [schedule.frequency.rawValue]
        if schedule.interval > 0 { parts.append("every \(schedule.interval)") }
        if let time = schedule.time { parts.append("at \(time.value ?? time.defaultValue)") }
        return parts.joined(separator: ", ")
    }
}

private struct DigestScheduleChip: View {
    let label: String
    let selected: Bool
    let onTap: () -> Void

    private static let accent = Color(red: 0.14, green: 0.39, blue: 0.92)

    var body: some View {
        Button(action: onTap) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(selected ? Self.accent : Color(red: 0.42, green: 0.45, blue: 0.50))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(selected ? Self.accent.opacity(0.12) : Color.clear)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(selected ? Self.accent : Color(red: 0.71, green: 0.71, blue: 0.71), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// Read-only: shows each property's value, or its default until the user sets one.
private struct PropertyListView: View {
    let properties: [SuprSend.CategoryProperties]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Properties")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))

            ForEach(Array(properties.enumerated()), id: \.offset) { _, property in
                Text(Self.line(property))
                    .font(.system(size: 13))
                    .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
            }
        }
    }

    private static func line(_ property: SuprSend.CategoryProperties) -> String {
        let name = property.label.isEmpty ? property.key : property.label
        let value = text(property.value ?? property.defaultValue)
        return "\(name): \(value)\(property.isOverridden ? "" : " (default)")"
    }

    private static func text(_ value: SuprSend.PropertyValue) -> String {
        switch value {
        case .string(let string): return string
        // A whole number is shown without ".0". `Int(exactly:)` is nil for a fraction or a number too large
        // for Int, which is then shown as it is.
        case .number(let number): return Int(exactly: number).map { String($0) } ?? String(number)
        case .list(let items): return items.joined(separator: ", ")
        }
    }
}

private struct ChannelCheckbox: View {
    let channel: SuprSend.CategoryChannel
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Circle()
                    .fill(circleColor)
                    .frame(width: 20, height: 20)
                    .overlay(Circle().stroke(Color(red: 0.63, green: 0.62, blue: 0.62), lineWidth: 0.5))
                Text(channel.channel)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
            }
            .padding(.leading, 4)
            .padding(.trailing, 16)
            .padding(.vertical, 4)
            .overlay(
                RoundedRectangle(cornerRadius: 30)
                    .stroke(Color(red: 0.71, green: 0.71, blue: 0.71), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .opacity(channel.isEditable ? 1 : 0.6)
        .disabled(!channel.isEditable)
    }

    private var circleColor: Color {
        let selected = channel.preference == .optIn
        if selected {
            return channel.isEditable
                ? Color(red: 0.14, green: 0.39, blue: 0.92)
                : Color(red: 0.74, green: 0.81, blue: 0.97)
        }
        return channel.isEditable ? Color(.systemBackground) : Color(red: 0.82, green: 0.81, blue: 0.81)
    }
}

private struct ChannelLevelPreferencesView: View {
    let data: SuprSend.PreferenceData
    @ObservedObject var viewModel: PreferenceViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What notifications to allow for channel?")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.98, green: 0.98, blue: 0.98))
                .cornerRadius(6)

            if let channels = data.channelPreferences {
                ForEach(Array(channels.enumerated()), id: \.offset) { _, channel in
                    ChannelLevelItem(channel: channel, viewModel: viewModel)
                }
            } else {
                Text("No Data").foregroundColor(.secondary)
            }
        }
    }
}

private struct ChannelLevelItem: View {
    let channel: SuprSend.ChannelPreference
    @ObservedObject var viewModel: PreferenceViewModel
    @State private var expanded: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: { expanded.toggle() }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.channel)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))
                    Text(channel.isRestricted ? "Allow required notifications only" : "Allow all notifications")
                        .font(.system(size: 13))
                        .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
                }
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(channel.channel) Preferences")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))
                        .padding(.bottom, 8)
                        .overlay(Divider(), alignment: .bottom)

                    RadioRow(
                        selected: !channel.isRestricted,
                        title: "All",
                        help: "Allow All Notifications, except the ones that I have turned off"
                    ) { viewModel.updateOverallChannel(channel, restricted: false) }

                    RadioRow(
                        selected: channel.isRestricted,
                        title: "Required",
                        help: "Allow only important notifications related to account and security settings"
                    ) { viewModel.updateOverallChannel(channel, restricted: true) }
                }
                .padding(.top, 12)
                .padding(.leading, 8)
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(Color(red: 0.85, green: 0.85, blue: 0.85), lineWidth: 1)
        )
    }
}

private struct RadioRow: View {
    let selected: Bool
    let title: String
    let help: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color(red: 0.63, green: 0.62, blue: 0.62), lineWidth: 1)
                        .frame(width: 18, height: 18)
                    if selected {
                        Circle()
                            .fill(Color(red: 0.14, green: 0.39, blue: 0.92))
                            .frame(width: 10, height: 10)
                    }
                }
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14)).foregroundColor(Color(red: 0.24, green: 0.24, blue: 0.24))
                    Text(help).font(.system(size: 13)).foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
                }
            }
        }
        .buttonStyle(.plain)
    }
}
