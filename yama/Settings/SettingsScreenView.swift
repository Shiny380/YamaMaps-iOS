import SwiftUI
import UIKit

fileprivate enum SettingsScreenLayout {
    static let bottomInsetHeight: CGFloat = 136
    static let toastBottomPadding: CGFloat = 28
    static let buttonSpacing: CGFloat = 8
    static let sectionSpacing: CGFloat = 12
    static let horizontalPadding: CGFloat = 16
    static let verticalPadding: CGFloat = 8
}

@MainActor
struct SettingsScreenView: View {
    let state: SettingsScreenState
    let showsSubscription: Bool
    let subscriptionStatus: String
    let isPro: Bool
    let onOpenSubscription: () -> Void
    let onSubmitFeedback: (String?, String?, String) async throws -> Void
    let onActionDockSideChange: (MapActionDockSide) -> Void
    let onActiveColorPresetChange: (ActiveColorPreset) -> Void
    let onAutomaticActivitySyncChange: (Bool) -> Void
    let onApplyServerBaseURL: (String) throws -> Void
    let onResetServerBaseURL: () -> Void
    let hasOpenRegion: Bool
    let onClearOpenRegion: () -> Void
    let onResetSavedCameras: () -> Void
    let onResetTutorials: () -> Void
    let onSignOut: () async -> Void
    let onDeleteAccount: () async throws -> Void

    @AppStorage(MapUIPreferencesStore.regionNameModeKey) private var regionNameMode: RegionNameDisplayMode = .nativeEnglish
    @AppStorage(MapUIPreferencesStore.regionShowFlagsKey) private var showRegionFlags = true
    @AppStorage(MapUIPreferencesStore.mapLabelDisplayModeKey) private var mapLabelDisplayMode: MapLabelDisplayMode = .nativeEnglish

    @State private var isFeedbackDialogPresented = false
    @State private var isSigningOut = false
    @State private var isDeleteAccountConfirmationPresented = false
    @State private var isDeletingAccount = false
    @State private var accountDeletionError: String?
    @State private var subscriptionManagementError: String?
    @State private var serverBaseURLInput: String
    @State private var serverBaseURLError: String?
    @State private var isServerURLFocused = false
    @State private var toastMessage: String?

    init(
        state: SettingsScreenState,
        showsSubscription: Bool = true,
        subscriptionStatus: String = "Free",
        isPro: Bool = false,
        onOpenSubscription: @escaping () -> Void = {},
        onSubmitFeedback: @escaping (String?, String?, String) async throws -> Void,
        onActionDockSideChange: @escaping (MapActionDockSide) -> Void,
        onActiveColorPresetChange: @escaping (ActiveColorPreset) -> Void,
        onAutomaticActivitySyncChange: @escaping (Bool) -> Void = { _ in },
        onApplyServerBaseURL: @escaping (String) throws -> Void,
        onResetServerBaseURL: @escaping () -> Void,
        hasOpenRegion: Bool,
        onClearOpenRegion: @escaping () -> Void,
        onResetSavedCameras: @escaping () -> Void,
        onResetTutorials: @escaping () -> Void,
        onSignOut: @escaping () async -> Void,
        onDeleteAccount: @escaping () async throws -> Void = {}
    ) {
        self.state = state
        self.showsSubscription = showsSubscription
        self.subscriptionStatus = subscriptionStatus
        self.isPro = isPro
        self.onOpenSubscription = onOpenSubscription
        self.onSubmitFeedback = onSubmitFeedback
        self.onActionDockSideChange = onActionDockSideChange
        self.onActiveColorPresetChange = onActiveColorPresetChange
        self.onAutomaticActivitySyncChange = onAutomaticActivitySyncChange
        self.onApplyServerBaseURL = onApplyServerBaseURL
        self.onResetServerBaseURL = onResetServerBaseURL
        self.hasOpenRegion = hasOpenRegion
        self.onClearOpenRegion = onClearOpenRegion
        self.onResetSavedCameras = onResetSavedCameras
        self.onResetTutorials = onResetTutorials
        self.onSignOut = onSignOut
        self.onDeleteAccount = onDeleteAccount
        _serverBaseURLInput = State(initialValue: state.currentServerBaseURL)
    }

    private var alignsTrailingControlsLeading: Bool {
        state.actionDockSide == .bottomLeft
    }

    var body: some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if showsSubscription {
                        subscriptionSection
                        SettingsRowDivider()
                    }
                    actionDockSection
                    SettingsRowDivider()
                    activeColorSection
                    SettingsRowDivider()
                    mapLabelDisplaySection
                    SettingsRowDivider()
                    regionDisplaySection
                    SettingsRowDivider()
                    automaticActivitySyncSection
                    SettingsRowDivider()
                    tutorialsSection
                    SettingsRowDivider()
                    previousAnnouncementsSection
                    SettingsRowDivider()
                    accountSection
                    if state.showsDebugServerOverride {
                        SettingsRowDivider()
                        debugSection
                    }
                    Color.clear
                        .frame(height: 16)
                }
                .padding(.bottom, SettingsScreenLayout.bottomInsetHeight)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .contentShape(Rectangle())
            .onTapGesture {
                isServerURLFocused = false
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                bottomActions
            }

            if let toastMessage {
                MapSceneToastView(message: toastMessage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, SettingsScreenLayout.toastBottomPadding)
                    .transition(.opacity)
            }

        }
        .sheet(isPresented: $isFeedbackDialogPresented) {
            FeedbackDialogView(
                isUserAvailable: state.userID != nil,
                userEmail: state.userEmail,
                onSubmitFeedback: onSubmitFeedback,
                onDismiss: { isFeedbackDialogPresented = false },
                onFeedbackSubmitted: {
                    showToast("Feedback sent. Thank you!")
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .alert("Delete account?", isPresented: $isDeleteAccountConfirmationPresented) {
            Button("Cancel", role: .cancel) {}
            if isPro {
                Button("Manage Subscription") {
                    Task {
                        subscriptionManagementError = await SubscriptionManagement.open()
                    }
                }
            }
            Button("Delete Account", role: .destructive) {
                beginAccountDeletion()
            }
        } message: {
            Text(isPro
                ? "Deleting your account does not cancel your subscription. Manage it in Apple Subscriptions."
                : "This permanently deletes your account and account-linked data from this device. This can’t be undone.")
        }
        .alert(
            "Unable to Delete Account",
            isPresented: Binding(
                get: { accountDeletionError != nil },
                set: { if !$0 { accountDeletionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(accountDeletionError ?? "")
        }
        .alert(
            "Unable to Open Subscription Management",
            isPresented: Binding(
                get: { subscriptionManagementError != nil },
                set: { if !$0 { subscriptionManagementError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(subscriptionManagementError ?? "")
        }
        .onChange(of: state.currentServerBaseURL) { _, newValue in
            serverBaseURLInput = newValue
            serverBaseURLError = nil
        }
        .onChange(of: serverBaseURLInput) { _, _ in
            serverBaseURLError = nil
        }
        .task(id: toastMessage) {
            guard let toastMessage else {
                return
            }
            try? await Task.sleep(for: .seconds(3))
            guard self.toastMessage == toastMessage else {
                return
            }
            withAnimation(.easeInOut) {
                self.toastMessage = nil
            }
        }
    }

    private var subscriptionSection: some View {
        SettingsListRow(
            title: "Subscription",
            supporting: {
                Text(subscriptionStatus)
                    .font(.body)
                    .foregroundStyle(.secondary)
            },
            trailing: {
                Button("View") {
                    onOpenSubscription()
                }
            }
        )
    }

    private var actionDockSection: some View {
        SettingsListRow(title: "Map menu position", trailing: {
            Menu {
                Button("Left") { onActionDockSideChange(.bottomLeft) }
                Button("Right") { onActionDockSideChange(.bottomRight) }
            } label: {
                HStack(spacing: 8) {
                    Text(state.actionDockSide == .bottomLeft ? "Left" : "Right")
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.chromeSecondary, lineWidth: 1)
                )
            }
        })
    }

    private var activeColorSection: some View {
        SettingsListRow(title: "Primary Colour", trailing: {
            Menu {
                Picker("Primary Colour", selection: Binding(
                    get: { state.activeColorPreset },
                    set: onActiveColorPresetChange
                )) {
                    ForEach(ActiveColorPreset.allCases, id: \.self) { preset in
                        Label(preset.title, systemImage: "circle.fill")
                            .tint(preset.color)
                            .tag(preset)
                    }
                }
                .pickerStyle(.palette)
            } label: {
                HStack(spacing: 8) {
                    ColorPresetSwatchView(
                        color: state.activeColorPreset.color,
                        label: state.activeColorPreset.title
                    )
                    Text(state.activeColorPreset.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.chromeSecondary, lineWidth: 1)
                )
            }
        })
    }

    private var mapLabelDisplaySection: some View {
        SettingsListRow(title: "Map label display", trailing: {
            Menu {
                Picker("Map label display", selection: $mapLabelDisplayMode) {
                    ForEach(MapLabelDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(mapLabelDisplayMode.title)
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.chromeSecondary, lineWidth: 1)
                )
            }
        })
    }

    private var regionDisplaySection: some View {
        VStack(alignment: .leading, spacing: SettingsScreenLayout.sectionSpacing) {
            Text("Region display")
                .font(.headline)

            HStack(spacing: 12) {
                Text("Region names")
                Spacer(minLength: 8)
                Menu {
                    ForEach(RegionNameDisplayMode.allCases, id: \.self) { mode in
                        Button(mode.title) { regionNameMode = mode }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(regionNameMode.title)
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AppTheme.chromeSecondary, lineWidth: 1)
                    )
                }
            }

            Divider()

            Toggle("Show country flags", isOn: $showRegionFlags)
                .tint(state.activeColorPreset.color)
        }
        .padding(.horizontal, SettingsScreenLayout.horizontalPadding)
        .padding(.vertical, SettingsScreenLayout.horizontalPadding)
    }

    private var automaticActivitySyncSection: some View {
        SettingsListRow(
            title: "Automatic activity syncing",
            trailing: {
                Toggle("Automatic activity syncing", isOn: Binding(
                    get: { state.automaticActivitySync },
                    set: onAutomaticActivitySyncChange
                ))
                .labelsHidden()
                .tint(state.activeColorPreset.color)
            }
        )
    }

    private var tutorialsSection: some View {
        SettingsListRow(
            title: "Tutorials",
            trailing: {
                Button("Reset all", action: resetTutorials)
                    .disabled(state.userID == nil)
            }
        )
    }

    private var previousAnnouncementsSection: some View {
        NavigationLink {
            AnnouncementHistoryView(userID: state.userID ?? "")
        } label: {
            SettingsListRow(
                title: "Previous Announcements",
                trailing: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.userID == nil)
    }

    private var accountSection: some View {
        SettingsListRow(
            title: "Account",
            titleFont: .body,
            verticalPadding: 10,
            trailing: {
                Button("Delete", role: .destructive) {
                    isDeleteAccountConfirmationPresented = true
                }
                .disabled(isSigningOut || isDeletingAccount)
            }
        )
    }

    private var debugSection: some View {
        VStack(spacing: 0) {
            SettingsListRow(title: "Debug", trailing: {
                VStack(alignment: .leading, spacing: SettingsScreenLayout.sectionSpacing) {
                    LabeledSelectableTextField(
                        title: "Server URL",
                        text: $serverBaseURLInput,
                        isFocused: $isServerURLFocused
                    )

                    if let serverBaseURLError {
                        Text(serverBaseURLError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    trailingAlignedControls {
                        Button("Apply") {
                            applyServerBaseURL()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Reset") {
                            resetServerBaseURL()
                        }
                    }
                }
            })
            SettingsRowDivider()
            SettingsListRow(
                title: "Open region",
                supporting: {
                    Text("Clear the currently open map region.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                },
                trailing: {
                    Button("Clear") {
                        onClearOpenRegion()
                        showToast("Open region cleared.")
                    }
                    .disabled(!hasOpenRegion)
                }
            )
            SettingsRowDivider()
            SettingsListRow(
                title: "Map camera states",
                supporting: {
                    Text("Forget saved position, zoom, bearing, and pitch for every map.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                },
                trailing: {
                    Button("Reset all", action: resetSavedCameras)
                }
            )
        }
    }

    private var bottomActions: some View {
        VStack(spacing: SettingsScreenLayout.buttonSpacing) {
            Button("Send feedback") {
                isFeedbackDialogPresented = true
            }
            .frame(maxWidth: .infinity)
            .frame(height: settingsBottomActionButtonHeight)
            .buttonStyle(SettingsBottomActionButtonStyle())

            Button("Logout") {
                beginSignOut()
            }
            .frame(maxWidth: .infinity)
            .frame(height: settingsBottomActionButtonHeight)
            .buttonStyle(SettingsBottomActionButtonStyle())
            .disabled(isSigningOut || isDeletingAccount)

        }
        .padding(.horizontal, SettingsScreenLayout.horizontalPadding)
        .padding(.top, SettingsScreenLayout.verticalPadding)
        .padding(.bottom, SettingsScreenLayout.verticalPadding)
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay(alignment: .top) {
            Divider()
                .overlay(Color(uiColor: .separator))
        }
    }

    private func beginSignOut() {
        isSigningOut = true
        Task {
            await onSignOut()
            isSigningOut = false
        }
    }

    private func beginAccountDeletion() {
        isDeletingAccount = true
        Task {
            do {
                try await onDeleteAccount()
            } catch AccountDeletionAuthorizationError.cancelled {
                isDeletingAccount = false
            } catch {
                accountDeletionError = error.localizedDescription.isEmpty
                    ? "Unable to delete account. Check your connection and try again."
                    : error.localizedDescription
                isDeletingAccount = false
            }
        }
    }

    private func applyServerBaseURL() {
        let trimmed = serverBaseURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, hostSelectionRange(trimmed) != nil else {
            serverBaseURLError = "Enter valid base URL."
            return
        }

        do {
            try onApplyServerBaseURL(trimmed)
            serverBaseURLError = nil
            isServerURLFocused = false
        } catch {
            serverBaseURLError = "Enter valid base URL."
        }
    }

    private func resetServerBaseURL() {
        onResetServerBaseURL()
        serverBaseURLError = nil
        isServerURLFocused = false
    }

    @ViewBuilder
    private func trailingAlignedControls<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: SettingsScreenLayout.buttonSpacing) {
            if !alignsTrailingControlsLeading {
                Spacer(minLength: 0)
            }

            content()

            if alignsTrailingControlsLeading {
                Spacer(minLength: 0)
            }
        }
    }

    private func resetSavedCameras() {
        onResetSavedCameras()
        showToast("Map camera states reset.")
    }

    private func resetTutorials() {
        guard state.userID != nil else {
            return
        }

        onResetTutorials()
        showToast("Tutorials reset.")
    }

    private func showToast(_ message: String) {
        withAnimation(.easeInOut) {
            toastMessage = message
        }
    }
}

private struct SettingsListRow<Supporting: View, Trailing: View>: View {
    let title: String
    let titleSpacing: CGFloat
    let titleFont: Font
    let verticalPadding: CGFloat
    @ViewBuilder let supporting: Supporting
    @ViewBuilder let trailing: Trailing

    init(
        title: String,
        titleSpacing: CGFloat = 12,
        titleFont: Font = .headline,
        verticalPadding: CGFloat = SettingsScreenLayout.horizontalPadding,
        @ViewBuilder supporting: () -> Supporting = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.titleSpacing = titleSpacing
        self.titleFont = titleFont
        self.verticalPadding = verticalPadding
        self.supporting = supporting()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: titleSpacing) {
                Text(title)
                    .font(titleFont)
                supporting
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing
        }
        .padding(.horizontal, SettingsScreenLayout.horizontalPadding)
        .padding(.vertical, verticalPadding)
    }
}

private struct SettingsRowDivider: View {
    var body: some View {
        Divider()
            .overlay(Color(uiColor: .separator))
            .padding(.horizontal, SettingsScreenLayout.horizontalPadding)
            .padding(.vertical, 4)
    }
}

private struct SettingsBottomActionButtonStyle: ButtonStyle {
    let backgroundColor: Color

    init(backgroundColor: Color = .accentColor) {
        self.backgroundColor = backgroundColor
    }

    func makeBody(configuration: Configuration) -> some View {
        SettingsBottomActionButtonBody(
            configuration: configuration,
            backgroundColor: backgroundColor
        )
    }
}

private struct SettingsBottomActionButtonBody: View {
    let configuration: SettingsBottomActionButtonStyle.Configuration
    let backgroundColor: Color

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.body)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: settingsBottomActionButtonHeight / 2, style: .continuous)
                    .fill(backgroundColor.opacity(isEnabled ? 1 : 0.45))
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: settingsBottomActionButtonHeight / 2, style: .continuous))
    }
}

private struct ColorPresetSwatchView: View {
    let color: Color
    let label: String

    var body: some View {
        Circle()
            .fill(color)
            .overlay(
                Circle()
                    .stroke(color == .white ? AppTheme.chromeSecondary : .clear, lineWidth: 2)
            )
            .frame(width: 18, height: 18)
            .accessibilityLabel(label)
    }
}

private struct LabeledSelectableTextField: View {
    let title: String
    @Binding var text: String
    @Binding var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HostSelectableTextField(text: $text, isFocused: $isFocused)
                .frame(height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.chromeSecondary, lineWidth: 1)
                )
        }
    }
}

private struct HostSelectableTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: $isFocused)
    }

    func makeUIView(context: Context) -> UITextField {
        let textField = UITextField(frame: .zero)
        textField.borderStyle = .none
        textField.autocapitalizationType = .none
        textField.autocorrectionType = .no
        textField.keyboardType = .URL
        textField.clearButtonMode = .whileEditing
        textField.delegate = context.coordinator
        textField.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        textField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField.text = text
        textField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        textField.leftViewMode = .always
        textField.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        textField.rightViewMode = .always
        return textField
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }

        if isFocused, !uiView.isFirstResponder {
            uiView.becomeFirstResponder()
        } else if !isFocused, uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        @Binding var text: String
        @Binding var isFocused: Bool

        init(text: Binding<String>, isFocused: Binding<Bool>) {
            _text = text
            _isFocused = isFocused
        }

        @objc func textDidChange(_ textField: UITextField) {
            text = textField.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            isFocused = true
            guard let range = hostSelectionRange(textField.text ?? "") else {
                return
            }
            DispatchQueue.main.async {
                guard let start = textField.position(from: textField.beginningOfDocument, offset: range.location),
                      let end = textField.position(from: start, offset: range.length) else {
                    return
                }
                textField.selectedTextRange = textField.textRange(from: start, to: end)
            }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            isFocused = false
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
}
