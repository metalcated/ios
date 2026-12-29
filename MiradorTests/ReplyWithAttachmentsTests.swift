import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// Reply with attachments: a reply that takes the message's own files along, from a row's
/// menu and a thread's More menu. No network.
@MainActor
struct ReplyWithAttachmentsTests {
    private func file(_ message: String, _ name: String, _ mime: String = "application/pdf") -> AttachmentInfo {
        AttachmentInfo(messageId: message, attachmentId: "a-\(name)", name: name, mime: mime, size: 4)
    }

    private func message(_ id: String, _ files: [AttachmentInfo] = [], draft: Bool = false) -> MailMessage {
        var message = MailMessage(
            key: id, from: MiradorCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: "<\(id)@example.com>",
            timestampMs: 1_800_000_000_000, snippet: "Friday?", blocks: [], text: "Friday at noon?", html: nil,
            attachments: files, unsubscribe: nil, authenticity: .unknown, ownCopy: false
        )
        message.draft = draft
        return message
    }

    private func answered(_ answer: Answer, _ messages: [MailMessage]) async throws -> (composer: Composer, engine: FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        engine.state.withLock {
            $0.threads["t1"] = MiradorCore.MailThread(id: "t1", messages: messages)
            $0.start = DraftStart(
                subject: "Re: Q4", to: ["ana@example.com"], cc: [], bcc: [], quoted: "On …, Ana wrote:", kept: [],
                reply: ReplyRef(threadId: "t1", messageId: "<m2@example.com>"), signature: nil, from: "ana@gmail.com"
            )
        }
        await app.startAnswer(answer, to: MailThread.ID(account: "g1", thread: "t1"))
        return (try #require(app.composer), engine)
    }

    @Test func itIsAReplyWithTheMessagesFiles() async throws {
        let (composer, engine) = try await answered(.replyWithAttachments, [
            message("m1", [file("m1", "old.pdf")]),
            message("m2", [file("m2", "plan.pdf"), file("m2", "invite.ics", "text/calendar")]),
        ])
        // To the engine a reply like any other, with the file and without the invitation.
        #expect(engine.calls.contains("startAnswer t1 reply"))
        #expect(composer.kind == .reply)
        #expect(composer.to == ["ana@example.com"])
        #expect(composer.kept.map(\.name) == ["plan.pdf"])
        #expect(composer.reply?.messageId == "<m2@example.com>")
        #expect(composer.notice == nil)
    }

    @Test func aPlainReplyTakesNone() async throws {
        let (composer, _) = try await answered(.reply, [message("m1", [file("m1", "plan.pdf")])])
        #expect(composer.kept.isEmpty)
    }

    @Test func itSaysWhenThereAreNone() async throws {
        let (composer, _) = try await answered(.replyWithAttachments, [message("m1")])
        #expect(composer.kept.isEmpty)
        #expect(composer.notice != nil)
    }

    @Test func theFilesAreThoseOfTheNewestMessageThatHasAny() {
        let first = message("m1", [file("m1", "first.pdf")])
        let second = message("m2", [file("m2", "second.pdf")])
        let thanks = message("m3")
        func names(_ messages: [MailMessage]) -> [String] { Answer.files(of: messages).map(\.name) }
        // "Thanks" answered after the file: the file, not every one before it.
        #expect(names([first, second, thanks]) == ["second.pdf"])
        #expect(names([first]) == ["first.pdf"])
        #expect(names([thanks]).isEmpty)
        #expect(names([]).isEmpty)
        // Not one still being written.
        #expect(names([first, message("m2", [file("m2", "second.pdf")], draft: true), thanks]) == ["first.pdf"])
    }

    @Test func aRowNotReadYetGoesByItsPaperclip() {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail]))
        func row(_ has: Bool?) -> Mirador.MailThread {
            Mirador.MailThread(
                id: .init(account: "g1", thread: "t9"), subject: "Q4", sender: nil, snippet: "", date: .now, messageCount: 1,
                hasAttachments: has
            )
        }
        #expect(app.hasFilesToAnswer(row(true)))
        #expect(!app.hasFilesToAnswer(row(false)))
        #expect(!app.hasFilesToAnswer(row(nil)))
    }
}
