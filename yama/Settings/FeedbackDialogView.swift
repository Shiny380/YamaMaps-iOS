import SwiftUI

@MainActor
struct FeedbackDialogView: View {
    let userID: String?
    let userEmail: String?
    let onSubmitFeedback: (String, String?, String?, String) async throws -> Void
    let onDismiss: () -> Void
    let onFeedbackSubmitted: () -> Void

    private enum Layout {
        static let maxWidth: CGFloat = 560
        static let maxHeight: CGFloat = 520
        static let outerPadding: CGFloat = 24
        static let horizontalPadding: CGFloat = 24
    }

    @State private var name = ""
    @State private var email: String
    @State private var feedback = ""
    @State private var errorText: String?
    @State private var isSubmitting = false

    init(
        userID: String?,
        userEmail: String?,
        onSubmitFeedback: @escaping (String, String?, String?, String) async throws -> Void,
        onDismiss: @escaping () -> Void,
        onFeedbackSubmitted: @escaping () -> Void
    ) {
        self.userID = userID
        self.userEmail = userEmail
        self.onSubmitFeedback = onSubmitFeedback
        self.onDismiss = onDismiss
        self.onFeedbackSubmitted = onFeedbackSubmitted
        _email = State(initialValue: userEmail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    private var resolvedUserID: String {
        userID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissIfPossible()
                    }

                VStack(spacing: 0) {
                    Spacer(minLength: 0)

                    VStack(spacing: 0) {
                        Text("Feedback")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Layout.horizontalPadding)
                            .padding(.top, Layout.horizontalPadding)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("This feedback will go directly to the developers inbox. Please share anything! Pros, cons, issues, feature request, tweaks")
                                    .font(.body)
                                    .foregroundStyle(.secondary)

                                FeedbackTextField(
                                    title: "Name (optional)",
                                    text: $name,
                                    axis: .horizontal,
                                    minHeight: 52
                                )
                                .onChange(of: name) { _, _ in
                                    clearError()
                                }

                                FeedbackTextField(
                                    title: "Email (optional)",
                                    text: $email,
                                    axis: .horizontal,
                                    minHeight: 52
                                )
                                .onChange(of: email) { _, _ in
                                    clearError()
                                }

                                FeedbackTextField(
                                    title: "Feedback",
                                    text: $feedback,
                                    axis: .vertical,
                                    minHeight: 128
                                )
                                .onChange(of: feedback) { _, _ in
                                    clearError()
                                }

                                if let errorText {
                                    Text(errorText)
                                        .font(.footnote)
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(.horizontal, Layout.horizontalPadding)
                            .padding(.top, 16)
                            .padding(.bottom, 16)
                        }
                        .frame(maxHeight: dialogHeight(for: geometry) - 120)

                        Divider()

                        HStack(spacing: 8) {
                            Button("Cancel") {
                                onDismiss()
                            }
                            .disabled(isSubmitting)

                            Button(isSubmitting ? "Sending..." : "Send") {
                                submit()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isSubmitting)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, Layout.horizontalPadding)
                        .padding(.vertical, 16)
                    }
                    .frame(maxWidth: Layout.maxWidth)
                    .frame(maxHeight: dialogHeight(for: geometry))
                    .background(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemBackground))
                            .shadow(color: .black.opacity(0.18), radius: 18, y: 10)
                    )

                    Spacer(minLength: 0)
                }
                .padding(Layout.outerPadding)
            }
        }
    }

    private func dialogHeight(for geometry: GeometryProxy) -> CGFloat {
        min(geometry.size.height * 0.9, Layout.maxHeight)
    }

    private func dismissIfPossible() {
        guard !isSubmitting else {
            return
        }
        onDismiss()
    }

    private func clearError() {
        errorText = nil
    }

    private func submit() {
        if let message = feedbackValidationMessage(
            userID: userID,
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
                    resolvedUserID,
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

private struct FeedbackTextField: View {
    let title: String
    @Binding var text: String
    let axis: Axis
    let minHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("", text: $text, axis: axis)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(minHeight: minHeight, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                )
        }
    }
}
