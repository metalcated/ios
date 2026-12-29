import MiradorCore
import SwiftUI

/// The mail a filter catches now, the newest: to look at, not to open.
struct CaughtMailView: View {
    let accountID: Account.ID
    let found: FilterMatches
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !found.all || found.rows.count < Int(found.count) {
                    GroupFootnote("The newest ones. Your own mail is never filtered.")
                        .padding(.horizontal, 20)
                }
                ForEach(app.caught(found, in: accountID)) { message in
                    ThreadRow(thread: message, showsPlace: true)
                        .accessibilityElement(children: .combine)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color.surfaceRaised)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { NavTitle(title: title) }
        }
    }

    private var title: Text {
        found.all && Int(found.count) < FilterForm.mostCounted
            ? Text("\(Int(found.count)) messages", comment: "The title of the mail a filter catches now.")
            : found.words
    }
}

extension FilterMatches {
    /// How much mail that is: "17 existing messages match", when it is not none.
    var words: Text {
        let count = Int(count)
        if count >= FilterForm.mostCounted { return Text("500 or more existing messages match") }
        return all
            ? Text("\(count) existing messages match", comment: "A filter's page: how much mail it catches now.")
            : Text("At least \(count) existing messages match", comment: "A filter's page: how much mail it catches now, when only the newest was looked at.")
    }
}
