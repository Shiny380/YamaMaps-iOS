import SwiftUI

@MainActor
struct LoginView: View {
    @Bindable var controller: LoginFlowController

    var body: some View {
        VStack {
            Spacer()

            VStack(spacing: 16) {
                Text("Sign in")
                    .font(.title2)
                    .fontWeight(.semibold)

                Button("Continue with Google") {
                    Task {
                        await controller.signInWithGoogle()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .frame(maxWidth: .infinity)
                .disabled(controller.isLoading)

                Divider()

                TextField("Email", text: $controller.email)
                    .textInputAutocapitalization(.never)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .disabled(controller.awaitingOtp || controller.isLoading)

                if controller.awaitingOtp {
                    TextField("One-time code", text: $controller.otpCode)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .disabled(controller.isLoading)
                        .onChange(of: controller.otpCode) { _, newValue in
                            controller.updateOtpCode(newValue)
                        }

                    Button("Verify code") {
                        Task {
                            await controller.verifyOtp()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .disabled(controller.isLoading || controller.otpCode.isEmpty)

                    Button("Use a different email") {
                        controller.resetOtpFlow()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .disabled(controller.isLoading)
                } else {
                    Button("Continue with email") {
                        Task {
                            await controller.requestOtp()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .disabled(controller.isLoading || !controller.isEmailValid)
                }

                if controller.isLoading {
                    ProgressView()
                }

                if let errorMessage = controller.errorMessage, !errorMessage.isEmpty {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: 360)
            .padding(.horizontal, 24)

            Spacer()

            if controller.showTemporarySkipLogin {
                Button("Skip login (temporary)") {
                    controller.skipLoginTemporarily()
                }
                .buttonStyle(.bordered)
                .padding(.bottom, 24)
                .disabled(controller.isLoading)
            } else {
                Spacer()
                    .frame(height: 24)
            }
        }
        .padding(.vertical)
    }
}
