///|
priv struct NodeModelRunEvidenceLeaf {
  key : String
  aad : Bytes
  wire : String
  extent : Int32
  working : Int64
}

///|
fn node_model_run_evidence_leaf(
  first : @publication_host.ClientLocalNodeModelJournalOriginal,
  role : String,
  slot : Int32,
  cid : String,
  wire : String,
  bytes : Int32,
) -> NodeModelRunEvidenceLeaf? {
  guard @publication_host.client_model_run_evidence_address(first, role, slot)
    is Some(key) else {
    return None
  }
  node_model_evidence_leaf(key, role, cid, wire, bytes)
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
fn retain_node_model_run_evidence(
  journal : @node_journal.Journal,
  first : @publication_host.ClientLocalNodeModelJournalOriginal,
  run : ClientNodeModelInputRun,
  storage : ClientNodeModelEvidenceStorage,
  originals : Array[NodeModelRunEvidenceLeaf],
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelRunEvidenceUnavailable")
  let run_key = @publication_host.client_model_captured_input_run_key(first)
  retain_node_model_evidence_files(
    journal,
    run.current,
    run.max_reservations,
    storage,
    unavailable,
    rows => {
      let reader = rows.record_reader()
      guard client_bind_node_publication_read(reader, run.fund_body, None).point(
          run_key.namespace_name,
          run_key.key,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(row)) &&
        @publication_host.client_model_claim_matches_run(first, row, value => {
          client_fund_node_run_journal_decode(value, run.fund_run)
        }) else {
        return None
      }
      Some(originals)
    },
  )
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
      files.finish(KeepCommittedEvidenceFiles)
      Ok(())
    }
    Conflict(cause) | Unavailable(cause) | DefinitelyNotCommitted(cause) => {
      files.finish(DiscardUncommittedEvidenceFiles)
      Err(cause)
    }
    OutcomeUnknown(_, Some(cause)) => Err(cause)
    OutcomeUnknown(_, None) => Err(unavailable)
  }
}

///|
#export_name("clientRetainNodeModelSourceEvidence")
pub fn client_retain_node_model_source_evidence(
  journal : @node_journal.Journal,
  first : @publication_host.ClientLocalNodeModelJournalOriginal,
  run : ClientNodeModelInputRun,
  storage : ClientNodeModelEvidenceStorage,
  original : FixedArray[@publication.RunEvidenceValue],
) -> Result[Unit, @node_journal.HostError] {
  if original.is_empty() {
    return Ok(())
  }
  let leaves = Array(capacity=original.length())
  for slot, evidence in original {
    guard @publication.run_evidence_value_name(evidence) == "source_evidence" &&
      @publication.run_evidence_value_wire_usage(evidence)
      is Some((bytes, _, _)) &&
      node_model_run_evidence_leaf(
        first,
        "source_evidence",
        slot,
        @publication.run_evidence_value_identity(evidence),
        @publication.run_evidence_value_json(evidence),
        bytes,
      )
      is Some(leaf) &&
      leaf.extent <= storage.max_record_bytes else {
      return Err(node_publication_coded_error("ModelRunEvidenceUnavailable"))
    }
    leaves.push(leaf)
  }
  retain_node_model_run_evidence(journal, first, run, storage, leaves)
}

///|
#export_name("clientRetainNodeModelCompletionEvidence")
pub fn client_retain_node_model_completion_evidence(
  journal : @node_journal.Journal,
  first : @publication_host.ClientLocalNodeModelJournalOriginal,
  run : ClientNodeModelInputRun,
  storage : ClientNodeModelEvidenceStorage,
  observation : @publication.RunEvidenceValue,
  invocation : @publication.PublicationContract,
) -> Result[Unit, @node_journal.HostError] {
  guard @publication.run_evidence_value_name(observation) == "observation_set" &&
    @publication.publication_contract_name(invocation) == "run_invocation" &&
    @publication.run_evidence_value_wire_usage(observation)
    is Some((observation_bytes, _, _)) &&
    @publication.publication_contract_wire_usage(invocation)
    is Some((invocation_bytes, _, _)) &&
    node_model_run_evidence_leaf(
      first,
      "observation_set",
      -1,
      @publication.run_evidence_value_identity(observation),
      @publication.run_evidence_value_json(observation),
      observation_bytes,
    )
    is Some(observed) &&
    node_model_run_evidence_leaf(
      first,
      "run_invocation",
      -1,
      @publication.publication_contract_identity(invocation),
      @publication.publication_contract_json(invocation),
      invocation_bytes,
    )
    is Some(invoked) &&
    observed.extent.max(invoked.extent) <= storage.max_record_bytes else {
    return Err(node_publication_coded_error("ModelRunEvidenceUnavailable"))
  }
  retain_node_model_run_evidence(journal, first, run, storage, [
    observed, invoked,
  ])
}
