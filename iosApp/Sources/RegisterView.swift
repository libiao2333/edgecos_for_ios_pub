import SwiftUI
import Combine
import UIKit
import ComposeApp

/// 注册页：原生 `Form` + `TextField` / `SecureField`，验证码倒计时、焦点、键盘与失败提示全部跟随系统。
struct NativeRegisterView: View {
    @ObservedObject var shell: ShellModel
    @State private var username: String = ""
    @State private var email: String = ""
    @State private var code: String = ""
    @State private var password: String = ""
    @State private var countdown: Int = 0

    private var emailTrimmed: String {
        email.trimmingCharacters(in: .whitespaces)
    }

    private var canSendCode: Bool {
        !shell.isSendingEmailCode && countdown == 0 && !emailTrimmed.isEmpty
    }

    private var canSubmit: Bool {
        !shell.isRegistering
            && !username.trimmingCharacters(in: .whitespaces).isEmpty
            && !emailTrimmed.isEmpty
            && !code.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
    }

    private var codeButtonText: String {
        if shell.isSendingEmailCode { return "发送中…" }
        if countdown > 0 { return "重新发送 (\(countdown))" }
        return "发送验证码"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    if let icon = UIImage(named: "AppIconBadge") {
                        Image(uiImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 76, height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.black.opacity(0.06), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
                    } else {
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 44))
                            .foregroundColor(ShellColors.accent)
                    }
                    Text("EdgeCOS")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(ShellColors.label(shell.isDark))
                    Text("新用户注册")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .textContentType(.username)

                TextField("邮箱", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .textContentType(.emailAddress)

                HStack {
                    TextField("邮箱验证码", text: $code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    Button {
                        ShellBridge.shared.sendEmailCode(email: email)
                    } label: {
                        Text(codeButtonText)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(canSendCode ? ShellColors.accent : Color.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        canSendCode
                                            ? ShellColors.accent.opacity(shell.isDark ? 0.22 : 0.12)
                                            : Color.secondary.opacity(0.10)
                                    )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .stroke(
                                        canSendCode
                                            ? ShellColors.accent.opacity(0.45)
                                            : Color.secondary.opacity(0.25),
                                        lineWidth: 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSendCode)
                }

                SecureField("密码", text: $password)
                    .textContentType(.newPassword)
            }

            if !shell.registerError.isEmpty {
                Section {
                    Text(shell.registerError)
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            }

            Section {
                Button {
                    ShellBridge.shared.register(
                        username: username,
                        email: email,
                        code: code,
                        password: password
                    )
                } label: {
                    HStack {
                        Spacer()
                        if shell.isRegistering {
                            ProgressView()
                        } else {
                            Text("注册").fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            }

            Section {
                Button("已有账号？返回登录") {
                    ShellBridge.shared.back()
                }
                .font(.footnote)
            }
        }
        .background(ShellColors.background(shell.isDark))
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if countdown > 0 { countdown -= 1 }
        }
        .onChange(of: shell.emailCodeSentCount) { _ in
            countdown = 60
        }
    }
}
