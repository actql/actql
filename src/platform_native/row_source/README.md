# Native relation-file capture component

## Target file I/O

`prepare_native_relation_file_target_io` retains one original physical child
for a selected record-file read or checked update. It borrows the prepared
provider's original declaration, contract and path, then admits the whole
received document before projecting a row. The returned snapshot contains the
complete canonical before-row and its original version. An update re-reads the
latest file under its same-path lock and uses Common's existing typed replacement
function. A stale row version refuses before staging or mutation.

The installing Host must supply original Account read authorization, the durable
Effect write claim, same-operation byte accounting and all constructor backing
before advancing this child. This low-level component supplies none of those.
Opening requires an entered original Native read context. Each chunk returns to
the caller before a separate projection step, with cumulative received bytes
still observable on failure. Submitted replacement bytes remain consumed if a
later write or directory sync fails. Such a failure keeps the same child and
never opens a retry entrance or reports a successful snapshot.

Ready means the selected I/O and projection completed, not that its physical
children retired. The caller must retain and close the same child before
retiring its operation and Native frame. Cleanup retires the original Writer,
Reader, lock and Root, including failed constructors, and then discards row,
target and raw-document originals. It never removes an already replaced target
or substitutes physical cleanup for a business outcome or Journal acknowledgement.

This package connects one actually observed Native file to the existing Common
RowAcquisition or whole-Source RowInputAcquisition/RowRun owners. It is a component for trusted Host assembly, not an
installed Source or mock profile. It does not enable the CLI, select an Account,
issue a journal/permission decision, or establish full mock workflow support.

Saved updates can use `prepare_native_relation_file_target_update_io` with a
staged response constructor. The general `prepare_native_relation_file_target_io`
still refuses update plus `before_response`. The staged entrance uses the same
physical child: its initial metadata observation supplies the actual size before
any lock, Reader or body allocation. The constructor callback backs the complete
simultaneous document, changes, Writer and failed-child inventory; it grants no
Account, claim or filesystem authority. After the callback the child acquires its
original same-path lock, reobserves the generation and size, and performs the
unchanged typed original-row version and replacement checks. No counting-only
payload read or second parser is introduced. Refusal retains the same partial
Root, observation or lock for original cleanup.

`native_relation_file_target_update_construction` reuses the original prepared
Contract and parser/projection inventories. The existing closed Text projection
law can use actual response bytes and retained changes; other Contracts keep
full output bounds. The original policy guards remain unchanged at admission.
Its Native contiguous estimate comes from representation families and Native
layout, independently of logical R/E. Returned ACK bodies continue to cohold
with reconstruction material and later rows until their actual retirement.

The caller supplies the original InstalledArenaHost and retained execution,
checks its own declaration/path authorization, and enters that same physical
execution before preparation or advancement. The component borrows only that
execution's original Ledger. It accepts no arbitrary Ledger or caller permission
callback. Caller-supplied declarations, acquisitions, strings and limits must
already be retained and funded by their original owners.

Preparation checks the declaration/requirement/acquisition originals (or the
whole-Source acquisition's stored original declaration), reserves
metadata before copying paths or parsing mapping originals, and reserves the
complete transport/document overlap before opening the Root or receiving bytes.
The transport spends its original attempt before opening the Root, uses an actual
Root observation and Reader, and charges every received chunk once into the same
original cumulative ticket. Cancellation cannot refund a received prefix, and
zero-byte operations still consume their attempt. It verifies the same
observation after reading and closes the Reader before the Root. The completed
ticket must match the exact document length at admission; no chunk
ticket or copied byte count replaces that original. Common owns typed projection,
query execution, captured Source and the supplied original relation Read.
Whole Source input consumes the same response ticket before nominal/schema
checks and funds its real typed input through the existing RowRun owner. It
never fabricates a Query requirement, replaces the Native execution Ledger or
refunds received bytes. Listing uses its separate same-Plan entrance below.
Content and current Account authorization remain separate existing obligations;
the ordinary row entrance does not supply them.

Call `advance` with a positive quantum while the original execution is entered.
A completed `capture` borrows the same result, not a detached copy. A construction
or advancement failure retains its first issue and acquired owner for cleanup.
Retain that carrier and call `retry_cleanup`, or call the owner's `close`, under
the same normal or cleanup execution scope until cleanup acknowledges success.
Failed closes are not retirement acknowledgements. Captures and original Reads
become unavailable after close. Drop every escaped owner, failure, capture, Read
and Read-allocated diagnostic/usage alias before retiring the physical execution
and then its domain. A successful logical close alone does not retire those
physical aliases.

The default quote retains the whole declared peak until final RowRun cleanup.
An installed prepared provider may instead select received-byte construction
backing once at preparation. Transport buffers and all original page, work,
chunk and attempt guards remain unchanged. Before parsing a completed charged
response, this mode grows the SAME original reservation to the complete
simultaneous constructor extent. A failed grow refuses admission; received work
is not refunded and prior Source outputs remain retained. The response length
is measured from the original charged Bytes, never an announced length.

Raw parser backing uses that measured length. Parser/index arrays grow from
observed tokens, so received bytes also bound their node/container count. Typed projection keeps its full
declared envelope except for closed Text-only rows, whose cumulative text bound
uses the canonical NFC output inventory and JSON escaping bound, plus the
received-node bound and the whole declared field frontier. Original policy
guards remain at parsing and projection. Listing output
writers retain their full original allowance. Numeric, reference and nested
Contracts do not acquire a byte-length projection shortcut. The successful grown
peak remains held through the same final cleanup.

The quote combines the
Common constructor inventories, a documented managed-control census, checked
path/buffer/diagnostic extents and the filesystem's actual compiled `sizeof`
facts, including observation and acquisition objects. It is a logical accounting
recipe, not a measured heap bound or a new funding/profile issuer. The original
Native domain independently enforces physical allocation.

## Keyed file Content DATA

`project_native_relation_file_content_bytes` consumes an admitted original
physical document and the Source's selected file roles. The Source must resolve
the keyed request's nominal ResourceRef to its original identity first. The
projection checks the same full-row version definition as listing, measures
UTF-8 length before allocating the returned bytes, and preserves Unicode, line
endings and empty content. A reused authored version label cannot conceal a
changed row. Temporary typed row/document projections retire on either outcome;
the original response and returned bytes stay in their caller's custody.

The companion construction inventory counts this projection, before-wire and
version writers, control carriers and output buffer. Raw response, physical
Reader, Store construction and failed-child overlap require their separate
same-parent backing. This entry supplies no ContentRef, Store persistence,
keyed-request completion, authorization or physical cleanup acknowledgement.
Only the existing checked capture/Store/ReferenceIssuer connection may turn the
returned DATA into an admitted ContentRef.

## Original keyed Content Store connection

The keyed capture entrance may retain one `NativeRelationFileContentInput`
containing the original keyed acquisition, request, compiled Run and publication
Definition, Store and Source role selection. Its pure correspondence check
compares those original objects without another current callback. A copied
selection or equal-looking request cannot replace them.

The same file-capture owner resolves the nominal Resource, reads its actual
file, projects content bytes and version, and retains the Store child before
persistence. Only the Store's original persist/confirm sequence permits the
run-bound issuer to return a nominal ContentRef. The returned keyed page carries
that reference, not a synthetic String. Original row response admission still
checks the same request and cumulative charged ticket. This path supplies no
Account, provider permission, Model result or Effect write authority.

The original metadata reservation covers simultaneous file parsing, content
projection, Store construction, confirmation and reference/page output. Before
the Store child exists, its constructor is not pre-reserved as a retained child.
After the original candidate exists, the Source grows that SAME byte-only token
to cover the actual Store record and all simultaneous Source/Content backing,
then prepares and retains the child before any I/O. This creates no send attempt
or transfer allowance, and returns no earlier backing as phase credit. Failure and
reentrant close retain the actual Store/reader children. Close returns their
original duties before settling the token; logical completion is not physical
cleanup. The installing caller remains responsible for retiring escaped aliases,
leaving the actual Native execution frame, and then retiring the SAME Run.

## Caller preparation inventory

`native_relation_file_caller_preparation_inventory` describes the allocations
before Source's metadata token exists: one original mapping construction, its
quote evaluators, bounded Contract walks, validation and refusal carriers. It
uses the exact selection and page limits. It excludes the later Source-owned
mapping, transport and retained payload, and excludes the caller's arena borrow
and Resource reservation constructors. Those have separate owners.

The companion evaluation inventory describes the query's own construction,
which must be funded before evaluating that query. Neither function issues
capacity, authorization or an installation original. For the accepted minimum,
the diagnostic page (8192 bytes, 512 nodes, depth 8, two rows, one path item),
and the maximum accepted page/path shape, the independently authored full
caller totals are 223595, 23285582 and 299753774 logical bytes. The larger bound
does not imply that any installed envelope can admit it.

## Managed reads

The installed File reader borrows the selected Query or Whole acquisition.
The Host owns the physical read, response accounting, RowRun capture and
cleanup. The provider projects the selected document into typed rows.
Keyed Content retains the original lookup and its Store child.

## Declared file listing projection

`project_native_relation_file_listing_page` converts one original admitted
physical document using the same prepared provider's schema and field roles.
It asks the original Source to issue each observed identity's ResourceRef;
neither physical rows nor this converter supply reference authority. It requires
live nominal file references and fences document/row liveness after issuance.
The bounded writer emits only the public listing fields and terminal page
tokens. It never exposes inline physical content as a synthetic ContentRef.
Versions bind the declared label to the original complete typed row digest,
using the same canonical two-field preimage as the declared Node file supplier.
The fixed 113-byte preimage expansion is distinct from the raw-body limit.

The caller composes `native_relation_file_listing_construction_inventory` with
its same-parent original document/provider and Source-issuer inventory BEFORE
construction. The additional quote covers typed projection, co-held page and
row writers, row/version hashes, closed reference emission, one live row and
returned UTF8 bytes. It is quantity DATA, not a reservation or a physical bound.
Every temporary row mark and projection mark is cut on success or refusal;
the caller's raw document, response ticket, references and physical children
retain their original duties. A converter result is not a completed listing.

`prepare_native_relation_file_listing_provider` retains the public listing
declaration, separate physical provider, checked field roles and original
Source issuer/method. Construction invokes neither issuance nor currentness.
Its quote composes raw admission, one physical typed projection, listing
construction and transport. It does not add the ordinary provider quote again
and double-charge that same projection. The actual installing owner funds this
record and quote construction before calling it and retains the original issuer
and known-resource inventory through every later borrower.

The common File reader charges the physical document once and passes its
ticket to the resumable listing projection. The common capture driver
checks current authority after the last advance before handing off rows.

## Correlated Content read

`prepare_native_managed_relation_file_keyed_capture` consumes the original
managed keyed read/acquisition on the same Native execution Ledger. Its existing
capture owner reserves raw physical provider/decoder backing beside its metadata
before starting I/O; the keyed RowRun separately owns its checked response.
The original request attempt is debited before opening a file, including empty
and failed reads. Received chunks extend one original page ticket.

At `ContentReady`, `keyed_content_document` borrows the same admitted raw
physical document. The installing Source resolves its original nominal Resource
and version, funds exact-byte projection and Store custody, then verifies the
stored original before issuing its ContentRef. `complete_keyed_content_page`
requires that same document and continues the existing keyed RowRun with its
original issuer. Core admits the typed page/cardinality and retains the completed
keyed capture; derived reference wire is not charged as another physical read.
These ports do not supply the Source's missing constructor backing or issuer.

Keyed construction and retirement share one start-state word. A reentrant close
cannot acknowledge an unfinished constructor; the actual returned child is
retained before normal work or later cleanup. Entry checks the original current
parent, and internal post-callback handoffs use retained identity/state fences
instead of repeating that external current observation. Source/Store failure
keeps the original capture for child-first cleanup and never reacquires a request.

Completed automatic keyed Content retains the same RowRun, Store custody and
nominal ContentRef. In a later advance frame, after original Reader/Root, raw
document and keyed-page constructors have retired, the capture drops finished
local selection/provider/parser aliases and contracts both byte extents of its
SAME capacity reservation to the retained inventory. Common reference backing
remains until the Model input receipt; checked rows keep their own RowRun
reservation. Work/attempt/transfer history and durable Store quota are unchanged.
An unresolved child or failed contraction retains the original cleanup owner.


## Original lookup raw custody

The installed Native caller binds its original Host retention with
`bind_lookup_raw_retention` before the capture opens a file. After EOF and the
original generation/byte-ticket checks, this SAME capture retains the actual
raw Bytes and their digest. The `RawResponse` continuation runs before physical
JSON document admission, Content extraction or typed page admission.

`prepare_client_keyed_native_raw_response` reads the activation retained by the
SAME selected request, its checked response data policy and original Request
scope. It preserves the supplied retention's custody/time bounds, derives the
Source-specific effective retention envelope, and binds byte identity, call
slot, first attempt and original issuer. It does not acknowledge an attempt,
Journal entry, successful response or adopted page. Closed metadata and its
holding name are funded by the existing lookup reservation before construction.

The same adopted Read lends the Store its original private evidence key.
The `lookup_raw_content` and `lookup_raw_descriptor` purposes both bind the
admitted response CID. Each bounded content leaf uses the existing AES-GCM
operation. The file contains only ciphertext and keeps the exact response
length. The encrypted descriptor binds the original metadata and the ordered
nonce and tag of each leaf. Pending and retired rows hold only the holding ID.
A saved read must authenticate that descriptor, verify each leaf and check the
original byte count and digest before reporting custody. The Source transfers
the key loan to the Store child before I/O and retains the policy until close.

The Source grows its own original capacity reservation for the existing
`CapturedContentCustody` raw alternative before creating the Store child,
retains that child before persistence, verifies exact bytes and retires its
I/O before returning to document admission. Later Content construction includes
the co-held raw Store inventory; constructor retirement retains both actual
Store children and original raw bytes. No disk quota supplies this live backing.

Failed persistence/confirmation keeps the original child on this Source and
cannot produce a page or retry with another Request. Close reconciles the same
Store, retires both children and only then cuts raw metadata/retention/byte
aliases. The CLI stops lookup assembly without returning its reservation,
closes the original Source children, then reclaims lookup/prefix backing. A
borrowed `keyed_raw_response` is metadata of confirmed Store custody only; it is
not a page-adoption/event receipt, Result Artifact or renewed read permission.


Before first keyed dispatch, the installing CLI also calls
`prepare_client_keyed_native_left_identity` with the same selected typed export
limits. This borrows the prefix's original completed segment output and retains
one bounded logical preimage/schema receipt on the existing lookup reservation.
The preimage includes its `sort: relation` wrapper; row order and multiplicity
are preserved. Its producer is the checked output-contract CID feeding the
barrier's input port, distinct from the computation/fragment identity.

This work precedes the later Model Read claim. It neither re-executes the
prefix nor issues a Result Artifact, upstream observation or acquisition
completion. Source/derivation/scope admission is still needed to publish the
actual acquisition Relation. The original receipt is retained before later
failure, and its consumed scan work survives right-side identity and cleanup.
A final pure original-slot fence after callbacks preserves a first identity
returned during synchronous Source reentry. Lookup cleanup cancels the same
in-progress scan/receipt and cuts metadata before returning its backing; the
metadata token holds no strong lookup/Scope/Source backpointer.
