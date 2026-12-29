///|
type EffectCaptureCustody

///|
pub fn Store::effect_capture_custody_construction(
  _self : Store,
  _wire : String,
) -> PrivateEvidenceCustodyConstruction? {
  None
}

///|
pub fn[Issue] Store::observe_effect_capture(
  _self : Store,
  _definition : @publication.PublicationContract,
  _semantic_cid : String,
  _crypto : @signature.Library,
  _fund : (PrivateEvidenceCustodyConstruction) -> Result[Bytes, Issue],
  _entry : NativePublicationReadEntry,
) -> Result[Result[String, Issue], NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::prepare_effect_capture_custody(
  _self : Store,
  _binding : @publication.EffectCaptureHoldingBinding,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[EffectCaptureCustody, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::restore_effect_capture_custody(
  _self : Store,
  _binding : @publication.EffectCaptureHoldingBinding,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[EffectCaptureCustody, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCaptureCustody::persist(
  _self : EffectCaptureCustody,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCaptureCustody::confirm(
  _self : EffectCaptureCustody,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCaptureCustody::retry_cleanup(
  _self : EffectCaptureCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCaptureCustody::reserved_bytes(
  _self : EffectCaptureCustody,
) -> Int64 {
  0L
}

///|
pub fn EffectCaptureCustody::same_binding(
  _self : EffectCaptureCustody,
  _other : EffectCaptureCustody,
) -> Bool {
  false
}

///|
type EffectPreviewCustody

///|
pub fn NativePublicationRead::confirm_effect_preview_custody(
  _self : Self,
  _checkpoint : EffectCheckpointCustody,
  _preview : EffectPreviewCustody,
) -> Result[
  (@checkpoint.PersistedCheckpoint, @publication.EffectPreviewIdentity, String),
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
type EffectPreviewReadExtent

///|
pub fn Store::effect_preview_restore_construction(
  _self : Store,
  _checkpoint : @checkpoint.PersistedCheckpoint,
  _authoring_cid : String,
  _preview_wire_cid : String,
) -> Result[
  (EffectPreviewReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectPreviewReadExtent::read_original_wire(
  _self : EffectPreviewReadExtent,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::effect_preview_restore_construction(
  _read : NativePublicationRead,
  _checkpoint : @checkpoint.PersistedCheckpoint,
  _authoring_cid : String,
  _preview_wire_cid : String,
) -> Result[
  (EffectPreviewReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_effect_preview_original_wire(
  _read : NativePublicationRead,
  _extent : EffectPreviewReadExtent,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_effect_preview_original_bytes(
  _read : NativePublicationRead,
  _extent : EffectPreviewReadExtent,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectPreviewReadExtent::fits_review_bound(
  _self : EffectPreviewReadExtent,
  _maximum : Int32,
) -> Bool {
  false
}

///|
pub fn NativePublicationRead::read_effect_review_checkpoint_wire(
  _read : NativePublicationRead,
  _cid : String,
  _maximum : Int32,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[String?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_effect_review_continuation_wire(
  _read : NativePublicationRead,
  _artifact : @checkpoint.SealedCheckpoint,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[String, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::stage_direct_effect_continuation_in_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _prepared : @run_host.ClientDirectEffectLedgerPlan,
  _continuation : NativeDirectEffectContinuation,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_direct_effect_continuation_wire(
  _self : Self,
  _anchor : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[String, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::prepare_effect_preview_custody(
  _self : Store,
  _identity : @publication.EffectPreviewIdentity,
  _wire : String,
  _authoring_cid : String,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _max_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[EffectPreviewCustody, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::restore_effect_preview_custody(
  _self : Store,
  _identity : @publication.EffectPreviewIdentity,
  _wire : String,
  _authoring_cid : String,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _max_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[EffectPreviewCustody, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectPreviewCustody::persist(
  _self : EffectPreviewCustody,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectPreviewCustody::confirm(
  _self : EffectPreviewCustody,
) -> Result[
  (@publication.EffectPreviewIdentity, String),
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectPreviewCustody::retry_cleanup(
  _self : EffectPreviewCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectPreviewCustody::reserved_bytes(
  _self : EffectPreviewCustody,
) -> Int64 {
  0L
}

///|
pub fn EffectPreviewCustody::same_binding(
  _self : EffectPreviewCustody,
  _other : EffectPreviewCustody,
) -> Bool {
  false
}

///|
type EffectCheckpointCustody

///|
pub fn Store::prepare_effect_checkpoint_custody(
  _self : Store,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _continuation_wire : String,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::restore_effect_checkpoint_custody(
  _self : Store,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _continuation_wire : String,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::restore_confirmed_effect_checkpoint_custody(
  _self : Store,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
  continuation_extent~ : @sqlite.NativeJournalHeader? = None,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  ignore(continuation_extent)
  Err(UnsupportedTarget)
}

///|
type NativeRestoredEffectCheckpoint = (
  EffectCheckpointCustody,
  @checkpoint.PersistedCheckpoint,
  String,
)

///|
pub fn[Plan, Issue] Store::observe_restored_effect_checkpoint(
  _self : Store,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _store_authority : String,
  _crypto : @signature.Library,
  _fund : (PrivateEvidenceCustodyConstruction) -> Result[(Bytes, Plan), Issue],
  _entry : NativePublicationReadEntry,
  journal_write~ : @sqlite.NativeStoreWrite? = None,
) -> Result[
  Result[(NativeRestoredEffectCheckpoint, Plan), Issue],
  NativePublicationStoreIssue,
] {
  ignore(journal_write)
  Err(UnsupportedTarget)
}

///|
pub fn EffectCheckpointCustody::reobserve_saved_pair(
  _self : EffectCheckpointCustody,
  _retained_bytes : Int64,
  _workspace_bytes : Int64,
  _contiguous_bytes : Int64,
  _entry : NativePublicationReadEntry,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::effect_checkpoint_restore_construction(
  _self : NativePublicationRead,
  _checkpoint : @checkpoint.SealedCheckpoint,
) -> Result[
  (@sqlite.NativeJournalHeader, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCheckpointCustody::persist(
  _self : EffectCheckpointCustody,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCheckpointCustody::confirm(
  _self : EffectCheckpointCustody,
) -> Result[
  (@checkpoint.PersistedCheckpoint, String),
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCheckpointCustody::retry_cleanup(
  _self : EffectCheckpointCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn EffectCheckpointCustody::reserved_bytes(
  _self : EffectCheckpointCustody,
) -> Int64 {
  0L
}

///|
pub fn EffectCheckpointCustody::same_binding(
  _self : EffectCheckpointCustody,
  _other : EffectCheckpointCustody,
) -> Bool {
  false
}

///|
pub fn Store::save_effect_capture_in_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _binding : @publication.EffectCaptureHoldingBinding,
  _crypto : @signature.Library,
  _key : Bytes,
  _retain : (EffectCaptureCustody) -> Unit,
  results~ : Array[
    (
      @publication.CapturedResultSnapshot,
      @publication.PublicationContract,
      String,
    ),
  ] = [],
  journal_owner~ : (String, String)? = None,
  direct_owner~ : @run_host.ClientDirectEffectLedgerPlan? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  ignore(results)
  ignore(journal_owner)
  ignore(direct_owner)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Store::effect_result_payload_construction(
  _self : Store,
  _snapshot : @publication.CapturedResultSnapshot,
) -> PrivateEvidenceCustodyConstruction? {
  None
}

///|
#cfg(not(target="js"))
pub fn Store::recover_private_results_in_original_read(
  _self : Store,
  _quote : (@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativePublicationRead::read_effect_result_payload(
  _self : NativePublicationRead,
  _run : @publication.PublicationContract,
  _captured : @publication.PublicationContract,
  _snapshot : @publication.CapturedResultSnapshot,
  _ordering : @publication.PublicationContract,
  _codec : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _limits : @checkpoint.WireLimits,
) -> Result[@publication.CapturedResultSnapshot, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::save_effect_preview_in_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _identity : @publication.EffectPreviewIdentity,
  _wire : String,
  _authoring_cid : String,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _max_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
  _retain : (EffectPreviewCustody) -> Unit,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::save_effect_checkpoint_in_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _continuation_wire : String,
  _store_authority : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _retain : (EffectCheckpointCustody) -> Unit,
) -> Result[@checkpoint.PersistedCheckpoint, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::reclaim_terminal_effect_results_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _run : @publication.PublicationContract,
  _request : @run_host.ClientRequestIdentity,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _captured : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retire_terminal_effect_ciphertext_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _run : @publication.PublicationContract,
  _captured : @publication.PublicationContract,
  _authoring : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  _preview_wire_cid : String,
  _fund_review : (Int64) -> Bool,
  retain_review~ : Bool = false,
) -> Result[Unit, NativePublicationStoreIssue] {
  ignore(retain_review)
  Err(UnsupportedTarget)
}

///|
pub fn Store::retire_terminal_target_checkpoint_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _checkpoint : @checkpoint.SealedCheckpoint,
  _run : @publication.PublicationContract,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  _fund_review : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}
