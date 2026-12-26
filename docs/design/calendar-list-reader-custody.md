# Calendar list reader custody

The Calendar Catalog declares the fixed `calendars` schema and candidate key.
The request codec supplies the HTTPS request target. The response codec checks
every declared cell and supplies the row wire, row keys and next cursor. An
omitted `items` field is an empty page. Missing cells, explicit nulls, wrong
response kinds and deleted entries fail before any Result is published.

The CLI and Node Host use the same MoonBit reader. That reader tracks the page
position, remaining requests and rows, seen keys and seen cursors. It charges
the provider body to the original RowRun and lends the corresponding charge to
either the page receiver or the retry observation. The provider cursor remains
opaque and is encoded in the exact next request target. A throttled reply can
be retried within the original request, transfer and expiry bounds. Repeating
a cursor, exceeding a bound or duplicating a key prevents capture.

The installed `actql-installed-calendar-source/0.1` profile selects the
Calendar Catalog and its Site settings. The adopted Site references the
credential signing key, public key, bearer file and optional TLS CA. The
Host resolves the credential once at the first authorized request and retains
it until the original transport returns. Native lends libcurl and Node lends
its Undici transport. Both receive the exact target, admitted CA bytes and a
current-authority guard immediately before physical entry.

Installed HTTP Sources declare the shared limits as `maxRows`, `maxPages`,
`maxRequests`, `perPage`, `maxResponseBytes`, `maxTotalResponseBytes`,
`maxNodes`, `maxDepth`, `maxValueNodes`, `maxValueTextBytes`,
`maxDeclarationBytes`, `maxDeclarationNodes` and `maxSecretBytes`.
Requests with a body also require `maxRequestBytes`. An omitted `maxCaBytes`
uses the size of the adopted CA file. An operation that reads metadata has a
separate resource in the profile's `metadataResources` map, keyed by the
operation name. The Host authorizes that resource at each physical request.

An operator can set `"resourceClassifications": {"calendars": "internal"}`
in the adopted Site document. An omitted resource keeps its connector
classification. Calendar's `calendars` resource defaults to `unknown`, which
prevents its rows from being sent to a Model. Site policy can strengthen a
known classification. The Host binds the resulting policy to the Source
View CID when it issues the declaration. Existing publications keep their
original View and policy CIDs when read again. The Host refuses to read a saved
publication whose classification fails the adopted Site policy.

The original Run Journal retains one signed credential grant for the Source's
selected dispatch and a separate use for each request. The use record holds its
exact encoded target. The Account is checked at claim, at physical entry and
before the response is disclosed. Read, request, page and transfer ceilings
come from the admitted profile and Run budget. A closed or lost response
does not create a fresh right to send the same use.

The Host returns the original transport and RowRun before finalizing a failed
capture. Physical return does not turn a lost response into an observed
outcome. A successful Run publishes the existing named Result and a cold
reader observes that retained Result through the normal Run Journal.

## Free/busy request and complete response

The same Calendar Catalog owns `calendar.free_busy`'s fixed three columns:
`calendar_id` is a non-null string, `start` and `end` are non-null Common
timestamps, and the relation has no candidate key. `prepare_calendar_free_busy_query`
snapshots the original ordered calendar IDs and canonical query window. Its
private constructor issues a bounded vendor request, not a Source, Account,
Credential, egress permission or execution grant. It neither expands a group
nor infers a calendar identity from the returned values. The request explicitly
asks for UTC and at most the vendor's 50-calendar expansion limit. The Google
[free/busy protocol](https://developers.google.com/workspace/calendar/api/v3/reference/freebusy/query)
defines the POST body, response calendar map and inclusive-start/exclusive-end
busy intervals. A physical caller must still select the registered operation
and original separately authorized Credential use.

`project_calendar_free_busy` admits the complete bounded original response
before returning any page. Its echoed window must denote the requested
instants. The calendar map must contain exactly the original selected IDs:
missing, additional or substituted calendars, group expansion, and any
calendar-level error refuse the complete page rather than publish partial
availability. An omitted empty `busy` array means no busy intervals; explicit
null and malformed arrays do not. Every interval is checked before a selected
projection. Calendar order follows the original selection and each busy
occurrence is retained; no deduplication, sorting, clipping or key is invented.

The vendor RFC3339 reader admits explicit offsets and exact fractional seconds,
then uses existing Common timestamp conversion to represent the same UTC
instant. It rejects invalid dates, unknown `-00:00` offsets and instants that
cannot be represented by the current exact timestamp contract, including
nonzero precision beyond nanoseconds. Canonical UTC output retains three to nine
fractional digits, preserving finer instants without millisecond projection. It does not round, use a local time zone, or
change the general language's temporal semantics. A page retains the same
opaque query and original response digest; physical equality of that query is
available separately from byte-equal query content. Neither equality nor the
digest is an authority or source-capture receipt.

The query retains its ID array, window strings and emitted request string.
Projection overlaps the original bytes, parser tree, admitted cursor tree,
normalized timestamp strings, temporary cell cursors, checked row cells, page
and original query. Emission adds a bounded writer/output; bridge metadata adds
its small projection. Every retained cell occurrence consumes the explicit
value node/text allowances, including repeated IDs. Request, response, parser,
calendar count, row count and output ceilings remain separate. These local
ceilings do not adopt a normal numerical profile, fund an existing Ledger or
measure native/RSS use.

The synchronous Catalog checks request and response correspondence, precision,
errors and budgets in `free_busy_wbtest.mbt`. Physical transport and retirement
belong to the installed Host when this Source is registered.

## Planned free/busy Source

The Host will bind `calendar:free_busy:query` to `POST /calendar/v3/freeBusy`
and lend the exact selected calendars, time window and Credential to the
Catalog query. The Account must still authorize the same operation before
send and after awaits. The shared Reader must charge the complete response,
then pass the checked relation to its original RowRun. The relation has no
candidate key and preserves repeated intervals. A per-calendar error,
foreign window, malformed response or row limit prevents publication.

A lost reply leaves the original Credential use unresolved without another
POST. The original Host must return the physical transport and confirm its
retirement. The published acceptance still needs service-account token
exchange, normal capacity, and the packaged CLI and SDK entry points.

## Invitation response request data

The Calendar provider response constructor consumes the complete selected
event body and the caller's original calendar, event, participant and request
marker. It retains the exact target text and etag. Missing or null prior
attendee responses remain unknown observations; setting a new explicit response
does not fabricate their previous values. A projected Source row is not a
substitute for this original target observation.

Its participant-only PATCH contains one exact attendee email and response,
`attendeesOmitted: true`, and the original marker in the private
`actql_request` property. It does not reconstruct unrelated attendee or event
fields. Incomplete attendee observations, ambiguous/missing participants and
markers that would be truncated refuse. The provider's `self` flag and equal
target DATA do not issue connected-Account, scope or permission evidence.

The actual caller must retain the scoped read and approved version, bind the
participant to the connected Account, recheck current decisions and use the
same original request and etag condition. Preparing DATA performs no write,
claim, confirmation or cleanup acknowledgement. Native move/delete retain
their separate evidence contracts; this constructor implements neither.

Parser and encoder limits bound construction work only. Original response
bytes, admitted cursor, retained target text, request body, typed input and
caller evidence may overlap and need complete parent/failed-child backing
before normal use. Encoder failure cancels only its own partial output; it
creates no new resource owner or capacity. Actual dispatch, provider outcome,
Unknown handling and cold request restoration remain caller obligations.
