import Testing
@testable import Nimbra

/// Labels as a tree, the same for every kind of account: a name is its path.
struct LabelTreeTests {
    private func labels(_ names: [String]) -> [MailLabel] {
        names.enumerated().map { MailLabel(id: "L\($0.offset)", name: $0.element, index: $0.offset) }
    }

    @Test func aParentComesJustBeforeTheLabelsInsideIt() {
        let tree = LabelTree.nodes(labels(["Travel", "Finance/Taxes", "Finance", "Finance Old", "Finance/Investing", "Finance/Investing/Bonds"]))
        #expect(tree.map(\.own) == ["Finance", "Investing", "Bonds", "Taxes", "Finance Old", "Travel"])
        #expect(tree.map(\.depth) == [0, 1, 2, 1, 0, 0])
        #expect(tree.map(\.hasInside) == [true, true, false, false, false, false])
        #expect(tree[2].parent == "Finance/Investing")
        // A label shares the tint of the label at the top it is in.
        #expect(tree.prefix(4).allSatisfy { $0.tintIndex == 0 })
        #expect(tree[4].tintIndex == 1)
        #expect(tree[5].tintIndex == 2)
    }

    @Test func aLabelInsideTheInboxIsOneStepInUnderItsOwnName() {
        let all = labels(["INBOX/Trips/2026", "INBOX/Trips", "Work", "Work/INBOX"])
        let tree = LabelTree.nodes(all, inbox: "INBOX")
        let inside = tree.filter(\.inInbox)
        #expect(inside.map(\.own) == ["Trips", "2026"])
        #expect(inside.map(\.depth) == [1, 2])
        #expect(inside.map(\.parent) == ["INBOX", "INBOX/Trips"])
        // "Work/INBOX" is in Work: only a name that starts at the inbox is in it.
        let others = tree.filter { !$0.inInbox }
        #expect(others.map(\.own) == ["Work", "INBOX"])
        #expect(others.map(\.depth) == [0, 1])
        // Where none are kept in the inbox, a name is what it says.
        #expect(LabelTree.nodes(all).first?.own == "INBOX/Trips")
        #expect(!LabelTree.nodes(all).contains(where: \.inInbox))
        #expect(!LabelTree.isInInbox("INBOX/", "INBOX"))
        #expect(!LabelTree.isInInbox("INBOX", "INBOX"))
    }

    @Test func aSlashInANameSaysWhatItDoes() {
        #expect(LabelTree.slash(in: "Orders", path: "Orders", was: "Orders") == nil)
        #expect(LabelTree.slash(in: "Orders", path: "INBOX/Orders", was: nil) == nil)
        // The label would go inside itself.
        #expect(LabelTree.slash(in: "Orders/Shipped", path: "Orders/Shipped", was: "Orders") == .itself)
        #expect(LabelTree.slash(in: "Orders/Shipped", path: "INBOX/Orders/Shipped", was: "INBOX/Orders") == .itself)
        // It goes inside another.
        #expect(LabelTree.slash(in: "Orders/Shipped", path: "Orders/Shipped", was: nil) == .nests(name: "Shipped", parent: "Orders"))
        #expect(LabelTree.slash(in: "a / b / c", path: "a / b / c", was: "Orders") == .nests(name: "c", parent: "a / b"))
        // Edited for its colour alone, a name that has one already says nothing.
        #expect(LabelTree.slash(in: "Travel/2026", path: "Travel/2026", was: "Travel/2026") == nil)
    }

    @Test func aLabelUnderANameThatIsNoLabelStaysAtTheTop() {
        let tree = LabelTree.nodes(labels(["Travel/2026"]))
        #expect(tree.first?.depth == 0)
        #expect(tree.first?.own == "Travel/2026")
    }

    @Test func aLabelCannotGoInsideItself() {
        let tree = LabelTree.nodes(labels(["Finance", "Finance/Investing", "Finance/Investing/Bonds", "Finance/Taxes"]), leaving: "Finance/Investing")
        #expect(tree.map(\.label.name) == ["Finance", "Finance/Taxes"])
    }

    @Test func theLabelsInsideMoveAlong() {
        #expect(LabelTree.renamed("Finance", from: "Finance", to: "Money/Finance") == "Money/Finance")
        #expect(LabelTree.renamed("Finance/Investing/Bonds", from: "Finance", to: "Money") == "Money/Investing/Bonds")
        #expect(LabelTree.renamed("Finance Old", from: "Finance", to: "Money") == nil)
        #expect(LabelTree.shown("Finance/Investing") == "Finance / Investing")
    }

    @Test func foldsHideTheLabelsInsideAndFollowARename() {
        let all = labels(["Finance", "Finance/Investing", "Finance/Investing/Bonds", "Travel"])
        let names = Set(all.map(\.name))
        var folds = LabelFolds.toggled("Finance", in: "a1", "")
        let tree = LabelTree.nodes(all)
        let hidden = tree.filter { LabelFolds.isHidden($0, in: "a1", among: names, folds) }.map(\.label.name)
        #expect(hidden == ["Finance/Investing", "Finance/Investing/Bonds"])
        // Another account's fold is its own.
        #expect(!tree.contains { LabelFolds.isHidden($0, in: "a2", among: names, folds) })

        folds = LabelFolds.renamed("Finance", to: "Money", in: "a1", folds)
        #expect(LabelFolds.isFolded("Money", in: "a1", folds))
        #expect(!LabelFolds.isFolded("Finance", in: "a1", folds))
        folds = LabelFolds.toggled("Money", in: "a1", folds)
        #expect(folds.isEmpty)
    }
}
