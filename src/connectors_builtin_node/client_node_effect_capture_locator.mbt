///|
pub(all) struct ClientNodeEffectCaptureLocator {
  holding_cid : String
  ciphertext_cid : String
  byte_count : Int64
}

///|
let node_effect_capture_custody = "effect_capture_custody"

///|
let node_effect_capture_key_bytes = 108

///|
fn effect_checkpoint_capture_point(
  run_id : String,
  checkpoint_cid : String,
) -> @publication_host.ClientJournalPhysicalKey {
  {
    namespace_name: node_effect_capture_custody,
    key: run_id + ":" + checkpoint_cid,
  }
}

///|
fn effect_capture_cid_bytes(cid : String) -> Bytes? {
  guard @publication.valid_contract_cid(cid) else { return None }
  let hex = @utf8.encode(cid)
  fn nibble(byte : Byte) {
    let code = byte.to_int()
    if code <= 57 {
      code - 48
    } else {
      code - 87
    }
  }
  Some(
    Bytes::makei(32, index => {
      ((nibble(hex[7 + 2 * index]) << 4) | nibble(hex[8 + 2 * index])).to_byte()
    }),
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
  guard effect_capture_cid_bytes(self.holding_cid) is Some(holding) &&
    effect_capture_cid_bytes(self.ciphertext_cid) is Some(ciphertext) &&
    self.byte_count > 0L else {
    return None
  }
  let bytes = Bytes::makei(8, index => {
    (self.byte_count >> (8 * index)).to_byte()
  })
  Some(holding + ciphertext + bytes)
}

///|
fn ClientNodeEffectCaptureLocator::decode(body : Bytes) -> Self? {
  guard body.length() == 72 else { return None }
  let mut byte_count = 0L
  for index in 0..<8 {
    byte_count = byte_count | (body[64 + index].to_int64() << (8 * index))
  }
  guard byte_count > 0L else { return None }
  Some({
    holding_cid: "sha256:" + @sha.hex_bytes(body[0:32].to_owned()),
    ciphertext_cid: "sha256:" + @sha.hex_bytes(body[32:64].to_owned()),
    byte_count,
  })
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
  guard read.point(key.namespace_name, key.key, 72L) is Ok(Some(row)) &&
    row.revision == 1L else {
    return None
  }
  ClientNodeEffectCaptureLocator::decode(row.body).map(locator => (row, locator))
}
