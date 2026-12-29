import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// What a filter looks for, between its page's lines and the engine's search, and the words
/// picked in a mail's subject.
@MainActor
struct FilterMatchTests {
    private typealias Line = FilterMatch.Line

    private func lines(_ query: String) -> [String] { said(FilterMatch(query: query)) }

    private func said(_ match: FilterMatch) -> [String] {
        match.lines.map { line in
            (line.isException ? "not " : "") + "\(line.kind)" + (line.how == .has ? "" : " \(line.how)") + ": \(line.values.joined(separator: " | "))"
        }
    }

    private func query(_ line: Line) -> String { FilterMatch(lines: [line]).query }

    // MARK: Writing

    @Test func aLinesValuesAreOrAndLinesAreAnd() {
        let match = FilterMatch(lines: [
            Line(kind: .from, values: ["ana@example.com", "example.org"]), Line(kind: .to, values: ["team"]),
            Line(kind: .subject, values: ["your order"]), Line(kind: .subject, values: ["may"]),
            Line(kind: .words, values: ["delivery", "on its way"]), Line(kind: .words, values: ["ad", "last chance"], isException: true), Line(kind: .attachment),
            Line(kind: .cc, values: ["ben"]), Line(kind: .file, values: ["report.pdf"]), Line(kind: .recipient, values: ["me"]),
        ])
        #expect(match.query == "from:ana@example.com OR from:example.org to:team subject:\"your order\" subject:may delivery OR \"on its way\" has:attachment"
            + " cc:ben filename:report.pdf to:me OR cc:me -ad -\"last chance\"")
        #expect(match.kept.rule == nil)
    }

    @Test func anyOfTheLinesIsOneOR() {
        var match = FilterMatch(lines: [Line(kind: .from, values: ["ana", "ben"]), Line(kind: .subject, values: ["tea"]), Line(kind: .file, values: ["a b"], isException: true)], any: true)
        #expect(match.query == "from:ana OR from:ben OR subject:tea -filename:\"a b\"")
        // Of one line, it says nothing.
        match.lines[1].values = []
        #expect(match.query == "from:ana OR from:ben -filename:\"a b\"")
        match.lines[1].values = ["tea"]
        // Two things at once in one of them: no search says it.
        match.lines.append(Line(kind: .words, values: ["milk AND honey"]))
        #expect(match.kept == FilterMatch.Kept(rule: MailRule(
            any: true,
            when: [
                RuleCondition(field: .from, how: .has, values: ["ana", "ben"]), RuleCondition(field: .subject, how: .has, values: ["tea"]),
                RuleCondition(field: .words, how: .has, values: ["milk AND honey"]),
            ],
            unless: [RuleCondition(field: .file, how: .has, values: ["a b"])]
        )))
    }

    @Test func whatNoSearchSaysIsARule() {
        let pattern = #"^\[(ci|cd), v\d+\] OR \D"#
        var line = Line(kind: .subject, typed: " \(pattern) ", how: .pattern)
        // One value, whatever is in it.
        #expect(!line.endsValue)
        line.keep()
        #expect(line.values == [pattern])
        #expect(FilterMatch(lines: [line]).kept.rule == MailRule(when: [RuleCondition(field: .subject, how: .pattern, values: [pattern])]))
        // Case makes another pattern, and no other value.
        #expect(Line(kind: .subject, values: [#"\d"#], typed: #"\D"#, how: .pattern).all == [#"\d"#, #"\D"#])
        #expect(Line(kind: .subject, values: ["tea"], typed: "Tea", how: .is).all == ["tea"])
        for (line, field, how) in [
            (Line(kind: .from, values: ["example.com"], how: .at), RuleField.from, RuleHow.at), (Line(kind: .body, values: ["tea"]), .body, .has),
            (Line(kind: .text, values: ["tea"]), .text, .has), (Line(kind: .recipient, values: ["me@example.com"], how: .is), .recipient, .is),
        ] {
            #expect(FilterMatch(lines: [line]).query.isEmpty)
            #expect(FilterMatch(lines: [line]).kept.rule == MailRule(when: [RuleCondition(field: field, how: how, values: line.values)]))
        }
        // Too long for a search.
        let words = (0..<60).map { "word number \($0)" }
        #expect(FilterMatch(lines: [Line(kind: .words, values: words)]).kept.rule?.when.first?.values.first == "\"word number 0\"")
    }

    @Test(arguments: [
        MailRule(any: true, when: [RuleCondition(field: .from, how: .at, values: ["a.com"]), RuleCondition(field: .words, how: .has, values: ["tea milk", "\"green tea\""])]),
        MailRule(when: [RuleCondition(field: .attachment, how: .has, values: [])], unless: [RuleCondition(field: .body, how: .pattern, values: ["a, b OR c"])]),
        MailRule(when: [], unless: [RuleCondition(field: .recipient, how: .is, values: ["me@example.com"])]),
    ])
    func aRuleReadsBackTheSame(_ rule: MailRule) {
        let match = FilterMatch(MailFilter(id: "", query: "", rule: rule))
        var kept = match.kept.rule
        // Plain words side by side are all of them, written so they stay it.
        if kept?.when.last?.values.first == "tea AND milk" { kept?.when[1].values[0] = "tea milk" }
        #expect(kept == rule)
        #expect(FilterMatch(MailFilter(id: "", query: "", rule: match.kept.rule)).kept == match.kept)
    }

    @Test func whatMailMustNotHaveIsARuleAndReadsBackTheSame() {
        for kind in FilterMatch.Kind.allCases {
            for how in kind.hows where how.isNot {
                let line = Line(kind: kind, values: kind == .attachment ? [] : ["tea", "milk"], how: how)
                let kept = FilterMatch(lines: [Line(kind: .from, values: ["ana"]), line]).kept
                #expect(kept.rule == MailRule(when: [RuleCondition(field: .from, how: .has, values: ["ana"]), RuleCondition(field: kind.field, how: how, values: line.values)]))
                let back = FilterMatch(MailFilter(id: "", query: "", rule: kept.rule))
                #expect(back.kept == kept)
                #expect(back.lines.map(\.how) == [.has, how])
            }
        }
        // Two things it must not have at once stay one line: apart, either would be enough.
        let both = MailRule(when: [RuleCondition(field: .words, how: .hasNot, values: ["red blue"])])
        #expect(said(FilterMatch(MailFilter(id: "", query: "", rule: both))) == ["words hasNot: red AND blue"])
    }

    @Test func aLineTurnedAroundKeepsWhatIsInIt() {
        let account = Account(Fixture.gmail)
        let form = FilterForm(account: account)
        let from = form.match.lines[0].id
        form.match.lines[0].values = ["ana"]
        form.compare(from, .hasNot)
        #expect(form.match.lines[0].values == ["ana"])
        #expect(form.kept.rule == MailRule(when: [RuleCondition(field: .from, how: .hasNot, values: ["ana"])]))
        // It becomes a pattern, to be written on; turned around, it is still one.
        form.compare(from, .patternNot)
        #expect(form.match.lines[0].typed == "ana")
        form.match.lines[0].keep()
        form.compare(from, .pattern)
        #expect(form.match.lines[0].values == ["ana"])
    }

    @Test func eachWayToCompareHasItsOppositeAfterIt() {
        #expect(FilterMatch.Kind.body.hows == [.has, .hasNot, .pattern, .patternNot])
        for how in FilterMatch.Kind.from.hows {
            #expect(how.opposite.opposite == how)
            #expect(how.opposite.isNot != how.isNot)
            #expect(how.opposite.plain == how.plain)
        }
        // A pattern is one value, whichever way around.
        #expect(Line(kind: .subject, typed: "a, b OR c", how: .patternNot).all == ["a, b OR c"])
        #expect(!Line(kind: .subject, typed: "a,", how: .patternNot).endsValue)
        #expect(Line(kind: .attachment, how: .hasNot).name == "Has no attachment")
        #expect(Line(kind: .words, how: .hasNot).name == "Doesn’t have the words")
        #expect(Line(kind: .subject, how: .hasNot).name == "Subject doesn’t contain")
    }

    @Test func aRulesWordsSideBySideAreLines() {
        let rule = MailRule(when: [RuleCondition(field: .words, how: .has, values: ["from:ana tea OR milk"]), RuleCondition(field: .subject, how: .starts, values: ["Re"])])
        let match = FilterMatch(MailFilter(id: "", query: "", rule: rule))
        #expect(said(match) == ["from: ana", "words: tea | milk", "subject starts: Re"])
        #expect(!match.any)
    }

    @Test func whatIsTypedCountsBeforeItIsATag() {
        var line = Line(kind: .from, values: ["ana"], typed: " \"Ben  Ray\" OR ana ")
        #expect(query(line) == "from:ana OR from:\"Ben Ray\"")
        line.keep()
        #expect(line.values == ["ana", "Ben Ray"])
        #expect(line.typed.isEmpty)
        #expect(FilterMatch.values("a@example.com, b@example.com,", for: .from) == ["a@example.com", "b@example.com"])
        #expect(FilterMatch.values("\"Ray, Ben\"", for: .from) == ["Ray, Ben"])
    }

    @Test func emptyLinesDoNotCount() {
        #expect(FilterMatch(lines: [Line(kind: .from), Line(kind: .subject, typed: "  "), Line(kind: .words, values: ["tea"])]).query == "tea")
        #expect(FilterMatch(lines: [Line(kind: .from)]).query.isEmpty)
    }

    @Test func whatWouldReadAsSearchIsQuotedAndSearchWordsAreLeftAlone() {
        #expect(query(Line(kind: .from, values: ["-ana", "OR", "in:x"])) == "from:\"-ana\" OR from:\"OR\" OR from:\"in:x\"")
        #expect(query(Line(kind: .words, typed: "is:unread OR \"-20%\" OR note:this")) == "is:unread OR \"-20%\" OR note:this")
        #expect(query(Line(kind: .words, typed: "cc:\"Ana Ray\"")) == "cc:\"Ana Ray\"")
        #expect(query(Line(kind: .words, typed: "cc:\"Ana Ray")) == "cc:\"Ana Ray\"")
        #expect(query(Line(kind: .words, typed: "from:ana, last chance", isException: true)) == "-from:ana -\"last chance\"")
        #expect(query(Line(kind: .words, typed: "\"-20%\"", isException: true)) == "-\"-20%\"")
    }

    @Test func aMinusTypedInHasTheWordsLeavesOut() {
        #expect(query(Line(kind: .words, typed: "-draft")) == "-draft")
        #expect(query(Line(kind: .words, typed: "tea OR -\"last chance\"")) == "tea OR -\"last chance\"")
        // Alone, it reads back as what mail must not have: the same search.
        #expect(lines("-draft") == ["not words: draft"])
        #expect(lines("tea OR -draft") == ["words: tea | -draft"])
        // A minus on its own, or in quotes, is text.
        #expect(query(Line(kind: .words, typed: "- 5")) == "\"- 5\"")
        #expect(query(Line(kind: .words, typed: "-")) == "\"-\"")
        #expect(query(Line(kind: .words, typed: "\"-draft\"")) == "\"-draft\"")
        #expect(query(Line(kind: .subject, typed: "-draft")) == "subject:\"-draft\"")
    }

    // MARK: Reading

    @Test func eachGroupIsALineOfItsKind() {
        #expect(lines("from:ana@example.com OR from:Ben subject:\"your order\" subject:may to:me tea OR \"green tea\" -ad -\"last chance\" has:attachment") == [
            "from: ana@example.com | Ben", "subject: your order", "subject: may", "to: me", "words: tea | green tea", "attachment: ", "not words: ad | last chance",
        ])
        #expect(lines("From:Ana AND SUBJECT:x") == ["from: Ana", "subject: x"])
        #expect(lines("from: \"\"").isEmpty)
        #expect(lines("has:attachment tea has:attachments") == ["attachment: ", "words: tea"])
        #expect(lines("cc:ana filename:a.pdf to:me OR cc:me") == ["cc: ana", "file: a.pdf", "recipient: me"])
    }

    @Test func theOnlyGroupOfSeveralKindsIsALineForEach() {
        let match = FilterMatch(query: "from:a OR subject:b OR from:c OR tea -d")
        #expect(match.any)
        #expect(said(match) == ["from: a | c", "subject: b", "words: tea", "not words: d"])
        #expect(match.query == "from:a OR from:c OR subject:b OR tea -d")
        #expect(!FilterMatch(query: "from:a OR from:b").any)
        // Beside more, or with what only the search says, it stays as it is.
        #expect(lines("from:a OR subject:b tea") == ["words: from:a | subject:b", "words: tea"])
        #expect(lines("from:a OR in:b") == ["words: from:a | in:b"])
    }

    @Test func whatIsLeftOutIsAnException() {
        #expect(lines("tea -from:x -subject:\"y z\" -has:attachment -in:x -from:w") == [
            "words: tea", "not from: x | w", "not subject: y z", "not attachment: ", "not words: in:x",
        ])
    }

    @Test func whatFitsNoLineIsKeptAsItsWords() {
        #expect(lines("newer_than:7d in:x") == ["words: newer_than:7d", "words: in:x"])
        #expect(lines("since:15 March 2026 tea") == ["words: since:15 March 2026", "words: tea"])
        #expect(lines("since:2026 tea") == ["words: since:2026", "words: tea"])
        #expect(lines("a OR -b") == ["words: a | -b"])
        #expect(lines("\"from:ana\"") == ["words: \"from:ana\""])
    }

    @Test(arguments: [
        "from:ana@example.com", "from:@example.com", "to:team@example.com", "subject:invoice", "from:a OR from:b", "subject:\"your order\" OR subject:receipt",
        "subject:invoice subject:may", "tea OR \"green tea\"", "-ad", "-\"last chance\" -ad", "newer_than:7d", "in:x", "in:\"My folder\"",
        "from:a OR subject:b", "-from:x", "a OR -b", "subject:café from:José", "\"from:ana\"", "\"-20%\"", "since:15 March 2026 tea",
        "from:a has:attachment", "cc:\"Ana Ray\" OR bcc:ben", "is:unread category:promotions", "見積書 OR 請求書",
    ])
    func aSearchReadsBackTheSame(_ query: String) {
        #expect(FilterMatch(query: query).query == query)
    }

    @Test func aFilterLeftAsItWasKeepsItsOwnWords() {
        let account = Account(Fixture.gmail)
        let query = "has:attachment  From:ana -ad tea"
        let form = FilterForm(account: account, changing: MailFilter(id: "f", query: query, star: true))
        #expect(form.kept.query == query)
        form.add(.to)
        #expect(form.kept.query == query)
        form.match.lines[form.match.lines.count - 1].typed = "me"
        #expect(form.kept.query == "has:attachment from:ana tea to:me -ad")
        // So does a rule.
        let rule = MailRule(when: [RuleCondition(field: .words, how: .has, values: ["tea  milk"]), RuleCondition(field: .body, how: .has, values: ["x"])])
        let ruled = FilterForm(account: account, changing: MailFilter(id: "f", query: "", rule: rule, star: true))
        #expect(ruled.kept.rule == rule)
        #expect(ruled.filter(known: []).rule == rule)
    }

    // MARK: The subject's words

    @Test func wordsPickedAreOnePhraseOfTheSubject() {
        let words = SubjectWords("Re: Fwd: Your order #42 has shipped, at last!")
        #expect(words.words == ["Your", "order", "42", "has", "shipped", "at", "last"])
        var values = words.tapping(4, values: ["other"])
        #expect(values == ["other", "shipped"])
        values = words.tapping(3, values: values)
        #expect(values == ["other", "has shipped"])
        // Up to a word further off, all between; punctuation inside stays.
        values = words.tapping(5, values: values)
        #expect(values == ["other", "has shipped, at"])
        values = words.tapping(1, values: values)
        #expect(values == ["other", "order #42 has shipped, at"])
        values = words.tapping(1, values: values)
        #expect(values == ["other", "42 has shipped, at"])
        values = words.tapping(5, values: values)
        #expect(values == ["other", "42 has shipped"])
        values = words.tapping(3, values: values)
        #expect(values == ["other", "has"])
        values = words.tapping(3, values: values)
        #expect(values == ["other"])
    }

    @Test func wordsPickedNeverCrossAQuotationMark() {
        let words = SubjectWords("Your 5\"screen \"big sale\" now")
        #expect(words.words == ["Your", "5", "screen", "big", "sale", "now"])
        #expect(words.tapping(1, values: ["Your"]) == ["Your 5"])
        // The search cannot have the mark: the word tapped is then the only one.
        #expect(words.tapping(2, values: ["Your 5"]) == ["screen"])
        #expect(words.tapping(3, values: ["other", "screen"]) == ["other", "big"])
        #expect(words.tapping(4, values: ["big"]) == ["big sale"])
        #expect(words.tapping(0, values: ["big sale"]) == ["Your"])
    }

    @Test func aSubjectWithoutSpacesIsSplitByItsLanguage() {
        let words = SubjectWords("請求書のお知らせ")
        #expect(words.words.count > 1)
        #expect(words.words.joined() == "請求書のお知らせ")
        #expect(words.text(0...(words.words.count - 1)) == "請求書のお知らせ")
        #expect(SubjectWords("Re: ").isEmpty)
        #expect(SubjectWords("***").isEmpty)
    }

    // MARK: In words

    @Test func aRowSaysWhatAFilterIs() {
        func title(_ query: String, _ rule: MailRule? = nil) -> String { FilterWords.title(MailFilter(id: "f", query: query, rule: rule)) }
        #expect(title("from:ana OR from:ben subject:invoice has:attachment \"green tea\" OR milk") == "From ana or ben, Subject invoice, Has an attachment, green tea or milk")
        #expect(title("from:ana OR subject:tea -from:ben -milk") == "From ana or Subject tea, except From ben or milk")
        #expect(title("-from:ben") == "Everything except From ben")
        let rule = MailRule(when: [RuleCondition(field: .subject, how: .pattern, values: [#"#\d+"#]), RuleCondition(field: .from, how: .at, values: ["example.com"])])
        #expect(title("", rule) == #"Subject matches pattern #\d+, From is at example.com"#)
        let filter = MailFilter(id: "f", query: "x", archive: true, markRead: true, star: true, labelIds: ["L1", "gone"])
        #expect(FilterWords.does(filter, names: ["L1": "Finance"]) == "Skip the inbox, mark as read, star it, label Finance")
        #expect(FilterWords.does(MailFilter(id: "f", query: "x", moveTo: "L1"), names: ["L1": "Trips"]) == "Move to Trips")
        #expect(FilterWords.does(MailFilter(id: "f", query: "x", trash: true), names: [:]) == "Move to Trash")
    }
}
