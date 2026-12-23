///|
priv struct NodeModelRunEvidenceLeaf {
  key : String
  aad : Bytes
  wire : String
  extent : Int32
  working : Int64
}

///|
fn node_model_evidence_leaf(
  key : String,
  role : String,
  cid : String,
  wire : String,
  bytes : Int32,
) -> NodeModelRunEvidenceLeaf? {
  guard @publication.private_evidence_aad(role, cid) is Some(aad) &&
    @publication.private_evidence_record_bytes(bytes) is Some(extent) else {
    return None
  }
  let working = 4L * bytes.to_int64() + 2L * extent.to_int64() + 512L
  Some({ key, aad, wire, extent, working, })
}

///|
fn retain_node_model_evidence_files(
  journal : @node_journal.Journal,
  current : () -> Bool,
  max_reservations : Int64,
  storage : ClientNodeModelEvidenceStorage,
  unavailable : @node_journal.HostError,
  prepare : (@node_journal.WriteRows) -> Array[NodeModelRunEvidenceLeaf]?,
) -> Result[Unit, @node_journal.HostError] {
  let files = storage.files.begin()
  let outcome = journal.commit_run_write(
    rows => {
      guard prepare(rows) is Some(originals) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      let reader = rows.record_reader()
      let selected = Array(capacity=originals.length())
      let mut bytes = 0L
      let mut working = 0L
      for original in originals {
        if reader.matches(model_evidence_namespace, original.key, None) {
          selected.push(original)
          bytes += original.extent.to_int64()
          working = working.max(original.working)
        } else {
          guard read_node_model_evidence_bytes(
              delivery_read_loan(rows),
              original.key,
              original.aad,
              storage,
              storage.fund,
            )
            is Some(retained) &&
            (@utf8.decode(retained) catch { _ => "" }) == original.wire else {
            @node_journal.abort_write(unavailable)
            return None
          }
        }
      }
      if selected.is_empty() {
        return None
      }
      guard storage.files.reserve(
          rows,
          (bytes, selected.length().to_int64()),
          max_reservations,
          fund=() => (storage.fund)(bytes + working),
        )
        is Ok(_) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      let mutations : Array[@publication_host.ClientJournalPhysicalMutation] = Array(
        capacity=selected.length(),
      )
      for original in selected {
        guard seal_node_private_evidence_bytes(
            storage.key,
            original.aad,
            @utf8.encode(original.wire),
          )
          is Some(body) &&
          body.length() == original.extent &&
          files.stage(original.key, body) is Ok(reference) else {
          @node_journal.abort_write(unavailable)
          return None
        }
        mutations.push({
          target: {
            namespace_name: model_evidence_namespace,
            key: original.key,
          },
          expected_revision: None,
          body: reference,
        })
      }
      guard files.seal() is Ok(_) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      Some({
        guards: [],
        mutations: FixedArray::from_array(mutations),
        exact_replacement: None,
      })
    },
    () => if !current() { @node_journal.abort_write(unavailable) },
  )
  match outcome {
    Committed(_) => {
      files.finish(KeepPublishedEvidenceFiles)
      Ok(())
    }
    Conflict(cause) | Unavailable(cause) | DefinitelyNotCommitted(cause) => {
      files.finish(RemovePublishedEvidenceFiles)
      Err(cause)
    }
    OutcomeUnknown(_, Some(cause)) => Err(cause)
    OutcomeUnknown(_, None) => Err(unavailable)
  }
}
