import MiradorCore

/// How a thread is answered: the Thread screen's Reply, Reply all and Forward, and in its
/// More menu and a row's Forward as attachment (the latest message as it arrived, an `.eml`)
/// and Reply with attachments (a reply that takes the message's own files along, `files`).
nonisolated enum Answer: Hashable, Sendable {
    case reply, replyAll, forward, forwardAsAttachment, replyWithAttachments

    var kind: AnswerKind {
        switch self {
        case .reply, .replyWithAttachments: .reply
        case .replyAll: .replyAll
        case .forward: .forward
        case .forwardAsAttachment: .forwardAsAttachment
        }
    }

    /// The files Reply with attachments takes along (`messageWithFiles`).
    static func files(of messages: [MailMessage]) -> [AttachmentInfo] {
        guard let index = messageWithFiles(in: messages.map(Message.init)) else { return [] }
        return messages[index].attachments.filter { !CalendarInvite.isInvite(name: $0.name, mime: $0.mime) }
    }

    /// Whose files those are, of a thread's messages, oldest first: the latest's or, when it
    /// has none, the newest one's before it that has, as when someone answered "thanks" to the
    /// message with the file. A calendar invitation is no such file, being answered by itself,
    /// nor is what is on a draft or a message in Trash or Spam.
    static func messageWithFiles(in messages: [Message]) -> Int? {
        guard let latest = messages.last else { return nil }
        return messages.indices.last { index in
            let message = messages[index]
            guard index == messages.count - 1 || (!message.isDraft && message.bin == latest.bin) else { return false }
            return message.attachments.contains { !CalendarInvite.isInvite(name: $0.name, mime: $0.mime) }
        }
    }
}
