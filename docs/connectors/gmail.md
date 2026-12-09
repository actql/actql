# Gmail

The installed Source reads threads and lists labels. Features marked ○ are
[planned](../reference/status.md#status-by-environment).

A Program can read customer correspondence and use a model to draft a
reply. ○ Independent message, draft, and attachment reads and mailbox
writes are planned, including sending an approved reply.

## Sources

- ○ `gmail.messages` — messages in the mailbox: `id`, `thread_id`, `from`,
  `to`, `cc`, `subject`, `date`, `snippet`, `body_text` (the plain-text body),
  `labels` (an array), `has_attachments`, `history_id`. Key `id`. Filter by
  date, label, sender or subject; the Connector does not read an entire
  mailbox.
- `gmail.threads` — threads: `id`, `subject`, `message_count`,
  `last_message_date`, `labels`. Key `id`.
- `gmail.labels` — the mailbox's labels: `id`, `name`, `type`. Key `id`.
- ○ `gmail.drafts` — drafts: `id`, `message_id`, `to`, `subject`, `body_text`,
  `updated`. Key `id`.
- ○ `gmail.attachments` — one row per attachment: `resource`, `version`,
  `message_id`, `attachment_id`, `filename`, `media_type`, `size`. Key
  (`message_id`, `attachment_id`). This is the listing; it downloads nothing.
- ○ `gmail.contents` — the content of attachments: `resource`, `version`,
  `media_type` and `content`, a `content_ref`. Join it on `resource` and
  `version` from `gmail.attachments`; the Connector downloads only the
  attachments the join names.

## Types

| Gmail | ActQL | Notes |
| --- | --- | --- |
| `id`, `threadId`, `historyId`, `attachmentId` | `string` | Stable identifiers. |
| RFC 2822 `Date` header, `internalDate` | `timestamp` | Parsed to UTC; a malformed header falls back to `internalDate`. |
| `From`, `To`, `Cc` | `string`, `array<string>` | Addresses as written in the header; `to` and `cc` are arrays. |
| `labelIds` | `array<string>` | Label ids, not names; join `gmail.labels` for names. |
| Body | `string` (`body_text`) | The plain-text part; HTML-only mail is converted to text. |
| Attachment bytes | `content_ref` with `media_type` | Through `gmail.contents`. |
| `sizeEstimate`, attachment `size` | `int64` | |

Writes convert in the other direction with the same rules.

## Effects and operations

Record Effects write by key:

- ○ **update** — `EFFECT UPDATE gmail.messages ID id SET (labels = …)` adds and
  removes labels; `labels` is the complete set after the change.
- ○ **delete** — `EFFECT DELETE gmail.messages ID id` moves the message to the
  trash, where the mailbox's trash policy applies; `gmail.purge` below deletes
  it permanently.
- ○ **insert** — `EFFECT INSERT gmail.drafts (to, subject, body) VALUES (…)`
  creates a draft without sending it.

`id` is Gmail's message id and identifies exactly one message in the
mailbox.

Tables and content:

- ○ **attach** — `EFFECT STORE gmail.attachments SET (draft = draft_id, filename = …, content = content)`
  attaches the row's `content` (from `SERIALIZE` or a `contents` source) to a
  draft.

Operations — sending is an operation, not a record write:

- ○ **send** — `EFFECT COMMAND gmail.send ID key INPUT (to = …, subject = …, body = …)`.
- ○ **reply** — `EFFECT COMMAND gmail.reply ID key INPUT (in_reply_to = message_id, body = …)`
  replies to the visible participants within the thread, using the
  [recipient and threading rules below](#reply-recipients-and-threading).
- ○ **forward** — `EFFECT COMMAND gmail.forward ID key INPUT (message = message_id, to = …[, body = …])`,
  using the [content and addressing rules below](#forward-content-and-addressing).
- ○ **purge** — `EFFECT COMMAND gmail.purge TARGET message_id ID key` deletes a
  message permanently, bypassing the trash. It needs the full `mail.google.com`
  scope and is `applied` once Gmail confirms the deletion.

Send, reply and forward act on the connection's mailbox, so they take no `TARGET`; purge names the message as its `TARGET`. `ID` is
the row's key and identifies each send in the Preview and the status; it is
not the recipient. Send, reply and forward end `applied` when Gmail confirms
the original message submission. This completes the submission Command; it does
not mean the message was delivered or read. In the common
[Effect outcome contract](../spec/execution.md#reconciliation), `accepted` is
reserved for a pending provider operation with a genuine OperationRef and its
status and reconciliation contracts. A Gmail message ID or thread ID is not
such an operation handle. An unproved response loss remains `unknown`, with no
automatic resend. Nothing is sent until the approved Effect is applied.

### Reply recipients and threading

`gmail.reply` preserves the visible conversation participants rather than
choosing recipients from message text or a new lookup. From the same captured
original message, form `To` from `Reply-To` when that header is present, otherwise
`From`, followed by the original `To` addresses. Form `Cc` from the original
`Cc` addresses. Preserve that order and each first retained address's display
form; remove duplicate mailboxes across `To` then `Cc`. Never copy original
`Bcc` recipients, infer hidden recipients, or substitute `Sender`, `Return-Path`
or delivery headers for the reply destination. A malformed present `Reply-To`
does not silently fall back to `From`.

Compare parsed mailbox local parts case-sensitively, accounting for equivalent
quoted forms, and domains case-insensitively. Do not infer Gmail dot, plus,
local-part case or account-alias equivalence. Remove the configured mailbox
from both destination lists when at least one other destination remains. If
it is the only destination, retain it: a deliberate reply to oneself is valid.
Only the configured mailbox is known to be self; no alias lookup or guessed
mailbox identity is implied.

Keep the original `Subject` value without adding a `Re:` prefix, use its exact
Gmail `threadId`, and construct `In-Reply-To` and `References` from its original
message identifiers under
[RFC 5322, section 3.6.4](https://www.rfc-editor.org/rfc/rfc5322.html#section-3.6.4).
Gmail requires the matching subject, thread ID and compliant reference headers
to join the thread; a missing original needed for that correspondence cannot
be invented. The complete derived destinations, subject and body belong in
the same targeted Preview and approved immutable request. Header data confers
no send authority, and changed originals require the existing current and
correspondence checks. This recipient rule does not change submission outcomes
or permit a resend after response loss.

### Forward content and addressing

`gmail.forward` creates a new message from the configured mailbox to exactly
the explicit `to` input, using the same address rules as `gmail.send`. Do not
import the original message's `To`, `Cc`, `Bcc`, reply destinations, message ID
or threading headers into the outgoing envelope, and do not supply its Gmail
`threadId` to force a reply. The new subject is `Fwd: ` followed by the original
logical Subject value; a missing or empty original Subject produces `Fwd:`.
Do not strip existing prefixes or rewrite the original value.

Carry the complete original message as an encapsulated message part inside
`multipart/mixed`, preserving the whole-message octets after Gmail's `raw`
base64url decoding. This retains its original headers, MIME structure, body
alternatives, inline parts and attachments. Use `message/rfc822`, or
`message/global` for an internationalized original under
[RFC 6532](https://www.rfc-editor.org/rfc/rfc6532.html#section-3.7), with the
applicable MIME transfer encoding. The Gmail API's outer base64url transport
is a separate encoding layer. Original headers inside this part are content,
not outgoing destinations or authority. Do not substitute `body_text`, an
HTML-to-text projection, a snippet or an attachment listing for the message.

When `body` is present, put its exact logical text in a separate UTF-8
`text/plain` part before the original message. When absent, omit that note part;
an explicitly empty note remains present. Do not insert the note into the
original MIME body, flatten its parts or drop attachments. MIME boundaries
must not collide with the retained content. The ordered multipart and
encapsulation rules follow
[RFC 2046](https://www.rfc-editor.org/rfc/rfc2046.html#section-5.2).

Capture the complete message from the same original mailbox/message and check
its identity, version and currentness through the existing read owner. The
bounded read, original bytes, note, MIME construction and encoded request must
be backed before construction and sending. Missing, foreign, incomplete or
over-budget material refuses; it never becomes a partial forward. The targeted
Preview and approved immutable request bind the destinations, derived subject,
note and complete original message content, including its headers and nested
attachments. A metadata row alone does not supply that content or read authority.

The existing submission, approval and reconciliation rules above remain in
force. Put this request's original marker in the new message's outer header;
a marker inside the forwarded content is not evidence of this submission.

## Setup

```json
"gmail": {
  "connector": "gmail",
  "mailbox": "support@acme.com",
  "credentials": {
    "service_account": {"env": "GOOGLE_SERVICE_ACCOUNT_JSON"},
    "delegate": "support@acme.com"
  }
}
```

For a Google Workspace mailbox, grant the service account domain-wide
delegation for the `gmail.readonly` scope (reading), `gmail.modify`
(labels, trash, drafts) and `gmail.send` (sending), and set `delegate` to the
mailbox. For a single account, an OAuth refresh token with the same scopes can
be supplied instead. On ActQL Cloud, hosted OAuth signs the mailbox in
without a service account; the same scopes are requested.

## Capabilities and pushdown

| Operation | Pushed down when |
| --- | --- |
| Projection | Always; the Connector requests only the message parts the Program's columns need (metadata only when no body column is used). |
| `WHERE` | The predicate uses `from`, `to`, `subject`, `labels`, `date` or `has_attachments` with `=`, `IN`, `<`, `>`, `LIKE 'word%'` — what Gmail's search syntax expresses exactly. Body-text predicates and anything else run on the Host, and a mixed predicate is split with the residual evaluated by the Host. |
| `ORDER BY`, `LIMIT` | `ORDER BY date DESC` only, which is Gmail's own order; other orders run on the Host. |
| `AGGREGATE`, `JOIN` | Never; both run on the Host. |

`explain` shows the read with Site `connector:gmail` and Engine `Gmail
search`.

## Preview and reconciliation

○ This section describes the planned write lifecycle.

**Preview.** Label changes and trashing are `full_diff`: the Connector reads
the message, records its current labels and `history_id`, and the Preview
shows current and new label sets. The approved internal request retains that
original version guard. Immediately before sending, an authorized read of the
same message must still match the original `history_id` and before state. A
mismatch refuses without sending and makes the item `failed` with `conflict`.
The Connector uses the fixed approved mutation; it does not recompute it from
the newly read labels.

This is an observed-version check, not an atomic provider compare-and-swap.
The documented `messages.modify` body has label deltas, not a `historyId`
precondition; `messages.trash` has an empty body. Do not insert a fictitious
history field or assume an undocumented `If-Match` guarantee. The Connector must
advertise the remaining race between the read and mutation before dispatch,
under the common mutation-capability rules. A caller requiring atomic target
version enforcement must refuse this route unless a qualified provider
conditional operation supplies it. A successful pre-send read cannot certify
that stronger capability or accept business risk on the caller's behalf.

After a possible send, only an authentic complete response correlated with the
same request, scoped target and approved postcondition can support `applied`
through the existing claim and Outcome Receipt owner. A status alone does not
prove it. If additional confirmation is needed, its actual read must be
authorized and backed; it is not an implicit read grant. A partial, mismatched
or lost response preserves uncertainty rather than becoming a conflict claiming
that no mutation occurred. Trashing confirms the declared trash transition,
not permanent deletion. No asynchronous OperationRef is invented.

Draft creation and attachments are `targeted` (the draft's
recipients, subject, body and the attachment's name, media type and size).
Sends, replies and forwards are `targeted`: the Preview lists every message
that would go out — recipients, subject and body — and nothing is sent until
it is approved.

**Reconciliation.** Sending is not idempotent. Before sending, the Connector
puts the request's marker in an `X-ActQL-Request` header of the message; a
lost reply is reconciled by searching the Sent label for **that header**. A
sent message with the same recipients and text but no marker is not evidence.
Label changes and trashing leave no marker Gmail stores, so a lost reply to
one of them stays `unknown`; a moved `history_id` or the new label set alone
is not evidence. Draft creation
is reconciled by listing drafts for the marker in the draft's headers. When
none of this settles the outcome, the item stays `unknown` and nothing is
re-sent.

## Limits and cost

- Gmail limits sends per day per account (lower for new accounts). A Program
  that would exceed it fails before sending anything.
- The API applies per-user quota units per second; the Connector paces within
  them, and a read that would exceed the Program's row limit stops with an
  error rather than a partial result.
- Attachments count against the Program's byte limit; an attachment larger
  than what remains is refused, not truncated. Messages themselves are capped
  by Gmail at 25 MB including attachments.
- The `body_text` Source projection is plain text; HTML-only mail is converted,
  which drops formatting and inline images. This projection does not supply
  the complete message required by [forward](#forward-content-and-addressing).

## Example

Unanswered support mail from the last day:

```sql
FROM gmail.threads
|> WHERE 'INBOX' IN UNNEST(labels) AND message_count = 1
     AND last_message_date >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
|> SELECT id, subject, last_message_date
|> ORDER BY last_message_date;
```

○ Draft a reply to each with a model and send it:

```sql
FROM gmail.messages
|> WHERE 'INBOX' IN UNNEST(labels) AND 'UNANSWERED' IN UNNEST(labels)
|> INFER `model-task:support-reply.v1` INPUT (subject, body_text) AS d
|> WHERE d.outcome = 'ok' AND d.value.confidence = 'high'
|> EFFECT COMMAND gmail.reply ID id INPUT (in_reply_to = id, body = d.value.text);
```

Policy for a mailbox typically delegates every send to a person, so the Run
stops at a Checkpoint with the exact replies.

○ Pass the PDF invoices customers mailed in to a model:

```sql
FROM gmail.attachments AS a
|> WHERE a.media_type = 'application/pdf'
|> JOIN gmail.contents AS c ON a.resource = c.resource AND a.version = c.version
|> INFER `model-task:invoice-fields.v1` INPUT (document = c.content) AS inv
|> WHERE inv.outcome = 'ok'
|> SELECT a.message_id, a.filename, inv.value.supplier, inv.value.total;
```
