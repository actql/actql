///|
/// Wire version accepted by the JSON decoder.
pub const ACCOUNT_CONFIG_VERSION : String = "actql-execution-account-config/0.1"

///|
/// Historical wire-byte boundary, retained as compatibility DATA. Selected
/// wire admission derives its finite bounds from the SAME original bytes.
pub const MAX_CONFIG_INPUT_BYTES : Int32 = 1048576

///|
/// Historical entry-count boundary, retained as compatibility DATA. Admission
/// no longer uses a separate per-configuration entry-count ceiling.
pub const MAX_ENTRIES : Int32 = 1024

///|
/// Historical exclusion-count boundary, retained as compatibility DATA.
pub const MAX_EXCLUSIONS_PER_ENTRY : Int32 = 64

///|
/// Historical selector-count boundary, retained as compatibility DATA.
pub const MAX_SELECTOR_VALUES : Int32 = 256

///|
/// Historical identifier-length boundary, retained as compatibility DATA.
/// Identifier admission requires nonempty NFC/LF text and exact equality.
pub const MAX_NAME_LENGTH : Int32 = 512

///|
/// Work budget of the exact overlap check for one configuration. Each pair of
/// differing-outcome entries and each region split step is charged one unit
/// plus the number of named values its set operations may visit. Exceeding
/// the budget rejects the configuration; the check never approximates.
pub const MAX_OVERLAP_WORK : Int32 = 32000000

///|
/// One coordinate of the configuration address tuple.
#derive(Eq, Debug)
pub(all) enum Dimension {
  Principal
  Connection
  Resource
  Operation
}

///|
/// A selector over one dimension of an open universe. `All` is an explicit
/// broad selection that also contains values not named anywhere, including
/// future members. `AnyOf` is a non-empty finite set of distinct values; the
/// order of values is not significant.
#derive(Eq, Debug)
pub(all) enum Selector {
  All
  AnyOf(Array[String])
}

///|
/// A Cartesian selection principal × connection × resource × operation.
#derive(Eq, Debug)
pub(all) struct SelectorBox {
  principal : Selector
  connection : Selector
  resource : Selector
  operation : Selector
}

///|
/// Configured outcome of an entry. `Delegate` selects who decides; it is not
/// a third final permission.
#derive(Eq, Debug)
pub(all) enum ConfiguredOutcome {
  Allow
  Deny
  Delegate
}

///|
/// An unadmitted entry. It denotes `scope` minus the union of `exclusions`
/// over the open tuple universe.
#derive(Eq, Debug)
pub(all) struct RawAccountEntry {
  entry_id : String
  outcome : ConfiguredOutcome
  scope : SelectorBox
  exclusions : Array[SelectorBox]
}

///|
/// Identity of a published, versioned bootstrap profile. It is provenance
/// only; the core never generates configuration from it.
#derive(Eq, Debug)
pub(all) struct BootstrapProfile {
  profile_id : String
  profile_version : String
  profile_cid : String
}

///|
/// An unadmitted account configuration.
#derive(Eq, Debug)
pub(all) struct RawAccountConfiguration {
  account_id : String
  entries : Array[RawAccountEntry]
  bootstrap : BootstrapProfile?
}

///|
/// A concrete configuration address.
#derive(Eq, Debug)
pub(all) struct AccessTuple {
  principal : String
  connection : String
  resource : String
  operation : String
}

///|
/// Where a selector sits inside an entry.
#derive(Eq, Debug)
pub(all) enum SelectorLocation {
  Scope(Dimension)
  Exclusion(Int32, Dimension)
}

///|
/// One coordinate of an overlap witness. `AnyOtherThan(names)` stands for any
/// value outside `names` (every value when `names` is empty); such a value
/// may not be discovered yet.
#derive(Eq, Debug)
pub(all) enum WitnessValue {
  Named(String)
  AnyOtherThan(Array[String])
}

///|
/// A tuple contained in both conflicting effective scopes.
#derive(Eq, Debug)
pub(all) struct WitnessTuple {
  principal : WitnessValue
  connection : WitnessValue
  resource : WitnessValue
  operation : WitnessValue
}

///|
/// Two entries with different outcomes whose effective scopes intersect.
/// `first_entry_id` precedes `second_entry_id` in admitted entry order.
#derive(Eq, Debug)
pub(all) struct OutcomeConflict {
  first_entry_id : String
  first_outcome : ConfiguredOutcome
  second_entry_id : String
  second_outcome : ConfiguredOutcome
  witness : WitnessTuple
}

///|
#derive(Eq, Debug)
pub(all) enum WireIssueKind {
  InputTooLarge
  InvalidJson
  InvalidShape
  UnsupportedVersion
}

///|
/// A JSON decoding failure; `path` is a JSONPath-like location.
#derive(Eq, Debug)
pub(all) struct WireIssue {
  kind : WireIssueKind
  path : String
}

///|
/// Reasons a configuration is not admitted. A rejected configuration grants
/// nothing.
#derive(Eq, Debug)
pub(all) enum ConfigurationIssue {
  MalformedWire(WireIssue)
  InvalidAccountId
  InvalidBootstrapProfile
  TooManyEntries(Int32)
  InvalidEntryId(Int32)
  DuplicateEntryId(String)
  TooManyExclusions(String)
  EmptyAnyOf(String, SelectorLocation)
  InvalidSelectorValue(String, SelectorLocation)
  DuplicateSelectorValue(String, SelectorLocation, String)
  SelectorTooLarge(String, SelectorLocation)
  ConflictingOutcomes(OutcomeConflict)
  OverlapCheckBudgetExceeded(String, String)
  /// A wire array is not in canonical ascending order; the path names the
  /// first element that sorts before its predecessor.
  NonCanonicalOrder(String)
  /// An identifier of a typed configuration is not NFC/LF canonical text; the
  /// path locates it in the configuration as given. (The JSON decoder admits
  /// every wire string as canonical text, so wire values are compared,
  /// ordered and identified in normalized form.)
  NonNormalizedText(String)
  /// Two exclusions of the entry denote the same tuple selection; the index
  /// is that of the later one in canonical order.
  DuplicateExclusion(String, Int32)
  /// The canonical document exceeds the canonical encoder bounds.
  CanonicalDocumentTooLarge
}

///|
/// Why an account outcome denies.
#derive(Eq, Debug)
pub(all) enum DenyReason {
  NoMatch
  Explicit(String)
  ConfigurationMissing
}

///|
/// A tuple matched by a delegate entry. Only `evaluate_account` creates it, so
/// a decision request can never be prepared for an allow or deny outcome.
#derive(Eq, Debug)
pub struct DelegatedMatch {
  account_id : String
  entry_id : String
  tuple : AccessTuple
}

///|
/// The account-configuration outcome for one concrete tuple. Constructed only
/// by this package.
#derive(Eq, Debug)
pub enum AccountOutcome {
  Allow(String)
  Deny(DenyReason)
  Delegate(DelegatedMatch)
}
