import SwiftUI

@MainActor
struct FeedbackDialogView: View {
    private enum Field {
        case name
        case email
        case feedback
    }

    let isUserAvailable: Bool
    let userEmail: String?
    let onSubmitFeedback: (String?, String?, String) async throws -> Void
    let onDismiss: () -> Void
    let onFeedbackSubmitted: () -> Void

    @State private var name = ""
    @State private var email: String
    @State private var feedback = ""
    @State private var errorText: String?
    @State private var isSubmitting = false
    @FocusState private var focusedField: Field?

    init(
        isUserAvailable: Bool,
        userEmail: String?,
        onSubmitFeedback: @escaping (String?, String?, String) async throws -> Void,
        onDismiss: @escaping () -> Void,
        onFeedbackSubmitted: @escaping () -> Void
    ) {
        self.isUserAvailable = isUserAvailable
        self.userEmail = userEmail
        self.onSubmitFeedback = onSubmitFeedback
        self.onDismiss = onDismiss
        self.onFeedbackSubmitted = onFeedbackSubmitted
        _email = State(initialValue: userEmail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedFeedback: String {
        feedback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This feedback will go directly to developers. Share pros, cons, issues, feature requests, or small tweaks.")
                        .foregroundStyle(.secondary)
                }

                Section("About you") {
                    TextField("Name (optional)", text: $name)
                        .focused($focusedField, equals: .name)
                        .textInputAutocapitalization(.words)
                        .onChange(of: name) { _, _ in clearError() }

                    TextField("Email (optional)", text: $email)
                        .focused($focusedField, equals: .email)
                        .textInputAutocapitalization(.never)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .onChange(of: email) { _, _ in clearError() }
                }

                Section("Feedback") {
                    TextField("What should we know?", text: $feedback, axis: .vertical)
                        .focused($focusedField, equals: .feedback)
                        .textInputAutocapitalization(.sentences)
                        .lineLimit(6...10)
                        .onChange(of: feedback) { _, _ in clearError() }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                        .disabled(isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: submit) {
                        if isSubmitting {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Send")
                            }
                        } else {
                            Text("Send")
                        }
                    }
                    .disabled(isSubmitting)
                }
            }
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    private func clearError() {
        errorText = nil
    }

    private func submit() {
        if let message = feedbackValidationMessage(
            isUserAvailable: isUserAvailable,
            email: email,
            feedback: feedback
        ) {
            errorText = message
            return
        }

        isSubmitting = true
        Task {
            do {
                try await onSubmitFeedback(
                    trimmedName.isEmpty ? nil : trimmedName,
                    trimmedEmail.isEmpty ? nil : trimmedEmail,
                    trimmedFeedback
                )
                handleSubmitSuccess()
            } catch {
                handleSubmitFailure(error)
            }
        }
    }

    private func handleSubmitSuccess() {
        name = ""
        email = ""
        feedback = ""
        errorText = nil
        isSubmitting = false
        onDismiss()
        onFeedbackSubmitted()
    }

    private func handleSubmitFailure(_ error: Error) {
        errorText = error.localizedDescription.isEmpty ? "Unable to submit feedback." : error.localizedDescription
        isSubmitting = false
    }
}
