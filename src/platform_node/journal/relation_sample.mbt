///|
/// One Sample selected by its original Run key and reference. Its body is
/// still in the borrowed Read. This observation contains no proof payload.
pub struct NodeRelationSampleOriginal {
  reader : ReadRows
  key : String
  point : @sqlite_scope.SqliteRecordHeader
  header : @publication_host.ClientRelationSampleAdoptionHeader
}

///|
pub fn ReadRows::observe_relation_sample(
  self : Self,
  run_key : String,
  definition_cid : String,
  sample_cid : String,
  fund : (Int64) -> Bool,
) -> Result[NodeRelationSampleOriginal?, @sqlite_scope.SqlitePointIssue] {
  observe_relation_sample(
    self.record_reader(),
    run_key,
    definition_cid,
    sample_cid,
    fund,
  ).map(original => {
    original.map(row => {
      let (key, point, header) = row
      { reader: self, key, point, header, }
    })
  })
}

///|
fn observe_relation_sample(
  records : @sqlite_scope.SqliteRecordLoan,
  run_key : String,
  definition_cid : String,
  sample_cid : String,
  fund : (Int64) -> Bool,
) -> Result[
  (
    String,
    @sqlite_scope.SqliteRecordHeader,
    @publication_host.ClientRelationSampleAdoptionHeader,
  )?,
  @sqlite_scope.SqlitePointIssue,
] {
  let key = run_key + "/" + sample_cid
  let namespace_name = @publication_host.CLIENT_RELATION_SAMPLE_ADOPTIONS
  let point = match records.observe(namespace_name, key) {
    Ok(Some(point)) => point
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  records
  .read_slice(
    namespace_name,
    key,
    point,
    0,
    @publication_host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES,
    fund,
  )
  .bind(header => {
    guard @publication_host.decode_client_relation_sample_adoption_header(
        header,
        point.body_bytes,
      )
      is Some(header) &&
      header.adoption.run_definition_cid == definition_cid &&
      header.adoption.sample_ref_cid == sample_cid else {
      return Err(@sqlite_scope.PointChanged)
    }
    Ok(Some((key, point, header)))
  })
}

///|
/// An expired selection lends only the receipt. The caller applies the
/// original Sample caps and charges before requesting any proof or payload.
pub fn ReadRows::read_relation_sample_wires(
  self : Self,
  original : NodeRelationSampleOriginal,
  include_payload : Bool,
  fund : (Int64) -> Bool,
) -> Result[Bytes, @sqlite_scope.SqlitePointIssue] {
  guard physical_equal(self, original.reader) else {
    return Err(@sqlite_scope.PointChanged)
  }
  let prefix_bytes = @publication_host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES
  let bytes = if include_payload {
    original.point.body_bytes - prefix_bytes.to_int64()
  } else {
    original.header.receipt_bytes.to_int64()
  }
  guard bytes > 0L && bytes <= 2147483647L else {
    return Err(@sqlite_scope.PointChanged)
  }
  self
  .record_reader()
  .read_slice(
    @publication_host.CLIENT_RELATION_SAMPLE_ADOPTIONS,
    original.key,
    original.point,
    prefix_bytes,
    bytes.to_int(),
    fund,
  )
}

///|
/// A fresh adoption and its original ordinals use this same Write. The
/// caller supplies the admitted proof and the original two receipt quotas.
pub fn WriteRows::insert_relation_sample(
  self : Self,
  run_key : String,
  candidate : @publication_host.ClientRelationSampleAdoption,
  receipt : Bytes,
  payload : @publication_host.ClientRelationSamplePayload,
  max_journal_receipts : Int64,
  max_run_receipts : Int64,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[Unit, @sqlite_scope.SqlitePointIssue] {
  guard current() else { return Err(@sqlite_scope.PointChanged) }
  let reader = self.record_reader()
  let ordinals = match reader.relation_sample_ordinals(run_key) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard ordinals.journal < max_journal_receipts &&
    ordinals.run < max_run_receipts &&
    fund(
      2L *
      @publication_host.client_relation_sample_adoption_extent(
        receipt,
        Some(payload),
      ),
    ) else {
    return Err(@sqlite_scope.PointUnfunded)
  }
  guard !reader.relation_sample_generation_exists(
      run_key,
      candidate.source_generation_cid,
    ) &&
    @publication_host.encode_client_relation_sample_adoption(
      {
        ..candidate,
        journal_receipt_ordinal: ordinals.journal + 1L,
        run_receipt_ordinal: ordinals.run + 1L,
      },
      receipt,
      Some(payload),
    )
    is Some(body) &&
    current() else {
    return Err(@sqlite_scope.PointChanged)
  }
  if self
    .record_writer()
    .insert_if_absent(
      @publication_host.CLIENT_RELATION_SAMPLE_ADOPTIONS,
      run_key + "/" + candidate.sample_ref_cid,
      body,
    ) {
    Ok(())
  } else {
    Err(@sqlite_scope.PointChanged)
  }
}
