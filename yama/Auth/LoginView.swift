import SwiftUI

private enum LoginButtonStyle {
    static let cornerRadius: CGFloat = 20
    static let socialSignInHeight: CGFloat = 56
    static let actionHeight: CGFloat = 44
    static let textFieldHeight: CGFloat = 44
    static let textFieldCornerRadius: CGFloat = 10
    static let googleBackground = Color(red: 242 / 255, green: 242 / 255, blue: 242 / 255)
}

private struct LoginTextFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: LoginButtonStyle.textFieldHeight)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: LoginButtonStyle.textFieldCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: LoginButtonStyle.textFieldCornerRadius, style: .continuous)
                    .stroke(Color(.systemGray4), lineWidth: 1)
            }
    }
}

private extension View {
    func loginTextFieldStyle() -> some View {
        modifier(LoginTextFieldModifier())
    }
}

@MainActor
struct LoginView: View {
    private enum Field {
        case email
        case otpCode
    }

    @Bindable var controller: LoginFlowController
    @FocusState private var focusedField: Field?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 0) {
                Text("Sign in")
                    .font(.title2)
                    .fontWeight(.semibold)

                Spacer().frame(height: 20)

                AppleSignInButton(isEnabled: !controller.isLoading) {
                    Task {
                        await controller.signInWithApple()
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: LoginButtonStyle.socialSignInHeight)

                Spacer().frame(height: 12)

                Button {
                    Task {
                        await controller.signInWithGoogle()
                    }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: LoginButtonStyle.cornerRadius, style: .continuous)
                            .fill(LoginButtonStyle.googleBackground)

                        Image("google_neutral_sq_ctn")
                            .renderingMode(.original)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: LoginButtonStyle.socialSignInHeight)
                    .contentShape(RoundedRectangle(cornerRadius: LoginButtonStyle.cornerRadius, style: .continuous))
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.plain)
                .accessibilityLabel("Sign in with Google")
                .disabled(controller.isLoading)

                Spacer().frame(height: 16)

                HStack(spacing: 12) {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: 1)
                    Text("or")
                        .foregroundStyle(.secondary)
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: 1)
                }

                Spacer().frame(height: 16)

                TextField("Email", text: $controller.email)
                    .focused($focusedField, equals: .email)
                    .textInputAutocapitalization(.never)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .loginTextFieldStyle()
                    .disabled(controller.awaitingOtp || controller.isLoading)

                Spacer().frame(height: 12)

                if controller.awaitingOtp {
                    TextField("One-time code", text: $controller.otpCode)
                        .focused($focusedField, equals: .otpCode)
                        .keyboardType(.numberPad)
                        .submitLabel(.done)
                        .loginTextFieldStyle()
                        .disabled(controller.isLoading)
                        .onChange(of: controller.otpCode) { _, newValue in
                            controller.updateOtpCode(newValue)
                        }

                    Spacer().frame(height: 12)

                    Button {
                        Task {
                            await controller.verifyOtp()
                        }
                    } label: {
                        Text("Verify code")
                            .frame(maxWidth: .infinity, minHeight: LoginButtonStyle.actionHeight)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: LoginButtonStyle.cornerRadius))
                    .frame(maxWidth: .infinity)
                    .disabled(controller.isLoading || controller.otpCode.isEmpty)

                    Spacer().frame(height: 8)

                    Button {
                        controller.resetOtpFlow()
                    } label: {
                        Text("Use a different email")
                            .frame(maxWidth: .infinity, minHeight: LoginButtonStyle.actionHeight)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: LoginButtonStyle.cornerRadius))
                    .frame(maxWidth: .infinity)
                    .disabled(controller.isLoading)
                } else {
                    Button {
                        Task {
                            await controller.requestOtp()
                        }
                    } label: {
                        Text("Continue with email")
                            .frame(maxWidth: .infinity, minHeight: LoginButtonStyle.actionHeight)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: LoginButtonStyle.cornerRadius))
                    .frame(maxWidth: .infinity)
                    .disabled(controller.isLoading || !controller.isEmailValid)
                }

                if controller.isLoading {
                    Spacer().frame(height: 16)
                    ProgressView()
                }

                if let errorMessage = controller.errorMessage, !errorMessage.isEmpty {
                    Spacer().frame(height: 16)
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity)

            Spacer()

            if controller.showTemporarySkipLogin {
                Button {
                    controller.skipLoginTemporarily()
                } label: {
                    Text("Skip login (temporary)")
                        .frame(maxWidth: .infinity, minHeight: LoginButtonStyle.actionHeight)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: LoginButtonStyle.cornerRadius))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 24)
                .disabled(controller.isLoading)
            } else {
                Spacer()
                    .frame(height: 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
        }
        .tint(AppTheme.defaultActiveColor)
    }
}
