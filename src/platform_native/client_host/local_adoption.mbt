///|
/// A platform opener creates one selected Local Journal connection. The Host
/// owns its custody and lends the same connection to the publication Store.
pub type NativeLocalJournalOpen = (String, Bool, Int64) -> Result[
  @sqlite.Database,
  @sqlite.NativeSqliteIssue,
]

///|
/// A resumed first installation can initialize only a proven-empty catalog.
/// The opener returns that observation from its single retained connection.
pub type NativeLocalJournalAdoptionOpen = (String, Int64) -> Result[
  (@sqlite.Database, Bool),
  @sqlite.NativeSqliteIssue,
]

///|
/// Physical assembly of an explicitly selected Local Host. This retains the
/// existing filesystem lock and custody; it is not a dispatch permit or a new
/// execution Owner. Final journal adoption is required before protected work.
struct NativeLocalAdoptionSession {
  parent : @filesystem.Root
  parent_path : String
  root : @filesystem.Root
  source_root : @filesystem.Root
  source_path : String
  source_ownership : @filesystem.NativeFileOwnership
  lock : @filesystem.Lock?
  source_name : String
  source_generation : @filesystem.NativeFileGeneration
  source_body : Bytes
  saved_account : NativeLocalSavedAccountOriginal?
  configuration : @authorization.AdmittedAccountConfiguration
  settings : NativeLocalConfigurationSelection
  funded_journal_settings : Array[String]
  linked_effect_sources : Array[NativeLocalLinkedEffectSource]
  source_originals : NativeLocalInstalledSources?
  existing_only : Bool
  // Shared across aliases: only the actual exclusive creation may consume it.
  initial_signing_eligible : Ref[Bool]
  initial_signing_failure : Ref[NativeLocalInitialSigningFailure?]
  root_ownership : @filesystem.NativeFileOwnership
  mut content_evidence_key : Bytes?
  state_path : String
  intent_body : Bytes
  intent_generation : @filesystem.NativeFileGeneration
  intent_cid : String
  journal_installation : @host.ClientLocalJournalInstallationOriginal
  canonical_journal : @host.ClientLocalJournalInstallationOriginal?
  journal_open : NativeLocalJournalOpen?
  journal_adoption_open : NativeLocalJournalAdoptionOpen?
  root_primitives : @filesystem.LocalRootPrimitives?
  retained_product : NativeLocalRetainedProductOpening?
  mut operator_run : NativeLocalOperatorRunOriginal?
  mut operator_settings : (LocalHostSettings, String, String)?
  // Immutable names only. Account, key generation and issuer are checked at use.
  mut preparation_signer : (NativeLocalSigningInstallationSelection, String)?
  initialization : NativeLocalJournalInitialization
  mut closed : Bool
  mut close_pending : Bool
  mut read_cleanup : NativeLocalAdoptionIssue?
  mut lock_close_attempted : Bool
  // Only the existing-only custodied journal entrance installs this carrier.
  // All aliases must retire that same partial open before releasing its lock.
  mut journal_open_failure : NativeLocalJournalOpenFailure?
}

///|
pub(all) enum NativeLocalAdoptionIssue {
  InvalidInput
  MockProjectInput(NativeLocalMockProjectRefusal)
  ProjectSourceConnection(@host.ClientProjectHttpConnectionIssue)
  ConfigurationLimit
  Configuration(@authorization.ConfigurationIssue)
  HttpSourceConfiguration(@local.InstalledHttpSourceInstallationIssue)
  ForeignAccount
  UninstalledBootstrapProfile
  LegacyHostRootFormat
  CustodyLost
  SourceChanged
  SourceOriginalUnavailable
  AccountChangedInPlace
  AmbiguousInitialization
  InterruptedInitialization
  ContentEvidenceKeyUnavailable
  Closed
  Encoding
  Crypto(@crypto.NativeSignatureIssue)
  Filesystem(@filesystem.NativeFilesystemIssue)
  ReadAcquisitionFailure(@filesystem.NativeReaderOpenFailure)
  ReadPending(@filesystem.Reader, @filesystem.NativeFilesystemIssue)
  WritePending(@filesystem.Writer, @filesystem.NativeFilesystemIssue)
  Physical(@sqlite.NativeSqliteIssue)
  PublicationBootstrap(@publication_store.NativePublicationStoreIssue)
  Epoch(NativeClientEpochIssue)
  Journal(NativeClientRunJournalIssue)
  Fenced
  TransactionUnknown
  JournalStepFailed(NativeClientJournalStepFailure, NativeLocalAdoptionIssue?)
  DatabasePending(@sqlite.Database, NativeLocalAdoptionIssue)
  Inspection(NativeClientStateInspectionIssue)
  InstallationReadTransactionFailure(
    NativeLocalAdoptionIssue,
    NativeClientRunJournalIssue,
  )
  OriginalResources(@arena.InstalledArenaLocalHostResourcesIssue)
  OriginalReadContended
  OriginalResourceScopePending
  OriginalResourceLeave(
    NativeLocalAdoptionIssue?,
    @arena.InstalledArenaLocalHostResourcesIssue,
  )
  InspectionCleanup(@journal.NativeRemoteJournalIssue)
  InspectionPending(
    NativeLocalAdoptionIssue?,
    NativeLocalAdoptionIssue,
    @journal.CoordinatorInitializationCleanup,
  )
  CheckEnvironmentConflict(NativeLocalCheckEnvironmentConflict)
}

///|
pub(all) enum NativeLocalCheckEnvironmentConflict {
  ConnectorBinding
  ConflictingSelector
}

///|
pub fn NativeLocalAdoptionIssue::requires_transaction_reconciliation(
  self : Self,
) -> Bool {
  match self {
    TransactionUnknown => true
    PublicationBootstrap(@publication_store.PublicationInitialization(failure)) =>
      failure.outcome == @sqlite.CommitUnknown
    JournalStepFailed(step, _) => step.requires_reconciliation()
    Journal(issue) | InstallationReadTransactionFailure(_, issue) =>
      issue.requires_transaction_reconciliation()
    Epoch(issue) => issue.requires_transaction_reconciliation()
    _ => false
  }
}

///|
fn local_adoption_record(
  fields : Array[(String, String)],
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  @host.client_local_original_record_body(fields).map_err(_ => Encoding)
}

///|
fn local_adoption_fields(
  body : Bytes,
  keys : Array[String],
) -> Result[Array[String], NativeLocalAdoptionIssue] {
  @host.client_local_original_record_fields(body, keys).map_err(issue => {
    match issue {
      @host.Encoding => Encoding
      @host.InvalidOriginal | @host.ConfigurationLimit => CustodyLost
    }
  })
}

///|
fn local_adoption_digest(
  crypto : @crypto.Library,
  body : Bytes,
) -> Result[String, NativeLocalAdoptionIssue] {
  native_timing_count(26)
  let hasher = match crypto.sha256_hasher() {
    Ok(value) => value
    Err(issue) => return Err(Crypto(issue))
  }
  match hasher.update(body) {
    Ok(_) => ()
    Err(issue) => return Err(Crypto(issue))
  }
  hasher
  .finish_hex()
  .map(value => "sha256:" + value)
  .map_err(issue => Crypto(issue))
}

///|
fn local_adoption_read(
  root : @filesystem.Root,
  name : String,
  max_bytes : Int64,
  prepare~ : ((Int64) -> Bool)? = None,
) -> Result[(Bytes, @filesystem.NativeFileGeneration), NativeLocalAdoptionIssue] {
  local_adoption_read_observed(root, name, Some(max_bytes), prepare~)
}

///|
fn local_adoption_read_observed(
  root : @filesystem.Root,
  name : String,
  max_bytes : Int64?,
  prepare~ : ((Int64) -> Bool)? = None,
) -> Result[(Bytes, @filesystem.NativeFileGeneration), NativeLocalAdoptionIssue] {
  let generation = match root.inspect_generation(name) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(Filesystem(issue))
  }
  if generation.size < 0L ||
    (max_bytes is Some(bound) && generation.size > bound) ||
    // The destination uses an Int length; this is its representation bound.
    generation.size > 2147483647L {
    return Err(ConfigurationLimit)
  }
  if prepare is Some(original) && !original(generation.size) {
    return Err(ConfigurationLimit)
  }
  let reader = match
    local_adoption_reader_result(
      root.open_reader_with_custody(name, generation),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  local_adoption_read_reader(reader, generation)
}

///|
fn local_adoption_read_reader(
  reader : @filesystem.Reader,
  generation : @filesystem.NativeFileGeneration,
  original~ : @filesystem.NativeFileObservation? = None,
  chunk_bytes~ : Int32 = 65536,
  require_eof~ : Bool = false,
  live~ : () -> Bool = () => true,
  observe_chunk~ : (Int32) -> Unit = _ => (),
) -> Result[(Bytes, @filesystem.NativeFileGeneration), NativeLocalAdoptionIssue] {
  // Reserve a finite destination from the admitted original size before copying.
  let body : FixedArray[Byte] = FixedArray::make(generation.size.to_int(), 0)
  let mut offset = 0
  let mut failure : NativeLocalAdoptionIssue? = None
  while offset < body.length() || require_eof {
    // The next physical chunk must still belong to the active Read.
    if !live() {
      failure = Some(Fenced)
      break
    }
    // Source responses must reach EOF on this same descriptor before
    // release. At the generation boundary no further payload can be admitted.
    let remaining = body.length() - offset
    match reader.next(if remaining == 0 { 1 } else { chunk_bytes }) {
      Err(issue) => {
        failure = Some(Filesystem(issue))
        break
      }
      Ok(chunk) => {
        observe_chunk(chunk.bytes.length())
        if chunk.eof && chunk.bytes.is_empty() && remaining == 0 {
          break
        }
        if chunk.bytes.is_empty() || chunk.bytes.length() > remaining {
          failure = Some(Filesystem(@filesystem.GenerationMismatch))
          break
        }
        body.blit_from_bytes(offset, chunk.bytes, 0, chunk.bytes.length())
        offset += chunk.bytes.length()
      }
    }
  }
  if failure is None && original is Some(file) {
    match file.check_reader(reader) {
      Ok(_) => ()
      Err(issue) => failure = Some(Filesystem(issue))
    }
  }
  if failure is None {
    match reader.finish() {
      Ok(_) => ()
      Err(issue) => failure = Some(Filesystem(issue))
    }
  }
  match reader.close() {
    Ok(_) => ()
    Err(issue) => return Err(ReadPending(reader, issue))
  }
  match failure {
    Some(issue) => Err(issue)
    None => Ok((Bytes::from_array(body), generation))
  }
}

///|
/// Preserve the filesystem Owner's same rejected constructor and primary
/// reason. The caller retains this carrier even if no descriptor was acquired;
/// only its original retry_cleanup can acknowledge pending Reader retirement.
fn local_adoption_reader_result(
  result : Result[@filesystem.Reader, @filesystem.NativeReaderOpenFailure],
) -> Result[@filesystem.Reader, NativeLocalAdoptionIssue] {
  result.map_err(failure => ReadAcquisitionFailure(failure))
}

///|
fn local_adoption_write(
  root : @filesystem.Root,
  name : String,
  body : Bytes,
) -> Result[@filesystem.NativeFileGeneration, NativeLocalAdoptionIssue] {
  let writer = match
    root.create_writer(name + ".stage", body.length().to_int64()) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  match writer.append(body) {
    Ok(_) => ()
    Err(issue) => return Err(WritePending(writer, issue))
  }
  match writer.seal(name) {
    Ok(value) => Ok(value)
    Err(issue) => Err(WritePending(writer, issue))
  }
}

///|
fn local_adoption_name(name : String) -> Bool {
  !name.is_empty() &&
  name.length() <= 128 &&
  name != "." &&
  name != ".." &&
  !name.contains("/") &&
  !name.contains("\\") &&
  !name.contains("\u{0000}")
}

///|
/// Begin or inspect the original one-time intent. An existing directory with
/// missing proof is never initialized, even when all its files are absent.
/// Selected account bytes are admitted before any Host-state mutation.
pub fn begin_native_local_host_adoption(
  parent_path : String,
  state_name : String,
  source_path : String,
  source_name : String,
  account_id : String,
  crypto : @crypto.Library,
  configuration_files~ : Array[String] = [],
  managed_root_path~ : String? = None,
  existing_only~ : Bool = false,
) -> Result[NativeLocalAdoptionSession, NativeLocalAdoptionIssue] {
  begin_native_local_host_adoption_original(
    parent_path,
    state_name,
    source_path,
    source_name,
    account_id,
    crypto,
    configuration_files~,
    managed_root_path~,
    existing_only~,
  )
}

///|
fn NativeLocalAdoptionSession::check_original(
  self : NativeLocalAdoptionSession,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.read_cleanup is Some(issue) {
    return Err(issue)
  }
  if self.initial_signing_failure.val is Some(failure) {
    return Err(failure.issue())
  }
  self
  .check_original_after_read_custody(construction~)
  .map_err(issue => self.retain_read_issue(issue))
}

///|
fn NativeLocalAdoptionSession::check_original_after_read_custody(
  self : NativeLocalAdoptionSession,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closed {
    return Err(Closed)
  }
  // Existing diagnostic slot: one attempted source validation, not a cheap
  // lifetime check, cache hit or completed authorization decision.
  native_timing_count(37)
  guard self.parent.private_ownership() is Ok(_) &&
    self.root.private_ownership() is Ok(current) &&
    current == self.root_ownership &&
    self.source_root.private_ownership() is Ok(current_source) &&
    current_source == self.source_ownership &&
    self.root.verify_generation("initialization.json", self.intent_generation) else {
    return Err(CustodyLost)
  }
  let (intent, _) = match
    local_adoption_read(self.root, "initialization.json", 8192L) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if intent != self.intent_body {
    return Err(SourceChanged)
  }
  match self.check_account_source_original(construction) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.settings.check_source(self.source_root) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.source_root.private_ownership() is Ok(current_source) &&
    current_source == self.source_ownership &&
    self.source_root.verify_generation(self.source_name, self.source_generation) else {
    return Err(SourceChanged)
  }
  self.check_saved_account_original(construction)
}

///|
fn NativeLocalAdoptionSession::check_account_source_original(
  self : Self,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.source_root.inspect_generation(self.source_name)
    is Ok(Some(selected)) else {
    return Err(SourceChanged)
  }
  let original = self.source_generation
  if selected != original {
    return Err(
      if selected.device == original.device && selected.inode == original.inode {
        AccountChangedInPlace
      } else {
        SourceChanged
      },
    )
  }
  let (source, observed) = match
    local_account_read(
      self.source_root,
      self.source_name,
      Some(original.size),
      construction,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if observed != original {
    return Err(SourceChanged)
  }
  if source != self.source_body {
    return Err(
      if self.source_root.verify_generation(self.source_name, original) {
        AccountChangedInPlace
      } else {
        SourceChanged
      },
    )
  }
  Ok(())
}

///|
fn NativeLocalAdoptionSession::check_saved_account_original(
  self : Self,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.saved_account {
    Some(account) =>
      account.check_current(self.parent, self.source_name, construction)
    None => Ok(())
  }
}

///|
/// Copy only under the persisted original intent. Existing content without its
/// exact creation witness stays ambiguous and cannot be overwritten or adopted.
pub fn NativeLocalAdoptionSession::stage_configuration(
  self : NativeLocalAdoptionSession,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.check_original(construction~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.stage_configuration_after_original(construction~)
}

///|
// Only the same synchronous Owner path may enter immediately after its actual
// check_original. Public staging checks that source once on entry. The trusted
// copy retains its own exact body/generation/custody checks; it does not create
// another source-admission boundary or cache an Allow decision.
fn NativeLocalAdoptionSession::stage_configuration_after_original(
  self : NativeLocalAdoptionSession,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.read_cleanup is Some(issue) {
    return Err(issue)
  }
  if self.initial_signing_failure.val is Some(failure) {
    return Err(failure.issue())
  }
  self
  .stage_configuration_after_read_custody(construction~)
  .map_err(issue => self.retain_read_issue(issue))
}

///|
fn NativeLocalAdoptionSession::stage_configuration_after_read_custody(
  self : NativeLocalAdoptionSession,
  require_existing~ : Bool = false,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let existing = match self.root.inspect_generation("account.json") {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let keys = ["device", "inode", "intent_cid", "size", "version"]
  let generation = match existing {
    None if require_existing || self.existing_only => return Err(CustodyLost)
    None => {
      // An initialized or possibly initialized Host must never regenerate an
      // account file, even if both its content and creation witness disappeared.
      for
        name in [
          self.journal_filename(),
          "journal-custody.json",
          "journal-initializing.json",
        ] {
        match self.root.inspect_generation(name) {
          Ok(None) => ()
          Ok(Some(_)) => return Err(CustodyLost)
          Err(issue) => return Err(Filesystem(issue))
        }
      }
      match self.root.inspect_generation("configuration-custody.json") {
        Ok(None) => ()
        Ok(Some(_)) => return Err(CustodyLost)
        Err(issue) => return Err(Filesystem(issue))
      }
      let generation = match
        local_adoption_write(self.root, "account.json", self.source_body) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let body = match
        @host.client_local_configuration_custody_record(
          self.intent_cid,
          (generation.device, generation.inode, generation.size),
        ).map_err(_ => NativeLocalAdoptionIssue::Encoding) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        local_adoption_write(self.root, "configuration-custody.json", body) {
        Ok(_) => generation
        Err(issue) => return Err(issue)
      }
    }
    Some(generation) => {
      let (body, _) = match
        local_adoption_read(self.root, "configuration-custody.json", 8192L) {
        Ok(value) => value
        Err(CustodyLost) => return Err(AmbiguousInitialization)
        Err(issue) => return Err(issue)
      }
      let fields = match local_adoption_fields(body, keys) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if fields !=
        [
          generation.device.to_string(),
          generation.inode.to_string(),
          self.intent_cid,
          generation.size.to_string(),
          "actql-native-local-configuration-custody/0.1",
        ] {
        return Err(CustodyLost)
      }
      generation
    }
  }
  let (body, observed) = match
    local_account_read(
      self.root,
      "account.json",
      Some(self.source_generation.size),
      construction,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if body != self.source_body || observed != generation {
    return Err(SourceChanged)
  }
  // Staging is not final journal adoption and grants no Source/Effect authority.
  Ok(())
}

///|
pub fn NativeLocalAdoptionSession::intent_cid(
  self : NativeLocalAdoptionSession,
) -> String {
  self.intent_cid
}

///|
pub fn NativeLocalAdoptionSession::configuration_cid(
  self : NativeLocalAdoptionSession,
) -> String {
  self.configuration.configuration_cid()
}

///|
fn NativeLocalAdoptionSession::submission_epoch_profile(
  self : Self,
) -> @host.ClientLocalProductBootstrapProfile {
  if self.initialization is ConfiguredHttpsGenesis(_, _, _) ||
    (
      self.retained_product is Some(opening) &&
      opening.configured_https_policy is Some(_)
    ) {
    @host.ConfiguredHttpsHost
  } else {
    @host.StandardLocal
  }
}

///|
pub fn NativeLocalAdoptionSession::close(
  self : NativeLocalAdoptionSession,
) -> Bool {
  // A current callback may expose only false, so its actual read carrier must
  // stay here. Fence new work before cleanup; do not return the adoption lock
  // while a rejected Reader still owns its original cleanup responsibility.
  self.closed = true
  self.content_evidence_key = None
  if self.journal_open_failure is Some(original) {
    return original.retry_cleanup() is Ok(_)
  }
  if self.initial_signing_failure.val is Some(failure) &&
    failure.retry_cleanup() is Err(_) {
    self.close_pending = true
    return false
  }
  if self.retry_read_cleanup() is Err(_) {
    self.close_pending = true
    return false
  }
  if self.lock_close_attempted {
    return !self.close_pending
  }
  // Fence reuse before releasing the exclusive physical claim, including a
  // failed/unknown close. A closed descriptor must never authorize another copy.
  self.lock_close_attempted = true
  self.close_pending = self.lock is Some(lock) && !lock.close()
  !self.close_pending
}

///|
fn NativeLocalAdoptionSession::retain_read_issue(
  self : NativeLocalAdoptionSession,
  issue : NativeLocalAdoptionIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    ReadAcquisitionFailure(_) | ReadPending(_, _) | WritePending(_, _) =>
      match self.read_cleanup {
        Some(original) => original
        None => {
          self.read_cleanup = Some(issue)
          issue
        }
      }
    _ => issue
  }
}

///|
/// Cleanup only: no read replay, replacement Reader or lock reacquisition.
fn NativeLocalAdoptionSession::retry_read_cleanup(
  self : NativeLocalAdoptionSession,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.read_cleanup is Some(original) else { return Ok(()) }
  let cleaned = match original {
    ReadAcquisitionFailure(failure) => failure.retry_cleanup()
    ReadPending(reader, _) => reader.close()
    WritePending(writer, _) => writer.cancel()
    _ => return Err(original)
  }
  match cleaned {
    Err(_) => Err(original)
    Ok(_) => {
      self.read_cleanup = None
      Ok(())
    }
  }
}

///|
pub fn local_runtime_binding_issue(
  issue : NativeLocalRuntimeBindingIssue,
) -> String {
  match issue {
    EnvironmentMismatch => "PackagedLocalRuntimeEnvironmentMismatch"
    CapacityPolicyMismatch => "InstalledHostConfigurationMismatch"
    SourceOriginalChanged => "PackagedLocalRuntimeSourceChanged"
    InstalledAssetsMismatch => "PackagedLocalRuntimeAssetsMismatch"
  }
}

///|
pub fn local_host_issue(issue : NativeLocalAdoptionIssue) -> String {
  match issue {
    SourceChanged | AccountChangedInPlace => "LocalConfigurationChanged"
    CustodyLost => "LocalHostCustodyLost"
    ContentEvidenceKeyUnavailable => "ContentEvidenceKeyUnavailable"
    Journal(Checkpoint(Expired)) => "CheckpointExpired"
    AmbiguousInitialization | TransactionUnknown => "LocalAdoptionUnknown"
    issue if issue.requires_transaction_reconciliation() =>
      "LocalAdoptionUnknown"
    Journal(RuntimeBinding(cause)) => local_runtime_binding_issue(cause)
    InstallationReadTransactionFailure(Journal(RuntimeBinding(cause)), _) =>
      local_runtime_binding_issue(cause)
    ForeignAccount => "ForeignLocalAccount"
    CheckEnvironmentConflict(_) => "InstalledCheckEnvironmentConflict"
    ProjectSourceConnection(issue) =>
      local_project_source_connection_code(issue)
    Fenced => "LocalHostFenced"
    _ => issue.source_access_code("LocalHostAdoptionRefused")
  }
}
