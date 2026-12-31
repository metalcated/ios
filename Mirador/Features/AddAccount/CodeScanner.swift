import SwiftUI

/// The camera looking for a code Mirador shows on a computer, over what to do there; or why
/// there is no camera. For both ways: accounts that come here (`ComputerScanView`), and those
/// that go to a computer (`ComputerHandoverView`).
struct CodeScanner: View {
    let camera: CameraAccess
    /// Where the code is found on the computer.
    let how: Text
    let saw: (String) -> Void

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: Self.corner).fill(Color.surfaceHover)
                switch camera {
                case .allowed:
                    CodeCamera(saw: saw)
                        .clipShape(.rect(cornerRadius: Self.corner))
                        .accessibilityElement()
                        .accessibilityLabel(Text("Camera"))
                case .notAsked: EmptyView()
                case .denied: noCamera(Text("Mirador needs the camera to read the code. Turn on Camera for Mirador in the Settings app."))
                case .none: noCamera(Text("This device has no camera Mirador can use."))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: Self.corner).strokeBorder(Color.borderSubtle))
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 380)
            VStack(spacing: 8) {
                how.foregroundStyle(Color.textSecondary)
                Text("Both must be on the same network.")
                    .foregroundStyle(Color.textTertiary)
            }
            .miradorText(.subhead)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private func noCamera(_ why: Text) -> some View {
        VStack(spacing: 12) {
            Icon(.eyeOff, size: 28).foregroundStyle(Color.textTertiary)
            why
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
    }

    private static let corner: CGFloat = 24
}

/// The number that this device and a computer both show, "482 913", read out digit by digit.
struct NumberToCompare: View {
    let number: String

    var body: some View {
        Text(verbatim: number)
            .font(.system(size: 48, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(Color.textPrimary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .accessibilityLabel(Text(verbatim: number.map(String.init).joined(separator: " ")))
    }
}

/// Opens this app's page in the Settings app, where its camera is switched on.
struct OpenSettingsButton: View {
    var body: some View {
        PrimaryButton("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
    }
}
