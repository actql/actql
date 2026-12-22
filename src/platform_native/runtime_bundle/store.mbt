///|
pub(all) enum NativeRuntimeBundleStoreIssue {
  UnsupportedTarget
  Closed
  InvalidConfiguration
  AdmissionRejected
  MissingBundle
  ExistingBundle
  BundleLimit
  CapacityExceeded
  HoldCollision
  StateCollision
  UnsupportedCatalog
  ComponentMismatch
  RecoveryRequired
  CleanupPending
  Bundle(@bundle.RemoteBundleIssue)
  Signature(@signature.NativeSignatureIssue)
  Filesystem(@filesystem.NativeFilesystemIssue)
  Database(@sqlite.NativeSqliteIssue)
}

///|
/// Refusal before physical preparation is distinct from original acquired
/// cleanup responsibility. Neither outcome proves a bundle hold release.
pub(all) enum NativeRuntimeBundleStoreOpenError {
  RefusedBeforeAcquisition(NativeRuntimeBundleStoreIssue)
  CleanupRequired(NativeRuntimeBundleStoreOpenFailure)
}

///|
/// Opening a selected catalog file may leave its original database to close.
pub(all) enum NativeRuntimeBundleDatabaseOpenError {
  DatabaseRefused(@sqlite.NativeSqliteIssue)
  DatabaseCleanupRequired(@sqlite.NativeSqliteOpenFailure)
}

///|
/// Physical openers for the existing RuntimeBundle catalog and its Root. The
/// Store acquires the Root, advisory lock and catalog in that order.
pub(all) struct NativeRuntimeBundleOpenPorts {
  root : (String) -> Result[@filesystem.Root, @filesystem.NativeRootOpenFailure]
  database : (String, Int64) -> Result[
    @sqlite.Database,
    NativeRuntimeBundleDatabaseOpenError,
  ]
}

///|
/// Actual Owner stage, not an execution outcome or resend permission.
pub(all) enum NativeRuntimeBundleProcessAcquireError {
  RefusedBeforeHolding(NativeRuntimeBundleStoreIssue)
  HoldingUnconfirmed(NativeRuntimeBundleStoreIssue)
}

///|
pub struct NativeRuntimeBundleComponentDigest {
  hasher : @sha.Hasher
}

///|
pub fn begin_native_bundle_component_digest() -> NativeRuntimeBundleComponentDigest {
  { hasher: @sha.hasher(), }
}

///|
pub fn NativeRuntimeBundleComponentDigest::update(
  self : NativeRuntimeBundleComponentDigest,
  chunk : Bytes,
) -> Result[Unit, NativeRuntimeBundleStoreIssue] {
  @sha.update(self.hasher, chunk) catch {
    _ => return Err(ComponentMismatch)
  }
  Ok(())
}

///|
pub fn NativeRuntimeBundleComponentDigest::matches_cid(
  self : NativeRuntimeBundleComponentDigest,
  expected_cid : String,
) -> Result[Bool, NativeRuntimeBundleStoreIssue] {
  let digest = @sha.finish_hex(self.hasher) catch {
    _ => return Err(ComponentMismatch)
  }
  Ok("sha256:" + digest == expected_cid)
}

///|
#derive(Eq, Debug)
pub(all) struct NativeRuntimeBundleInstallSnapshot {
  install_id : String
  runtime_bundle_cid : String
  artifact_name : String
  staging_name : String
  reserved_bytes : Int64
}

///|
pub(all) struct NativeRuntimeBundleSnapshot {
  runtime_bundle_cid : String
  manifest_json : String
  artifact_name : String
  generation : @filesystem.NativeFileGeneration
  state : Array[String]
  reclaim_pending : Bool
}

///|
/// The process selects its role before borrowing the signed Bundle.
pub(all) enum NativeRuntimeProcessComponent {
  RuntimeExecutable
  NodeHostModule
}

///|
#cfg(any(target="native", target="js"))
fn NativeRuntimeProcessComponent::manifest_role(self : Self) -> String {
  match self {
    RuntimeExecutable => "runtime_executable"
    NodeHostModule => "node_host_module"
  }
}

///|
/// Exact active component admitted by the durable bundle Store. The fields
/// remain private so a runtime registration cannot be assembled from an
/// arbitrary bundle CID or Connector revision.
pub struct NativeActiveRuntimeBinding {
  runtime_bundle_cid : String
  process_component : NativeRuntimeProcessComponent
  component_cid : String
  target_triple : String
  connector_registration : String
  connector_revision : String
  strategy_revision : String
  process_hold_id : String
}

///|
/// One signed component inside the Store-owned physical bundle allocation.
/// The offset is derived from the admitted component order and exact lengths,
/// never from a caller-provided path or unsigned sidecar metadata.
pub struct NativeRuntimeBundleComponentSource {
  root_path : String
  runtime_bundle_cid : String
  role : String
  component_cid : String
  component_bytes : Int64
  artifact_name : String
  generation : @filesystem.NativeFileGeneration
  offset : Int64
}

///|
#warnings("-unused_value")
fn native_bundle_component_source(
  root_path : String,
  runtime_bundle_cid : String,
  role : String,
  component_cid : String,
  component_bytes : Int64,
  artifact_name : String,
  generation : @filesystem.NativeFileGeneration,
  offset : Int64,
) -> NativeRuntimeBundleComponentSource {
  {
    root_path,
    runtime_bundle_cid,
    role,
    component_cid,
    component_bytes,
    artifact_name,
    generation,
    offset,
  }
}

///|
pub fn native_bundle_component_source_root(
  value : NativeRuntimeBundleComponentSource,
) -> String {
  value.root_path
}

///|
pub fn native_bundle_component_source_projection(
  value : NativeRuntimeBundleComponentSource,
) -> (
  String,
  String,
  String,
  Int64,
  String,
  @filesystem.NativeFileGeneration,
  Int64,
) {
  (
    value.runtime_bundle_cid,
    value.role,
    value.component_cid,
    value.component_bytes,
    value.artifact_name,
    value.generation,
    value.offset,
  )
}

///|
#warnings("-unused_value")
fn native_active_runtime_binding(
  runtime_bundle_cid : String,
  process_component : NativeRuntimeProcessComponent,
  component_cid : String,
  target_triple : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  process_hold_id : String,
) -> NativeActiveRuntimeBinding {
  {
    runtime_bundle_cid,
    process_component,
    component_cid,
    target_triple,
    connector_registration,
    connector_revision,
    strategy_revision,
    process_hold_id,
  }
}

///|
pub fn native_active_runtime_bundle_cid(
  binding : NativeActiveRuntimeBinding,
) -> String {
  binding.runtime_bundle_cid
}

///|
pub fn native_active_runtime_component_cid(
  binding : NativeActiveRuntimeBinding,
) -> String {
  binding.component_cid
}

///|
pub fn native_active_runtime_target_triple(
  binding : NativeActiveRuntimeBinding,
) -> String {
  binding.target_triple
}

///|
pub fn native_active_runtime_connector_scope(
  binding : NativeActiveRuntimeBinding,
) -> (String, String, String) {
  (
    binding.connector_registration,
    binding.connector_revision,
    binding.strategy_revision,
  )
}

///|
/// Durable bundle holding owned by the exact launched Site process. The
/// supervisor releases it only after that process is confirmed stopped.
pub fn native_active_runtime_process_hold_id(
  binding : NativeActiveRuntimeBinding,
) -> String {
  binding.process_hold_id
}
