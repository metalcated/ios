import SwiftUI

/// The add-account sheet: the providers (09), and another address's setup (10), the Gmail
/// form or the scan of a computer's code on top of them, or one of those on its own from
/// Welcome. Only its own Close leaves it: what
/// is typed is not lost to a tap beside it or a swipe.
struct AddAccountSheet: View {
    let start: AddAccountStart
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The setup shown over the providers: another address, Gmail or a computer's code.
    @State private var setup: AddAccountStart?

    var body: some View {
        @Bindable var app = app
        Group {
            if start != .providers {
                page(start, leading: .close) { dismiss() }
            } else if let setup {
                page(setup, leading: .back) { withAnimation(.smooth) { self.setup = nil } }
                    .transition(.move(edge: .trailing))
            } else {
                AddAccountView(
                    close: { dismiss() },
                    otherAddress: { withAnimation(.smooth) { setup = .otherAddress } },
                    gmail: { withAnimation(.smooth) { setup = .gmail } },
                    computer: { withAnimation(.smooth) { setup = .computer } }
                )
                .transition(.move(edge: .leading))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.surfaceRaised)
        .presentationBackground(Color.surfaceRaised)
        .interactiveDismissDisabled()
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }

    @ViewBuilder
    private func page(_ setup: AddAccountStart, leading: SheetNavBar.Leading, leave: @escaping () -> Void) -> some View {
        if setup == .computer {
            ComputerScanView(leading: leading, leave: leave, done: { dismiss() })
        } else {
            ImapSetupView(gmail: setup == .gmail, leading: leading, leave: leave, done: { dismiss() })
        }
    }
}
