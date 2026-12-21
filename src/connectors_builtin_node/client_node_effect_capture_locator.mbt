///|
pub(all) struct ClientNodeEffectCaptureLocator {
  holding_cid : String
  ciphertext_cid : String
  byte_count : Int64
}

///|
let node_effect_capture_custody : String = @publication_host.CLIENT_EFFECT_CAPTURE_CUSTODY

///|
let node_effect_capture_key_bytes = 108

///|
fn effect_checkpoint_capture_point(
  run_id : String,
  checkpoint_cid : String,
) -> @publication_host.ClientJournalPhysicalKey {
  @publication_host.client_effect_checkpoint_capture_point(
    run_id, checkpoint_cid,
  )
}

///|
#export_name("clientMatchNodeEffectCaptureLocator")
pub fn client_match_node_effect_capture_locator(
  expected : ClientNodeEffectCaptureLocator,
  observed : ClientNodeEffectCaptureLocator,
) -> Bool {
  expected.holding_cid == observed.holding_cid &&
  expected.ciphertext_cid == observed.ciphertext_cid &&
  expected.byte_count == observed.byte_count
}

///|
fn ClientNodeEffectCaptureLocator::encode(self : Self) -> Bytes? {
  let { holding_cid, ciphertext_cid, byte_count, } = self
  @publication_host.ClientEffectCaptureLocator::{
    holding_cid,
    ciphertext_cid,
    byte_count,
  }.encode()
}

///|
fn node_effect_capture_locator(
  locator : @publication_host.ClientEffectCaptureLocator,
) -> ClientNodeEffectCaptureLocator {
  let { holding_cid, ciphertext_cid, byte_count, } = locator
  { holding_cid, ciphertext_cid, byte_count, }
}

///|
fn ClientNodeEffectCaptureLocator::decode(body : Bytes) -> Self? {
  @publication_host.ClientEffectCaptureLocator::decode(body).map(
    node_effect_capture_locator,
  )
}

///|
#export_name("clientFundNodeEffectCaptureConstruction")
pub fn client_fund_node_effect_capture_construction(
  plaintext : Int32,
  object_limit : Int32,
  fund : (Int64) -> Bool,
) -> Bool {
  guard @publication.private_evidence_physical_record_bytes(
      plaintext, object_limit,
    )
    is Some(envelope) else {
    return false
  }
  fund(4L * plaintext.to_int64() + 3L * envelope.to_int64() + 512L)
}

///|
priv struct ClientNodeEffectCaptureReservation {
  exact : @publication_host.ClientJournalPhysicalExactRow
}

///|
fn reserve_node_effect_capture_record(
  journal : @node_journal.Journal,
  key : @publication_host.ClientJournalPhysicalKey,
  locator : ClientNodeEffectCaptureLocator,
  guards : FixedArray[@publication_host.ClientJournalPhysicalExactRow],
  assert_current : () -> Unit,
) -> ClientNodeEffectCaptureReservation {
  let unavailable = node_effect_journal_error(
    "ClientEffectCheckpointEvidenceUnavailable",
  )
  guard locator.encode() is Some(body) else {
    @node_journal.abort_write(unavailable)
    panic()
  }
  let exact : @publication_host.ClientJournalPhysicalExactRow = {
    namespace_name: key.namespace_name,
    row: { key: key.key, revision: 0L, body, },
  }
  if journal.read_snapshot(rows => {
      assert_current()
      let reader = rows.record_reader()
      reader.matches(key.namespace_name, key.key, Some({ revision: 0L, body, })) &&
      guards.all(item => {
        reader.matches(
          item.namespace_name,
          item.row.key,
          Some({ revision: item.row.revision, body: item.row.body, }),
        )
      })
    })
    is Ok(true) {
    return { exact, }
  }
  let outcome = journal.commit_run_write(
    _ => {
      Some({
        guards,
        mutations: [{ target: key, expected_revision: None, body, }],
        exact_replacement: None,
      })
    },
    assert_current,
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectCaptureReservationUnknown",
  )
  { exact, }
}

///|
fn ClientNodeEffectCaptureReservation::confirmation(
  self : Self,
) -> @publication_host.ClientJournalPhysicalMutation {
  let { namespace_name, row, } = self.exact
  {
    target: { namespace_name, key: row.key, },
    expected_revision: Some(row.revision),
    body: row.body,
  }
}

///|
fn read_node_effect_capture_locator(
  rows : @node_journal.ReadRows,
  checkpoint : @checkpoint.SealedCheckpoint,
  fund : (Int64) -> Bool,
  selected? : @publication_host.ClientJournalPointSelection,
) -> ClientNodeEffectCaptureLocator? {
  guard checkpoint.checkpoint.run_id() is Some(run_id) else { return None }
  let key = effect_checkpoint_capture_point(run_id, checkpoint.checkpoint_cid)
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    fund,
    selected,
  )
  read_confirmed_node_effect_capture_locator(read, key).map(value => value.1)
}

///|
fn read_confirmed_node_effect_capture_locator(
  read : ClientNodePublicationRead,
  key : @publication_host.ClientJournalPhysicalKey,
) -> (
  @publication_host.ClientJournalPhysicalRow,
  ClientNodeEffectCaptureLocator,
)? {
  guard read.point(
      key.namespace_name,
      key.key,
      @publication_host.CLIENT_EFFECT_CAPTURE_LOCATOR_BYTES.to_int64(),
    )
    is Ok(Some(row)) else {
    return None
  }
  @publication_host.read_client_confirmed_effect_capture_locator(key, row).map(locator => {
    (row, node_effect_capture_locator(locator))
  })
}
