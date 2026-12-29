import SwiftUI

/// What the add-account sheet shows in place of the form once Sign in is tapped: the
/// app's icon in a turning ring of the accent, the address, and what Mirador is doing
/// (checking the password, then loading the mail) until the inbox is up and the sheet
/// closes. A refusal brings the form back with its notice.
struct SigningInView: View {
    let email: String
    /// The account is added: its mail is loading.
    let isLoadingMail: Bool
    /// The address signs in with an API token, not a password.
    let usesToken: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false
    @State private var arrived = false

    var body: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle()
                    .stroke(Color.borderSubtle, lineWidth: Self.ring)
                    .frame(width: Self.ringSize, height: Self.ringSize)
                Circle()
                    .trim(from: 0, to: 0.72)
                    .stroke(Color.accent, style: StrokeStyle(lineWidth: Self.ring, lineCap: .round))
                    .frame(width: Self.ringSize, height: Self.ringSize)
                    .rotationEffect(.degrees(turning ? 360 : 0))
                    .animation(
                        reduceMotion
                            ? .easeInOut(duration: 1.2).repeatForever(autoreverses: true)
                            : .linear(duration: 1.1).repeatForever(autoreverses: false),
                        value: turning
                    )
                    .opacity(reduceMotion && turning ? 0.5 : 1)
                Image(.appIconPreview)
                    .resizable()
                    .frame(width: 88, height: 88)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                    .scaleEffect(arrived ? 1 : 0.86)
            }
            .frame(height: 200)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(verbatim: email)
                    .miradorText(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                status
                    .miradorText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                    .id(isLoadingMail)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            .animation(.smooth(duration: 0.35), value: isLoadingMail)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 32)
        .opacity(arrived ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.smooth(duration: 0.45)) { arrived = true }
            turning = true
        }
    }

    private var status: Text {
        if isLoadingMail {
            Text("Loading your mail for the first time…")
        } else if usesToken {
            Text("Checking the API token…")
        } else {
            Text("Finding the servers and checking the password…")
        }
    }

    private static let ringSize: CGFloat = 124
    private static let ring: CGFloat = 3
}

#Preview {
    SigningInView(email: "ana@gmail.com", isLoadingMail: false, usesToken: false)
        .background(Color.surfaceRaised)
}
