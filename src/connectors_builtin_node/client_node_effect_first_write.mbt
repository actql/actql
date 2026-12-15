///|
/// Borrow the submitted Effect's current AQLB Write. The same installed
/// Run owner seals the candidates, then the Journal reports the original
/// commit or verifies its complete successors on an uncertain reply.
#export_name("clientCommitNodeEffectFirstWrite")
pub fn client_commit_node_effect_first_write(
  journal : @node_journal.Journal,
  owner : @client_local_host.ClientInstalledManagedRun,
  materials : @publication_host.ClientEffectJournalMaterials,
  intent : @publication_host.ClientSubmittedIntent,
  select_submission : (@node_journal.WriteRows) -> @publication_host.ClientLocalNodeValuesSubmission,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  started_at : Double,
  request_observed_at : String,
  max_records : Int32,
  fund_body : (Int64) -> Bool,
  fund_candidate : (Int64, Int64) -> Bool,
  fund_encoding : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> (ClientNodePendingStart, String) {
  let mut candidate = None
  let outcome = journal.commit_run_write(
    rows => {
      let submitted = select_submission(rows)
      let records = rows.record_reader()
      let (pending, admission_wire, plan) = match
        @client_local_host.prepare_installed_node_effect_first_write(
          owner,
          materials,
          intent,
          submitted,
          policy,
          publisher,
          started_at,
          request_observed_at,
          max_records,
          point => {
            let { key: { namespace_name, key, }, max_body_bytes, } = point
            records
            .read(namespace_name, key, max_body_bytes, fund_body)
            .map(value => {
              value.map(row => { key, revision: row.revision, body: row.body, })
            })
          },
          fund_candidate,
          (bytes, nodes, depth) => {
            if fund_encoding(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
          @node_sqlite.PointChanged,
        ) {
        Ok(selected) => selected
        Err(issue) => {
          @node_journal.abort_write(
            node_effect_journal_error(
              match issue {
                @publication_host.RequestCancelled => "ClientRequestCancelled"
                @publication_host.CapacityExceeded
                | @publication_host.Encoding(@publication_host.CapacityExceeded) =>
                  "ClientEffectRunJournalCapacityUnavailable"
                _ => "ClientEffectRunJournalOriginalUnavailable"
              },
            ),
          )
          panic()
        }
      }
      candidate = node_values_pending_start(pending).map(selected => {
        (selected, admission_wire)
      })
      if candidate is None {
        @node_journal.abort_write(
          node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
        )
      }
      Some(plan)
    },
    assert_current,
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectRunJournalCommitUnknown",
  )
  candidate.unwrap()
}

///|
fn effect_checkpoint_continuation_key(
  checkpoint_cid : String,
) -> @publication_host.ClientJournalPhysicalKey {
  { namespace_name: "effect_continuation_custody", key: checkpoint_cid, }
}

///|
fn effect_checkpoint_continuation_reservation(
  checkpoint_cid : String,
) -> String {
  "effect-continuation:" + checkpoint_cid
}

///|
fn checkpoint_review_key(
  checkpoint_cid : String,
) -> @publication_host.ClientJournalPhysicalKey {
  { namespace_name: "effect_review_custody", key: checkpoint_cid, }
}

///|
fn checkpoint_review_reservation(checkpoint_cid : String) -> String {
  "effect-review:" + checkpoint_cid
}

///|
pub(all) struct ClientNodeEffectSourceShare {
  original : @publication.CapturedEffectSourceArtifact
  member_source : @publication.CapturedEffectSourceArtifact
}

///|
pub(all) struct ClientNodeEffectCheckpointCapture {
  originals : FixedArray[@publication_host.ClientJournalPhysicalExactRow]
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim]
  source_shares : FixedArray[ClientNodeEffectSourceShare]
  source_record_bytes : Int32
}

///|

///|
/// The existing continuation selects where its own authenticated capture lives.
/// Installed Table keeps its private physical holding; row captures are inline.
fn node_effect_capture_provider_version(continuation : String) -> String? {
  let envelope = @json.parse(continuation, reject_duplicate_keys=true) catch {
    _ => return None
  }
  guard envelope is Object(fields) &&
    fields.get("version")
    is Some(String("actql-installed-effect-continuation/0.1")) &&
    fields.get("provider") is Some(Object(provider)) else {
    return None
  }
  match provider.get("version") {
    Some(String(version)) => Some(version)
    _ => None
  }
}

///|
fn node_effect_is_table_capture(version : String?) -> Bool {
  version == Some("actql-installed-table-continuation/0.1")
}

///|
type NodeCheckpointEvidence = (
  @publication_host.ClientJournalPhysicalKey,
  String,
  String,
  String,
  Bytes,
  Int32,
)

///|
fn stage_node_checkpoint_evidence(
  rows : @node_journal.WriteRows,
  key : Bytes,
  evidence : Array[NodeCheckpointEvidence],
) -> Array[@publication_host.ClientJournalPhysicalMutation]? {
  let holdings : Array[@publication_host.ClientJournalPhysicalMutation] = []
  for (target, reservation, role, cid, plaintext, extent) in evidence {
    guard @publication.private_evidence_aad(role, cid) is Some(aad) &&
      seal_node_private_evidence_bytes(key, aad, plaintext) is Some(body) else {
      return None
    }
    insert_node_delivery_reservation(
      rows,
      model_evidence_quota,
      reservation,
      extent.to_int64(),
      1L,
    )
    holdings.push({ target, expected_revision: None, body, })
  }
  Some(holdings)
}

///|
fn stage_node_effect_capture_source_shares(
  rows : @node_journal.WriteRows,
  original : @publication_host.ClientEffectCaptureOriginal,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
) -> Array[@publication_host.ClientJournalPhysicalMutation]? {
  let read_originals = client_bind_node_publication_read(
    rows.record_reader(),
    storage.fund,
    None,
  )
  fn read_source(namespace_name : String, key : String, bound : Int32) {
    read_originals.point(namespace_name, key, bound.to_int64())
  }
  let source_shares : Array[@publication_host.ClientJournalPhysicalMutation] = []
  let shared_materials : Set[String] = Set([])
  for share in capture.source_shares {
    let (definition, authority) = original.effect_source_original()
    guard @client_local_run.observe_local_sdk_effect_source_payload(
        definition,
        share.original,
        authority,
        capture.source_record_bytes,
        read_source,
      )
      is Ok(original) &&
      @client_local_run.local_sdk_effect_source_share_body(
        definition,
        share.original,
        share.member_source,
        original,
        authority,
        capture.source_record_bytes,
      )
      is Some(body) &&
      (storage.fund)(body.length().to_int64()) else {
      @node_journal.abort_write(
        node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
      )
      return None
    }
    let material = @publication.captured_effect_source_holding_cid(
      share.original,
    )
    if !shared_materials.contains(material) {
      let marker = @utf8.encode(material)
      if !(storage.fund)(marker.length().to_int64()) {
        @node_journal.abort_write(
          node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
        )
        return None
      }
      source_shares.push({
        target: {
          namespace_name: "effect_source_custody",
          key: @publication.effect_source_custody_share_index_key(material),
        },
        expected_revision: None,
        body: marker,
      })
      shared_materials.insert(material)
    }
    source_shares.push({
      target: {
        namespace_name: "effect_source_custody",
        key: @publication.captured_effect_source_holding_cid(
          share.member_source,
        ),
      },
      expected_revision: None,
      body,
    })
  }
  Some(source_shares)
}

///|
fn plan_node_effect_waiting(
  reader : @node_sqlite.SqliteRecordLoan,
  claim : ClientNodeValuesPhysicalClaim?,
  resumed : ClientNodeTargetCheckpointReplacement?,
  access : ClientNodeEffectJournalAccess?,
  clock : (() -> Int64)?,
  checkpoint : @checkpoint.SealedCheckpoint,
  resume_binding : @checkpoint.ResumeBinding,
  at : String,
  approval : @publication_host.ClientEffectCheckpointAuthorization,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  fund_run : ClientNodeJournalDecodeFunding,
  fund_encoding : (Int32, Int32, Int32, Int32) -> Bool,
) -> (
  @publication_host.ClientJournalPhysicalWritePlan,
  String,
  String,
  @checkpoint.RunStateView,
  Array[@publication_host.ClientJournalPhysicalExactRow],
) {
  match (claim, resumed, access, clock) {
    (Some(claim), None, _, _) => {
      let step = match
        claim.step.prepare_effect_waiting(
          checkpoint,
          resume_binding,
          at,
          effect_authorization=Some(approval),
          claims~,
          before_decode=Some(stage => {
            client_fund_node_run_journal_decode(stage, fund_run)
          }),
          before_encode=Some((bytes, nodes, depth, held) => {
            if fund_encoding(bytes, nodes, depth, held) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          }),
        ) {
        Ok(step) => step
        Err(issue) => {
          let code = match issue {
            @publication_host.Encoding(@publication_host.CapacityExceeded) =>
              "ClientEffectRunJournalCapacityUnavailable"
            _ => "ClientEffectRunJournalOriginalUnavailable"
          }
          @node_journal.abort_write(node_effect_journal_error(code))
          panic()
        }
      }
      let (key, body) = @publication_host.client_local_node_values_execution_owner_row(
        claim.receipt,
      )
      let execution : @publication_host.ClientJournalPhysicalExactRow = {
        namespace_name: key.namespace_name,
        row: { key: key.key, revision: 0L, body, },
      }
      let (cid, id, state) = step.receipt()
      (step.write_plan(), id, cid, state, [execution])
    }
    (None, Some(replacement), Some(access), Some(clock)) => {
      guard prepare_node_effect_checkpoint_replacement(
          reader, replacement, checkpoint, resume_binding, approval, claims, at,
          access, clock,
        )
        is Ok((plan, record)) else {
        @node_journal.abort_write(
          node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
        )
        panic()
      }
      (
        plan,
        record.artifact.checkpoint.checkpoint_id,
        record.artifact.checkpoint_cid,
        record.state,
        [],
      )
    }
    _ => {
      @node_journal.abort_write(
        node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
      )
      panic()
    }
  }
}

///|
type ClientNodeRefreshEffectWaitingPlan = (@node_sqlite.SqliteRecordLoan) -> (
  @publication_host.ClientJournalPhysicalWritePlan,
  @checkpoint.RunStateView,
)

///|
struct ClientNodeEffectAwaitingCapture {
  checkpoint : @checkpoint.SealedCheckpoint
  continuation : Bytes
  plan : @publication_host.ClientJournalPhysicalWritePlan
  state : @checkpoint.RunStateView
  execution : Array[@publication_host.ClientJournalPhysicalExactRow]
  reservation : ClientNodeEffectCaptureReservation
  refresh_plan : ClientNodeRefreshEffectWaitingPlan?
}

///|
fn admit_node_effect_waiting_gate(
  checkpoint_body : String,
  effect_authorization : String,
  continuation_wire : String,
  storage : ClientNodeModelEvidenceStorage,
  fund_checkpoint : (Int32, Int32, Int32) -> Bool,
) -> (
  @checkpoint.SealedCheckpoint,
  @publication_host.ClientEffectCheckpointAuthorization,
  Bytes,
) {
  match
    @publication_host.admit_client_effect_checkpoint_gate(
      checkpoint_body,
      effect_authorization,
      continuation_wire,
      @publication.private_evidence_plaintext_limit(storage.max_record_bytes),
      extent => {
        match @publication.private_evidence_record_bytes(extent) {
          Some(envelope) =>
            (storage.fund)(
              4L * extent.to_int64() + 3L * envelope.to_int64() + 512L,
            )
          None => false
        }
      },
      fund_checkpoint,
    ) {
    Ok(gate) => gate
    Err(issue) => {
      let code = match issue {
        @publication_host.Encoding(@publication_host.CapacityExceeded) =>
          "ClientEffectRunJournalCapacityUnavailable"
        _ => "InvalidCheckpoint"
      }
      @node_journal.abort_write(node_effect_journal_error(code))
      panic()
    }
  }
}

///|
#export_name("clientReserveNodeEffectWaitingCapture")
pub fn client_reserve_node_effect_waiting_capture(
  journal : @node_journal.Journal,
  claim : ClientNodeValuesPhysicalClaim?,
  checkpoint_body : String,
  resume_binding : @checkpoint.ResumeBinding,
  at : String,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_checkpoint : (Int32, Int32, Int32) -> Bool,
  fund_encoding : (Int32, Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
  effect_authorization : String,
  continuation_wire : String,
  storage : ClientNodeModelEvidenceStorage,
  capture : ClientNodeEffectCheckpointCapture,
  locator : ClientNodeEffectCaptureLocator,
  resumed : ClientNodeTargetCheckpointReplacement?,
  access : ClientNodeEffectJournalAccess?,
  clock : (() -> Int64)?,
) -> ClientNodeEffectAwaitingCapture {
  assert_current()
  let (checkpoint, approval, continuation) = admit_node_effect_waiting_gate(
    checkpoint_body, effect_authorization, continuation_wire, storage, fund_checkpoint,
  )
  fn prepare(reader : @node_sqlite.SqliteRecordLoan) {
    plan_node_effect_waiting(
      reader,
      claim,
      resumed,
      access,
      clock,
      checkpoint,
      resume_binding,
      at,
      approval,
      capture.claims,
      fund_run,
      fund_encoding,
    )
  }
  guard journal.read_snapshot(rows => prepare(rows.record_reader()))
    is Ok((plan, _, checkpoint_cid, state, execution)) else {
    @node_journal.abort_write(
      node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
    )
    panic()
  }
  let key = effect_checkpoint_capture_point(state.run_id, checkpoint_cid)
  let reservation = reserve_node_effect_capture_record(
    journal,
    key,
    locator,
    FixedArray::from_array(
      Array::from_fixed_array(plan.guards) +
      execution +
      Array::from_fixed_array(capture.originals),
    ),
    assert_current,
  )
  let can_refresh = match resumed {
    Some({ model: Some(_), .. }) => true
    Some({ opened: Some(opened), .. }) => opened.kind == "source"
    _ => false
  }
  let refresh_plan = if can_refresh {
    Some(reader => {
      // Physical capture can wait while the same Source or Model owner renews its lease.
      // Re-admit that claim against the current Run inside the final Write.
      let (current_plan, _, current_cid, current_state, _) = prepare(reader)
      guard current_cid == checkpoint_cid &&
        current_state.run_id == state.run_id else {
        @node_journal.abort_write(
          node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
        )
        panic()
      }
      (current_plan, current_state)
    })
  } else {
    None
  }
  {
    checkpoint,
    continuation,
    plan,
    state,
    execution,
    reservation,
    refresh_plan,
  }
}

///|
/// Commit the waiting Run and indexes against their exact original rows.
/// A Source or Model lease renewal can make the reserved plan stale during physical I/O.
#export_name("clientCommitNodeEffectWaiting")
pub fn client_commit_node_effect_waiting(
  journal : @node_journal.Journal,
  claim : ClientNodeValuesPhysicalClaim?,
  assert_current : () -> Unit,
  review : @publication.RunEvidenceValue,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
  capture : ClientNodeEffectCheckpointCapture,
  resumed : ClientNodeTargetCheckpointReplacement?,
  waiting : ClientNodeEffectAwaitingCapture,
  confirmed : ClientNodeEffectCaptureLocator,
) -> (
  String,
  String,
  String,
  String,
  () -> Bool,
  (@publication_host.ClientJournalPhysicalRow) -> Bool,
) {
  let original = match (claim, resumed) {
    (Some(started), None) => started.step.effect_capture_original()
    (None, Some(replacement)) => Some(replacement.capture)
    _ => None
  }
  guard original is Some(original) else {
    @node_journal.abort_write(
      node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
    )
    panic()
  }
  let {
    checkpoint,
    continuation,
    plan,
    state,
    execution,
    reservation,
    refresh_plan,
  } = waiting
  let checkpoint_cid = checkpoint.checkpoint_cid
  let checkpoint_id = checkpoint.checkpoint.checkpoint_id
  guard confirmed.encode() == Some(reservation.exact.row.body) else {
    @node_journal.abort_write(
      node_effect_journal_error("ClientEffectCheckpointEvidenceUnavailable"),
    )
    panic()
  }
  let mut receipt = None
  fn stage(
    rows : @node_journal.WriteRows,
    refresh : ClientNodeRefreshEffectWaitingPlan?,
  ) {
    let (plan, state) = match refresh {
      Some(prepare) => prepare(rows.record_reader())
      None => (plan, state)
    }
    let maximum = @publication.private_evidence_plaintext_limit(
      storage.max_record_bytes,
    )
    guard @publication.private_evidence_record_bytes(continuation.length())
      is Some(continuation_extent) &&
      original.effect_checkpoint_review_body(checkpoint, review, maximum, review_length => {
        guard @publication.private_evidence_record_bytes(review_length)
          is Some(review_extent) else {
          return false
        }
        let plaintext = continuation.length().to_int64() +
          review_length.to_int64()
        let encrypted = continuation_extent.to_int64() +
          review_extent.to_int64()
        (storage.fund)(4L * plaintext + 3L * encrypted + 512L)
      })
      is Ok(review_body) &&
      @publication.private_evidence_record_bytes(review_body.length())
      is Some(review_extent) &&
      reserve_node_checkpoint_evidence(
        rows,
        storage,
        (continuation_extent.to_int64() + review_extent.to_int64(), 2L),
        max_reservations,
      )
      is Ok(_) else {
      @node_journal.abort_write(
        node_effect_journal_error("ClientEffectCheckpointEvidenceUnavailable"),
      )
      return None
    }
    let evidence = [
      (
        effect_checkpoint_continuation_key(checkpoint_cid),
        effect_checkpoint_continuation_reservation(checkpoint_cid),
        "continuation_record",
        checkpoint.checkpoint.continuation_state_cid,
        continuation,
        continuation_extent,
      ),
      (
        checkpoint_review_key(checkpoint_cid),
        checkpoint_review_reservation(checkpoint_cid),
        "review_projection",
        checkpoint_cid,
        review_body,
        review_extent,
      ),
    ]
    guard stage_node_checkpoint_evidence(rows, storage.key, evidence)
      is Some(holdings) else {
      @node_journal.abort_write(
        node_effect_journal_error("ClientEffectCheckpointEvidenceUnavailable"),
      )
      return None
    }
    holdings.push(reservation.confirmation())
    guard stage_node_effect_capture_source_shares(
        rows, original, capture, storage,
      )
      is Some(source_shares) else {
      return None
    }
    let count = plan.mutations.length()
    let write = {
      ..plan,
      guards: FixedArray::from_array(
        Array::from_iter(plan.guards.iter()) +
        execution +
        Array::from_iter(capture.originals.iter()) +
        [reservation.exact],
      ),
      mutations: FixedArray::makei(
        count + holdings.length() + source_shares.length(),
        index => {
          if index < count {
            plan.mutations[index]
          } else if index < count + holdings.length() {
            holdings[index - count]
          } else {
            source_shares[index - count - holdings.length()]
          }
        },
      ),
    }
    receipt = Some(
      (checkpoint_cid, checkpoint_id, state.run_id, state.wire, write),
    )
    Some(write)
  }
  // Retry a refused exact Write at most once. An ambiguous COMMIT follows
  // the Journal's existing reconciliation path.
  let first = journal.commit_run_write(
    rows => stage(rows, None),
    assert_current,
  )
  let outcome = match (first, refresh_plan) {
    (Conflict(_), Some(refresh)) =>
      journal.commit_run_write(
        rows => stage(rows, Some(refresh)),
        assert_current,
      )
    (outcome, _) => outcome
  }
  require_node_effect_journal_commit(
    outcome, "ClientEffectCheckpointCommitUnknown",
  )
  let (checkpoint_cid, checkpoint_id, run_id, wire, write) = receipt.unwrap()
  let observe = () => {
    journal.read((rows, _) => {
      assert_current()
      let reader = rows.record_reader()
      write.matches_successor((namespace_name, key, revision, body) => {
        reader.matches(namespace_name, key, Some({ revision, body, }))
      })
    })
    is Ok(true)
  }
  (
    checkpoint_cid,
    checkpoint_id,
    run_id,
    wire,
    observe,
    row => matches_effect_waiting_run(write, row),
  )
}

///|
/// A Target read can suspend the claimed Run before it has any Effect
/// capture or ledger entries. Only its review and continuation are retained.
#export_name("clientCommitNodeEffectTargetWaiting")
pub fn client_commit_node_effect_target_waiting(
  journal : @node_journal.Journal,
  claim : ClientNodeValuesPhysicalClaim?,
  checkpoint_body : String,
  resume_binding : @checkpoint.ResumeBinding,
  at : String,
  access : ClientNodeEffectJournalAccess,
  authorization : String,
  continuation_wire : String,
  review_wire : String,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
  resumed : ClientNodeTargetCheckpointReplacement?,
  clock : (() -> Int64)?,
) -> (
  String,
  String,
  String,
  String,
  () -> Bool,
  (@publication_host.ClientJournalPhysicalRow) -> Bool,
) {
  let invalid = node_effect_journal_error(
    "ClientEffectTargetCheckpointUnavailable",
  )
  let limit = @publication.private_evidence_plaintext_limit(
    storage.max_record_bytes,
  )
  let mut saved = None
  let outcome = journal.commit_run_write(
    rows => {
      guard (access.current)() &&
        @publication_host.admit_client_effect_target_checkpoint_gate(
          checkpoint_body,
          authorization,
          continuation_wire,
          limit,
          extent => {
            guard @publication.private_evidence_record_bytes(extent)
              is Some(envelope) else {
              return false
            }
            (storage.fund)(
              4L * extent.to_int64() + 3L * envelope.to_int64() + 512L,
            )
          },
          access.fund_nested,
        )
        is Ok((checkpoint, approval, continuation)) else {
        @node_journal.abort_write(invalid)
        return None
      }
      let (plan, record, execution) = match (claim, resumed, clock) {
        (Some(claim), None, _) => {
          guard claim.step.prepare_effect_read_waiting(
              checkpoint,
              approval,
              resume_binding,
              at,
              stage => {
                client_fund_node_run_journal_decode(stage, access.fund_run)
              },
              (bytes, nodes, depth, held) => {
                access.fund_output(bytes + held, nodes, depth)
              },
              review=review_wire,
            )
            is Ok((plan, record)) else {
            @node_journal.abort_write(invalid)
            panic()
          }
          let (key, body) = @publication_host.client_local_node_values_execution_owner_row(
            claim.receipt,
          )
          let execution : @publication_host.ClientJournalPhysicalExactRow = {
            namespace_name: key.namespace_name,
            row: { key: key.key, revision: 0L, body, },
          }
          (plan, record, [execution])
        }
        (None, Some(replacement), Some(clock)) => {
          guard prepare_node_effect_checkpoint_replacement(
              rows.record_reader(),
              replacement,
              checkpoint,
              resume_binding,
              approval,
              [],
              at,
              access,
              clock,
              source_review=review_wire,
            )
            is Ok((plan, record)) else {
            @node_journal.abort_write(invalid)
            panic()
          }
          (plan, record, [])
        }
        _ => {
          @node_journal.abort_write(invalid)
          panic()
        }
      }
      guard @publication.private_evidence_record_bytes(continuation.length())
        is Some(continuation_extent) &&
        @publication_host.client_effect_target_checkpoint_review_body(
          checkpoint,
          review_wire,
          limit,
          extent => {
            guard @publication.private_evidence_record_bytes(extent)
              is Some(envelope) else {
              return false
            }
            (storage.fund)(
              4L * (continuation.length().to_int64() + extent.to_int64()) +
              3L * (continuation_extent.to_int64() + envelope.to_int64()) +
              512L,
            )
          },
        )
        is Ok(review_body) &&
        @publication.private_evidence_record_bytes(review_body.length())
        is Some(review_extent) &&
        reserve_node_checkpoint_evidence(
          rows,
          storage,
          (continuation_extent.to_int64() + review_extent.to_int64(), 2L),
          max_reservations,
        )
        is Ok(_) else {
        @node_journal.abort_write(invalid)
        return None
      }
      let cid = checkpoint.checkpoint_cid
      guard stage_node_checkpoint_evidence(rows, storage.key, [
          (
            effect_checkpoint_continuation_key(cid),
            effect_checkpoint_continuation_reservation(cid),
            "continuation_record",
            checkpoint.checkpoint.continuation_state_cid,
            continuation,
            continuation_extent,
          ),
          (
            checkpoint_review_key(cid),
            checkpoint_review_reservation(cid),
            "review_projection",
            cid,
            review_body,
            review_extent,
          ),
        ])
        is Some(holdings) else {
        @node_journal.abort_write(invalid)
        return None
      }
      let write = {
        ..plan,
        guards: FixedArray::from_array(
          Array::from_iter(plan.guards.iter()) + execution,
        ),
        mutations: FixedArray::from_array(
          Array::from_iter(plan.mutations.iter()) + holdings,
        ),
      }
      saved = Some((record, write))
      Some(write)
    },
    () => access.assert_current(),
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectTargetCheckpointCommitUnknown",
  )
  let (record, write) = saved.unwrap()
  let observe = () => {
    journal.read((rows, _) => {
      access.assert_current()
      let reader = rows.record_reader()
      write.matches_successor((namespace_name, key, revision, body) => {
        reader.matches(namespace_name, key, Some({ revision, body, }))
      })
    })
    is Ok(true)
  }
  (
    record.artifact.checkpoint_cid,
    record.artifact.checkpoint.checkpoint_id,
    record.state.run_id,
    record.state.wire,
    observe,
    row => matches_effect_waiting_run(write, row),
  )
}

///|
fn matches_effect_waiting_run(
  write : @publication_host.ClientJournalPhysicalWritePlan,
  row : @publication_host.ClientJournalPhysicalRow,
) -> Bool {
  write.mutations.any(mutation => {
    mutation.target.namespace_name == "client_runs" &&
    mutation.target.key == row.key &&
    mutation.successor_revision() == row.revision &&
    mutation.body == row.body
  })
}

///|
pub(all) struct ClientNodeEffectCheckpointScope {
  namespace_id : String
  authority_scope_cid : String
  store_binding : String
}

///|
pub(all) struct ClientNodeEffectResolutionInput {
  scope : ClientNodeEffectCheckpointScope
  waiting_binding : @publication_host.ClientEffectWaitingBinding
  checkpoint_cid : String
  resolution_wire : String
  approval_evidence_wire : String
  at : String
}

///|
pub(all) enum ClientNodeEffectResolutionIssue {
  Loan(@node_journal.HostError)
  Commit(@node_journal.HostError)
  Transport(@node_journal.HostError)
  Read(ClientNodePublicationIssue)
  Decode(@publication_host.ClientJournalDecodingIssue)
  Resolution(@publication_host.ClientEffectResolutionOriginalIssue)
  Replacement(@publication_host.ClientCheckpointReplacementIssue)
  ResumeAdmission(@publication_host.ClientEffectResumeAdmissionIssue)
  Dispatch(
    @publication_host.ClientEffectDispatchWriteIssue[ClientNodePublicationIssue],
  )
  NotFound
  ConflictingAnswer
  ExpiredAnswer
  InvalidProof
  Changed
  Capacity
  ResumeAuthorizationChanged
}

///|
#export_name("clientNodeEffectResumeAuthorizationDenied")
pub fn client_node_effect_resume_authorization_denied(
  issue : ClientNodeEffectResolutionIssue,
) -> Bool {
  issue is ResumeAuthorizationChanged
}

///|
pub(all) struct ClientNodeEffectJournalAccess {
  current : () -> Bool
  fund_body : (Int64) -> Bool
  fund_construction : ((Int64) -> Bool)?
  fund_run : ClientNodeJournalDecodeFunding
  fund_submission : ClientNodeJournalDecodeFunding?
  fund_nested : (Int32, Int32, Int32) -> Bool
  with_dispatch_original : ((((() -> Bool) -> Bool) -> Unit) -> Unit)?
}

///|
fn ClientNodeEffectJournalAccess::assert_current(self : Self) -> Unit {
  if !(self.current)() {
    @node_journal.abort_write(
      node_effect_journal_error("CheckpointAuthorityChanged"),
    )
  }
}

///|
fn ClientNodeEffectJournalAccess::fund_output(
  self : Self,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, @publication_host.ClientJournalEncodingIssue] {
  if (self.fund_nested)(bytes, nodes, depth) {
    Ok(())
  } else {
    Err(@publication_host.CapacityExceeded)
  }
}

///|
fn ClientNodeEffectJournalAccess::fund_saved_task(
  self : Self,
  peak : Int64,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  if self.fund_construction.unwrap_or(self.fund_body)(peak) {
    Ok(())
  } else {
    Err(Capacity)
  }
}

///|
fn ClientNodeEffectJournalAccess::submission_decoder(
  self : Self,
) -> ((@publication_host.ClientSubmittedJournalConstruction) -> Result[
  Unit,
  @publication_host.ClientJournalDecodingIssue,
])? {
  self.fund_submission.map(fund => {
    stage => {
      client_fund_node_submitted_journal_decode(
        stage,
        fund,
        current=Some(self.current),
      )
    }
  })
}

///|
fn decode_node_effect_waiting_run(
  access : ClientNodeEffectJournalAccess,
  row : @publication_host.ClientJournalPhysicalRow,
) -> Result[
  (@publication_host.ClientRunJournalEncoding, String?, String?, Bool),
  ClientNodeEffectResolutionIssue,
] {
  @publication_host.decode_native_client_run_journal_row_with_checkpoint_companion(
    row.body,
    None,
    before_construction=Some(stage => {
      client_fund_node_run_journal_decode(stage, access.fund_run)
    }),
  )
  .map_err(issue => Decode(issue))
  .bind(decoded => {
    let (run, policy, observation, companion, legacy) = decoded
    if legacy is Some(_) {
      Err(Changed)
    } else {
      Ok((run, policy, observation, companion))
    }
  })
}

///|
fn node_checkpoint_reader(
  loan : @node_sqlite.SqliteRecordLoan,
  access : ClientNodeEffectJournalAccess,
  selected? : @publication_host.ClientJournalPointSelection,
) -> (String, String) -> Result[
  @publication_host.ClientJournalPhysicalRow?,
  ClientNodeEffectResolutionIssue,
] {
  let records = client_bind_node_publication_read(
    loan,
    access.fund_body,
    selected,
  )
  (namespace_name, key) => {
    let run_bound = @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
    let bound = if namespace_name == "client_checkpoint_id_index" {
      @publication_host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64()
    } else {
      @publication_host.client_saved_run_reference_point_extent(
        namespace_name, run_bound,
      ).unwrap_or(run_bound)
    }
    records.point(namespace_name, key, bound).map_err(issue => Read(issue))
  }
}

///|
fn read_node_effect_checkpoint(
  loan : @node_sqlite.SqliteRecordLoan,
  scope : ClientNodeEffectCheckpointScope,
  id : String,
  access : ClientNodeEffectJournalAccess,
  resume_binding : @checkpoint.ResumeBinding?,
) -> Result[
  @publication_host.ClientEffectCheckpointOriginal,
  ClientNodeEffectResolutionIssue,
] {
  let { namespace_id, authority_scope_cid, store_binding, } = scope
  let read = node_checkpoint_reader(loan, access)
  let key = @publication_host.client_checkpoint_locator_key(
    authority_scope_cid, id,
  )
  read("client_checkpoint_id_index", key).bind(value => {
    guard value is Some(locator) else { return Err(NotFound) }
    @publication_host.read_client_effect_checkpoint_original(
      namespace_id,
      authority_scope_cid,
      store_binding,
      locator,
      read,
      row => decode_node_effect_waiting_run(access, row),
      Changed,
      (bytes, nodes, depth) => {
        access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
      },
      match resume_binding {
        Some(binding) => @publication_host.ExactResumeBinding(binding)
        None => @publication_host.ConfiguredMetadata
      },
      fund_material_read=Some(peak => access.fund_saved_task(peak)),
      before_submission=access.submission_decoder(),
    ).bind(original => {
      match original {
        Some(selected) => Ok(selected)
        None => Err(NotFound)
      }
    })
  })
}

///|
/// The ordered index lends the page and its original rows in one Read.
/// A point lookup uses the same original admission and public summary.
#export_name("clientReadNodeCheckpointPage")
pub fn client_read_node_checkpoint_page(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  store_authority_cid : String,
  device : UInt64,
  inode : UInt64,
  after : String,
  limit : Int32,
  checkpoint_id : String?,
  at : String,
  access : ClientNodeEffectJournalAccess,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  guard (access.current)() &&
    @publication_host.client_publication_store_binding_body(
      namespace_id, store_authority_cid, device, inode,
    )
    is Ok(store_binding) &&
    @publication_host.client_checkpoint_pending_page(
      authority_scope_cid, after, limit,
    )
    is Ok(page) else {
    return Err(Changed)
  }
  fn fund(bytes, nodes, depth) {
    access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
  }
  fn emit(
    count : Int32,
    summary_bytes : Int32,
    render : (@encode.Writer) -> Result[Unit, ClientNodeEffectResolutionIssue],
  ) {
    let max_bytes = Int32::min(
      1048576,
      Int32::max(count * 16384, summary_bytes) + 1024,
    )
    let max_nodes = 16 + count * 128
    fund(max_bytes, max_nodes, 8).bind(_ => {
      let writer = @encode.writer(max_bytes, max_nodes, 8) catch {
        _ => return Err(Capacity)
      }
      render(writer).bind(_ => {
        Ok(@encode.finish(writer)) catch {
          _ => Err(Capacity)
        }
      })
    })
  }
  journal
  .read((rows, _) => {
    let reader = rows.record_reader()
    fn read_original(
      locator : @publication_host.ClientJournalPhysicalRow,
      read : (String, String) -> Result[
        @publication_host.ClientJournalPhysicalRow?,
        ClientNodeEffectResolutionIssue,
      ],
      observed_at : String?,
    ) {
      @publication_host.read_client_pending_run_checkpoint(
        namespace_id,
        authority_scope_cid,
        store_binding,
        locator,
        read,
        row => decode_node_effect_waiting_run(access, row),
        (definition, scope) => {
          guard node_model_scope_index_point(
              reader,
              definition,
              access.fund_body,
            )
            is Ok(Some(row)) &&
            @model.read_model_scope_index(row.revision, row.body) is Some(items) else {
            return Err(Changed)
          }
          Ok(items.any(item => item.scope_cid == scope))
        },
        Changed,
        fund,
        peak => access.fund_saved_task(peak),
        before_submission=access.submission_decoder(),
        observed_at~,
      )
    }
    match checkpoint_id {
      Some(id) => {
        if !after.is_empty() || limit != 1 || id.is_empty() || id.length() > 512 {
          return Err(Changed)
        }
        let read = node_checkpoint_reader(reader, access)
        let key = @publication_host.client_checkpoint_locator_key(
          authority_scope_cid, id,
        )
        let chosen = read("client_checkpoint_id_index", key).bind(locator => {
          match locator {
            Some(locator) => read_original(locator, read, Some(at))
            None => Ok(None)
          }
        })
        let summary_bytes = match chosen {
          Ok(Some(pending)) => pending.checkpoint.wire.length() * 3
          _ => 0
        }
        emit(1, summary_bytes, writer => {
          try {
            @encode.begin_object(writer)
            @encode.key(writer, "items")
            @encode.begin_array(writer)
            match chosen {
              Ok(Some(pending)) =>
                if !pending.write_summary(writer) {
                  return Err(Changed)
                }
              Ok(None) => ()
              Err(issue) => return Err(issue)
            }
            @encode.end_array(writer)
            @encode.end_object(writer)
            Ok(())
          } catch {
            _ => Err(Capacity)
          }
        })
      }
      None =>
        rows
        .read_pending_checkpoints(page, (bytes, count) => {
          (access.fund_body)(bytes) && (access.fund_nested)(0, count, 4)
        })
        .map_err(issue => {
          if issue is @node_sqlite.PointUnfunded {
            Capacity
          } else {
            Changed
          }
        })
        .bind(joined => {
          let count = Int32::min(joined.length(), limit)
          // The same joined Run already contains its Checkpoint wire. Budget
          // unusually long authored Unit names without another Store read.
          let mut summary_bytes = 0
          for index in 0..<count {
            for exact in joined[index].originals {
              if exact.namespace_name == "client_runs" {
                summary_bytes += Int32::max(16384, exact.row.body.length())
                break
              }
            }
          }
          emit(count, summary_bytes, writer => {
            page.write(
              writer,
              joined,
              selection => {
                for exact in selection.originals {
                  if exact.namespace_name != "client_checkpoint_id_index" {
                    continue
                  }
                  let read = node_checkpoint_reader(reader, access)
                  return read_original(
                    exact.row,
                    (namespace_name, key) => {
                      if namespace_name == "client_task_run_materials" {
                        read(namespace_name, key)
                      } else {
                        Ok(selection.read(namespace_name, key))
                      }
                    },
                    None,
                  ).bind(value => {
                    match value {
                      Some(original) => Ok(original)
                      None => Err(Changed)
                    }
                  })
                }
                Err(Changed)
              },
              Changed,
              observed_at=Some(at),
            )
          })
        })
    }
  })
  .map_err(issue => Loan(issue))
  .bind(result => result)
}

///|
fn node_checkpoint_review_parts(plaintext : Bytes) -> (String, BytesView)? {
  let delimiter = for index in 0..<plaintext.length().min(513) {
    if plaintext[index] == b'\n' {
      break Some(index)
    }
  } nobreak {
    None
  }
  guard delimiter is Some(split) && split > 0 else { return None }
  let checkpoint_id = @utf8.decode(plaintext[0:split]) catch {
    _ => return None
  }
  Some((checkpoint_id, plaintext[split + 1:]))
}

///|
/// Read the exact Review named by the standard Checkpoint. The same loan
/// selects the Checkpoint before returning authenticated bytes to the reader.
#export_name("clientReadNodeCheckpointReview")
pub fn client_read_node_checkpoint_review(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  store_authority_cid : String,
  device : UInt64,
  inode : UInt64,
  checkpoint_cid : String,
  at : String,
  limits : @checkpoint.WireLimits,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
) -> (String, String, Int32) {
  let unavailable = node_effect_journal_error("CheckpointReviewUnavailable")
  let too_large = node_effect_journal_error("CheckpointReviewTooLarge")
  let denied = node_effect_journal_error("CheckpointReviewDenied")
  let result = journal.read_snapshot(rows => {
    guard (access.current)() &&
      @publication_host.client_publication_store_binding_body(
        namespace_id, store_authority_cid, device, inode,
      )
      is Ok(store_binding) &&
      @publication.private_evidence_aad("review_projection", checkpoint_cid)
      is Some(aad) else {
      return Err(denied)
    }
    let reader = rows.record_reader()
    let read = node_checkpoint_reader(reader, access)
    fn selected_review(checkpoint_id : String) {
      let key = @publication_host.client_checkpoint_locator_key(
        authority_scope_cid, checkpoint_id,
      )
      guard read("client_checkpoint_id_index", key) is Ok(Some(locator)) else {
        return None
      }
      match
        @publication_host.read_client_checkpoint_review_original(
          namespace_id,
          authority_scope_cid,
          store_binding,
          locator,
          read,
          row => decode_node_effect_waiting_run(access, row),
          Changed,
          (bytes, nodes, depth) => {
            access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
          },
          peak => access.fund_saved_task(peak),
          before_submission=access.submission_decoder(),
        ) {
        Ok(original) => original
        Err(_) => None
      }
    }
    let plaintext = match
      read_node_private_evidence_bytes(
        rows,
        checkpoint_review_key(checkpoint_cid),
        checkpoint_review_reservation(checkpoint_cid),
        aad,
        storage,
        storage.fund,
      ) {
      Ok(Some(plaintext)) => plaintext
      Ok(None) => {
        let markers = client_bind_node_publication_read(
          reader,
          access.fund_body,
          None,
        )
        if node_expired_checkpoint_review_id(markers, checkpoint_cid)
          is Some(checkpoint_id) &&
          selected_review(checkpoint_id) is Some(original) &&
          node_expired_checkpoint_review_is_unavailable(
            original, checkpoint_cid,
          ) {
          return Err(unavailable)
        }
        return Err(denied)
      }
      Err(_) => return Err(unavailable)
    }
    guard node_checkpoint_review_parts(plaintext)
      is Some((checkpoint_id, bytes)) else {
      return Err(unavailable)
    }
    if bytes.length() > limits.max_wire_bytes {
      return Err(too_large)
    }
    guard selected_review(checkpoint_id) is Some(original) else {
      return Err(denied)
    }
    let artifact = match original {
      EffectReview(effect) => {
        guard access.fund_output(
            3 * bytes.length(),
            bytes.length().min(limits.max_nodes),
            limits.max_depth,
          )
          is Ok(_) else {
          return Err(unavailable)
        }
        let wire = @utf8.decode(bytes) catch { _ => return Err(unavailable) }
        guard effect.confirm_review_original(checkpoint_cid, wire, limits)
          is Ok(artifact) else {
          return Err(unavailable)
        }
        artifact
      }
      TargetReadReview(selected) | SourceReadReview(selected) => {
        let checkpoint = match selected {
          PendingEffect(waiting) => waiting.checkpoint
          ClosedEffect(closed) if closed.checkpoint.resolution_cid is Some(_) =>
            closed.checkpoint
          ClosedEffect(_) => return Err(denied)
        }
        guard checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
          access.fund_output(
            3 * bytes.length(),
            bytes.length().min(limits.max_nodes),
            limits.max_depth,
          )
          is Ok(_) else {
          return Err(unavailable)
        }
        let wire = @utf8.decode(bytes) catch { _ => return Err(unavailable) }
        guard @sha.text_hex(wire) is Ok(digest) &&
          "sha256:" + digest ==
          checkpoint.artifact.checkpoint.review_projection_cid else {
          return Err(unavailable)
        }
        checkpoint.artifact.checkpoint.review_projection_cid
      }
      ClosedModelReview(_) => return Err(unavailable)
      ModelReview(model) => {
        let (_, record) = @publication_host.client_model_waiting_originals(
          model,
        )
        guard record.artifact.checkpoint_cid == checkpoint_cid &&
          read_node_model_checkpoint_continuation(
            rows,
            record.artifact,
            access,
            storage,
            at,
          )
          is Ok(review) &&
          review.confirm_public_review(
            bytes.to_owned(),
            limits.max_wire_bytes,
            access.fund_nested,
            at,
            access.current,
          )
          is Ok(artifact) else {
          return Err(unavailable)
        }
        artifact
      }
    }
    Ok((artifact, @admitted.encode_canonical_base64(bytes), bytes.length()))
  })
  match result {
    Ok(Ok(wire)) => wire
    Ok(Err(cause)) => {
      @node_journal.abort_write(cause)
      panic()
    }
    Err(_) => {
      @node_journal.abort_write(unavailable)
      panic()
    }
  }
}

///|
fn read_node_configured_checkpoint(
  rows : @node_journal.ReadRows,
  scope : ClientNodeEffectCheckpointScope,
  checkpoint_id : String,
  access : ClientNodeEffectJournalAccess,
  effect_binding~ : @publication_host.ClientEffectWaitingBinding = @publication_host.ConfiguredMetadata,
  close_cancelled_model~ : Bool = false,
) -> Result[
  @publication_host.ClientCheckpointReviewOriginal?,
  ClientNodeEffectResolutionIssue,
] {
  read_node_configured_checkpoint_from_loan(
    rows.record_reader(),
    scope,
    checkpoint_id,
    access,
    effect_binding,
    close_cancelled_model,
  )
}

///|
fn read_node_configured_checkpoint_from_loan(
  loan : @node_sqlite.SqliteRecordLoan,
  scope : ClientNodeEffectCheckpointScope,
  checkpoint_id : String,
  access : ClientNodeEffectJournalAccess,
  effect_binding : @publication_host.ClientEffectWaitingBinding,
  close_cancelled_model : Bool,
  selected? : @publication_host.ClientJournalPointSelection,
) -> Result[
  @publication_host.ClientCheckpointReviewOriginal?,
  ClientNodeEffectResolutionIssue,
] {
  let { namespace_id, authority_scope_cid, store_binding, } = scope
  let read = node_checkpoint_reader(loan, access, selected?)
  let key = @publication_host.client_checkpoint_locator_key(
    authority_scope_cid, checkpoint_id,
  )
  let locator = match read("client_checkpoint_id_index", key) {
    Ok(Some(locator)) => locator
    Ok(None) => return Err(NotFound)
    Err(issue) => return Err(issue)
  }
  @publication_host.read_client_checkpoint_review_original(
    namespace_id,
    authority_scope_cid,
    store_binding,
    locator,
    read,
    row => decode_node_effect_waiting_run(access, row),
    Changed,
    (bytes, nodes, depth) => {
      access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
    },
    peak => access.fund_saved_task(peak),
    before_submission=access.submission_decoder(),
    effect_binding~,
    close_cancelled_model~,
  )
}

///|
fn read_node_configured_checkpoint_resolution(
  rows : @node_journal.ReadRows,
  input : ClientNodeEffectResolutionInput,
  checkpoint_id : String,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage?,
  limits : @checkpoint.WireLimits,
) -> Result[
  @publication_host.ClientConfiguredResolutionOriginal,
  ClientNodeEffectResolutionIssue,
] {
  read_node_configured_checkpoint(
    rows,
    input.scope,
    checkpoint_id,
    access,
    effect_binding=input.waiting_binding,
    close_cancelled_model=storage is None,
  ).bind(original => {
    match original {
      Some(EffectReview(effect)) =>
        Ok(@publication_host.EffectResolutionOriginal(effect))
      Some(TargetReadReview(read)) | Some(SourceReadReview(read)) =>
        Ok(@publication_host.ReadAccessResolutionOriginal(read))
      Some(ClosedModelReview(closed)) =>
        if storage is Some(_) {
          Ok(
            @publication_host.ClosedModelResolutionOriginal(
              closed.request,
              closed.checkpoint,
            ),
          )
        } else {
          Err(Changed)
        }
      Some(ModelReview(waiting)) => {
        let (_, record) = @publication_host.client_model_waiting_originals(
          waiting,
        )
        guard storage is Some(storage) &&
          record.artifact.checkpoint_cid == input.checkpoint_cid &&
          read_node_model_checkpoint_input(
            rows,
            record.artifact,
            limits,
            access,
            storage,
            input.at,
          )
          is Ok((binding, _, _, _)) else {
          return Err(Changed)
        }
        Ok(@publication_host.ModelResolutionOriginal(waiting, binding))
      }
      None => Err(NotFound)
    }
  })
}

///|
/// Join the signed target, waiting Run and original reviewer authority on
/// one Journal Read. The caller binds the physical verifier before signing.
pub fn client_prepare_node_checkpoint_resolution(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResolutionInput,
  services : ClientNodeEffectResolutionServices,
  limits : @checkpoint.WireLimits,
  storage~ : ClientNodeModelEvidenceStorage? = None,
) -> Result[
  @publication_host.ClientEffectResolutionAttestationOriginal,
  ClientNodeEffectResolutionIssue,
] {
  let { access, select_reviewer, verify, .. } = services
  @publication_host.prepare_client_configured_checkpoint_resolution(
    input.checkpoint_cid,
    input.resolution_wire,
    if input.approval_evidence_wire.is_empty() {
      None
    } else {
      Some(input.approval_evidence_wire)
    },
    input.at,
    access.current,
    limits,
    access.fund_nested,
    select_reviewer,
    id => {
      journal
      .read_snapshot(rows => {
        read_node_configured_checkpoint_resolution(
          rows, input, id, access, storage, limits,
        )
      })
      .map_err(cause => Loan(cause))
      .bind(result => result)
    },
    issue => Resolution(issue),
    actor_after_original=services.actor_after_original,
  ).bind(proof => {
    proof.verified(access.current, verify).map_err(_ => InvalidProof)
  })
}

///|
pub(all) struct ClientNodeEffectHostAttestation {
  hostKeyId : String
  signature : String
}

///|
/// The Host signs outside SQLite. One original Write applies the answer and
/// removes its pending index entry. An uncertain COMMIT confirms both changes.
fn client_commit_node_effect_resolution(
  journal : @node_journal.Journal,
  original : @publication_host.ClientEffectResolutionAttestationOriginal,
  services : ClientNodeEffectResolutionServices,
  limits : @checkpoint.WireLimits,
) -> @publication_host.ClientConfiguredEffectAnswer {
  let { access, attest, clock, .. } = services
  let pending = match original.configured_pending_order() {
    Ok(value) => value
    Err(_) => {
      @node_journal.abort_write(node_effect_journal_error("InvalidResolution"))
      panic()
    }
  }
  access.assert_current()
  guard original.attestation_preimage() is Some(preimage) else {
    @node_journal.abort_write(node_effect_journal_error("InvalidResolution"))
    panic()
  }
  let { hostKeyId, signature, } = attest(preimage)
  let mut decided = None
  let outcome = journal.commit_run_write(
    rows => {
      match
        original.prepare_configured_journal_decision(
          hostKeyId,
          signature,
          clock(),
          limits,
          stage => client_fund_node_run_journal_decode(stage, access.fund_run),
          (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
        ) {
        Ok((answer, plan)) => {
          decided = Some(answer)
          if answer is @publication_host.CloseExpiredCheckpoint &&
            original.waiting_checkpoint() is Some(checkpoint) {
            Some(
              retire_expired_node_checkpoint_review(
                rows, checkpoint, plan, access,
              ),
            )
          } else {
            Some(plan)
          }
        }
        Err(_) => {
          @node_journal.abort_write(
            node_effect_journal_error("InvalidResolution"),
          )
          panic()
        }
      }
    },
    () => access.assert_current(),
    retire=Some(pending),
  )
  require_node_effect_journal_commit(
    outcome, "CheckpointResolutionCommitUnknown",
  )
  decided.unwrap()
}

///|
pub(all) struct ClientNodeEffectResolutionServices {
  access : ClientNodeEffectJournalAccess
  select_reviewer : (String) -> @publication_host.ClientEffectResolutionReviewer?
  actor_after_original : Bool
  verify : (String, String, String) -> Bool
  attest : (String) -> ClientNodeEffectHostAttestation
  clock : () -> String
}

///|
pub(all) enum ClientNodeEffectResolutionReply {
  ResolvedEffect(@publication_host.ClientEffectResolutionJournalDecision)
  DuplicateEffect(
    @checkpoint.ResolutionDecision,
    String,
    String,
    ClientNodeCheckpointResumeTarget?,
    ClientNodeCheckpointResumeTarget?,
    ClientNodeCheckpointResumeTarget?,
  )
}

///|
pub(all) struct ClientNodeEffectResumeInput {
  scope : ClientNodeEffectCheckpointScope
  checkpoint_id : String
  checkpoint_cid : String
  claimant : String
  lease_ms : Int64
  resume_binding : @checkpoint.ResumeBinding
}

///|
/// The original Journal chooses and claims the same resume intent under one
/// Write. Protected dispatch remains a separate fenced operation.
#export_name("clientClaimNodeEffectResume")
pub fn client_claim_node_effect_resume(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeInput,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> @publication_host.ClientConfiguredEffectResumeStep {
  let mut claimed = None
  let outcome = journal.commit_run_write(
    rows => {
      guard read_node_effect_checkpoint(
          rows.record_reader(),
          input.scope,
          input.checkpoint_id,
          access,
          None,
        )
        is Ok(@publication_host.ClosedEffect(original)) &&
        original.checkpoint.artifact.checkpoint_cid == input.checkpoint_cid &&
        original.prepare_resume(
          input.claimant,
          clock(),
          input.lease_ms,
          input.resume_binding,
          (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
        )
        is Ok(step) else {
        @node_journal.abort_write(
          node_effect_journal_error("CheckpointResumeOriginalUnavailable"),
        )
        panic()
      }
      claimed = Some(step)
      match step {
        @publication_host.ReserveEffectResume(offer) => Some(offer.write)
        @publication_host.EffectResumeBusy
        | @publication_host.EffectResumeCompleted => None
      }
    },
    () => access.assert_current(),
  )
  require_node_effect_journal_commit(outcome, "CheckpointResumeCommitUnknown")
  claimed.unwrap()
}

///|
pub(all) struct ClientNodeEffectResumeAdmissionInput {
  scope : ClientNodeEffectCheckpointScope
  checkpoint_id : String
  checkpoint_cid : String
  intent_id : String
  claim : @checkpoint.ResumeClaim
  resume_binding : @checkpoint.ResumeBinding
}

///|
fn read_node_effect_resume_original(
  loan : @node_sqlite.SqliteRecordLoan,
  input : ClientNodeEffectResumeAdmissionInput,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  @publication_host.ClientEffectClosedOriginal,
  ClientNodeEffectResolutionIssue,
] {
  read_node_effect_checkpoint(
    loan,
    input.scope,
    input.checkpoint_id,
    access,
    None,
  ).bind(original => {
    guard original is @publication_host.ClosedEffect(selected) &&
      selected.checkpoint.artifact.checkpoint_cid == input.checkpoint_cid else {
      return Err(Changed)
    }
    Ok(selected)
  })
}

///|
pub(all) struct ClientNodeEffectResumeMaterials {
  admission : @publication_host.ClientEffectResumeAdmission
  original : @publication_host.ClientEffectResumeSubmission
  continuation : Bytes
  capture : ClientNodeEffectCaptureLocator
  ledger : FixedArray[@effect.EffectLedgerEntry]
}

///|
priv enum ClientNodeRecordedEffectOwner {
  RecordedCheckpointEffect(ClientNodeEffectCheckpointScope, String, String)
  RecordedDirectEffect(
    @publication_host.ClientRecordedDirectEffect,
    @publication_host.ClientJournalPhysicalExactRow,
  )
}

///|
pub struct ClientNodeRecordedEffectOriginal {
  priv owner : ClientNodeRecordedEffectOwner
  run : @publication_host.ClientJournalPhysicalRow
  preview_cid : String
  original : @publication_host.ClientEffectResumeSubmission
  continuation : String
  capture : ClientNodeEffectCaptureLocator
  ledger : FixedArray[@effect.EffectLedgerEntry]
  final_outcome : @publication_host.ClientCatalogEffectFinalOutcome?
  table_catalog : Bool
}

///|
fn read_node_catalog_effect_original(
  loan : @node_sqlite.SqliteRecordLoan,
  opened : ClientNodeRecordedEffectOriginal,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  @publication_host.ClientEffectClosedOriginal,
  ClientNodeEffectResolutionIssue,
] {
  guard opened.owner
    is RecordedCheckpointEffect(scope, checkpoint_id, checkpoint_cid) else {
    return Err(Changed)
  }
  read_node_effect_checkpoint(loan, scope, checkpoint_id, access, None).bind(value => {
    guard value is @publication_host.ClosedEffect(selected) &&
      selected.matches_catalog_reconciliation(checkpoint_cid, opened.run) else {
      return Err(Changed)
    }
    Ok(selected)
  })
}

///|
fn read_node_effect_original_submission(
  rows : @node_sqlite.SqliteRecordLoan,
  selected : @publication_host.ClientEffectClosedOriginal,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
) -> Result[
  @publication_host.ClientEffectResumeSubmission,
  ClientNodeEffectResolutionIssue,
] {
  let records = client_bind_node_publication_read(rows, access.fund_body, None)
  selected.read_resume_submission(
    target => {
      records
      .point(target.key.namespace_name, target.key.key, target.max_body_bytes)
      .map_err(issue => Read(issue))
    },
    (bytes, nodes, depth) => {
      access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
    },
    peak => access.fund_saved_task(peak),
    phase => client_fund_node_submitted_journal_decode(phase, fund_submission),
    Changed,
    fund_material_read=Some(peak => access.fund_saved_task(peak)),
  )
}

///|
pub struct ClientNodeCatalogEffectSelection {
  priv artifact : @checkpoint.SealedCheckpoint
  priv run : @publication_host.ClientJournalPhysicalRow
}

///|
/// Select the uncertain Effect on the existing authorized Read.
#export_name("clientSelectNodeCatalogEffect")
pub fn client_select_node_catalog_effect(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> Result[ClientNodeCatalogEffectSelection?, ClientNodeEffectResolutionIssue] {
  guard saved.effect_reconciliation_checkpoint() is Some(artifact) else {
    return Ok(None)
  }
  let (run, _) = saved.run()
  Ok(Some({ artifact, run, }))
}

///|
/// Reopen the exact uncertain Checkpoint. Only Table may look up a missing
/// observation. A row Effect can project its saved response only.
#export_name("clientOpenNodeCatalogEffectOriginal")
pub fn client_open_node_catalog_effect_original(
  journal : @node_journal.Journal,
  original : ClientNodeCatalogEffectSelection,
  namespace_id : String,
  authority_scope_cid : String,
  authority : String,
  device : UInt64,
  inode : UInt64,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  storage : ClientNodeModelEvidenceStorage,
  table_installed : Bool,
  row_installed : Bool,
) -> Result[ClientNodeRecordedEffectOriginal?, ClientNodeEffectResolutionIssue] {
  guard @publication_host.client_publication_store_binding_body(
      namespace_id, authority, device, inode,
    )
    is Ok(store_binding) else {
    return Err(Changed)
  }
  let scope = { namespace_id, authority_scope_cid, store_binding, }
  let { artifact, run, } = original
  let checkpoint_id = artifact.checkpoint.checkpoint_id
  let checkpoint_cid = artifact.checkpoint_cid
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let reader = rows.record_reader()
    read_node_effect_checkpoint(reader, scope, checkpoint_id, access, None).bind(value => {
        guard value is @publication_host.ClosedEffect(selected) &&
          selected.matches_catalog_reconciliation(checkpoint_cid, run) else {
          return Err(Changed)
        }
        read_node_effect_checkpoint_continuation(rows, artifact, storage).bind(bytes => {
          let continuation = @utf8.decode(bytes) catch {
            _ => return Err(Changed)
          }
          let version = node_effect_capture_provider_version(continuation)
          let table_catalog = node_effect_is_table_capture(version)
          guard (table_catalog && table_installed) ||
            (
              row_installed &&
              (
                version == Some("actql-installed-row-effect-continuation/0.1") ||
                version == Some("actql-installed-row-effect-routing/0.1")
              )
            ) else {
            return Ok(None)
          }
          if !table_catalog {
            let records = client_bind_node_publication_read(
              reader,
              access.fund_body,
              None,
            )
            match
              selected.has_unsettled_http_response((table, key, bound) => {
                records.point(table, key, bound)
              }) {
              Ok(true) => ()
              Ok(false) => return Ok(None)
              Err(issue) => return Err(Dispatch(issue))
            }
          }
          guard read_node_effect_capture_locator(rows, artifact, storage.fund)
            is Some(capture) else {
            return Err(Changed)
          }
          read_node_effect_original_submission(
            reader, selected, access, fund_submission,
          ).map(original => {
            Some({
              owner: RecordedCheckpointEffect(
                scope, checkpoint_id, checkpoint_cid,
              ),
              run,
              original,
              continuation,
              capture,
              preview_cid: artifact.checkpoint.required_artifact_cid,
              ledger: FixedArray::from_array(selected.checkpoint.effect_ledger),
              final_outcome: None,
              table_catalog,
            })
          })
        })
      },
    )
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
fn read_node_effect_checkpoint_continuation(
  rows : @node_journal.ReadRows,
  checkpoint : @checkpoint.SealedCheckpoint,
  storage : ClientNodeModelEvidenceStorage,
  selected~ : @publication_host.ClientJournalPointSelection? = None,
) -> Result[Bytes, ClientNodeEffectResolutionIssue] {
  let cid = checkpoint.checkpoint_cid
  guard @publication.private_evidence_aad(
      "continuation_record",
      checkpoint.checkpoint.continuation_state_cid,
    )
    is Some(aad) &&
    read_node_private_evidence_bytes(
      rows,
      effect_checkpoint_continuation_key(cid),
      effect_checkpoint_continuation_reservation(cid),
      aad,
      storage,
      storage.fund,
      selected~,
    )
    is Ok(Some(continuation)) &&
    "sha256:" + @sha.hex(continuation) ==
    checkpoint.checkpoint.continuation_state_cid else {
    return Err(Changed)
  }
  Ok(continuation)
}

///|
fn read_node_effect_captured_material(
  rows : @node_journal.ReadRows,
  checkpoint : @checkpoint.SealedCheckpoint,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[
  (Bytes, ClientNodeEffectCaptureLocator),
  ClientNodeEffectResolutionIssue,
] {
  guard read_node_effect_checkpoint_continuation(rows, checkpoint, storage)
    is Ok(continuation) &&
    read_node_effect_capture_locator(rows, checkpoint, storage.fund)
    is Some(capture) else {
    return Err(Changed)
  }
  Ok((continuation, capture))
}

///|
/// Read the claimed Run and its authenticated continuation and Capture in
/// one loan.
#export_name("clientAdmitNodeEffectResume")
pub fn client_admit_node_effect_resume(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  storage : ClientNodeModelEvidenceStorage,
  clock : () -> Int64,
) -> Result[ClientNodeEffectResumeMaterials, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let reader = rows.record_reader()
    read_node_effect_resume_original(reader, input, access).bind(selected => {
      selected
      .admit_resume(input.intent_id, input.claim, input.resume_binding, clock())
      .map_err(issue => ResumeAdmission(issue))
      .bind(admission => {
        read_node_effect_original_submission(
          reader, selected, access, fund_submission,
        ).bind(original => {
          read_node_effect_captured_material(
            rows,
            selected.checkpoint.artifact,
            storage,
          ).map(evidence => {
            let (continuation, capture) = evidence
            {
              admission,
              original,
              continuation,
              capture,
              ledger: FixedArray::from_array(selected.checkpoint.effect_ledger),
            }
          })
        })
      })
    })
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
pub(all) struct ClientNodeEffectSigningOriginal {
  original : @publication_host.ClientEffectCheckpointSigningOriginal
  summary_wire : String
  capture : ClientNodeEffectCaptureLocator
}

///|
/// Open the same captured material before any signing-use claim. Only the
/// exact pending Checkpoint and the selected account/Store can supply it.
#export_name("clientReadNodeEffectSigningOriginal")
pub fn client_read_node_effect_signing_original(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  store_authority_cid : String,
  device : UInt64,
  inode : UInt64,
  checkpoint_id : String,
  checkpoint_cid : String,
  binding : @checkpoint.ResumeBinding,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
  clock : () -> String,
) -> Result[ClientNodeEffectSigningOriginal, ClientNodeEffectResolutionIssue] {
  guard @publication_host.client_publication_store_binding_body(
      namespace_id, store_authority_cid, device, inode,
    )
    is Ok(store_binding) else {
    return Err(Changed)
  }
  let scope = { namespace_id, authority_scope_cid, store_binding, }
  journal
  .read_snapshot(rows => {
    access.assert_current()
    read_node_effect_checkpoint(
      rows.record_reader(),
      scope,
      checkpoint_id,
      access,
      Some(binding),
    ).bind(selected => {
      guard selected is @publication_host.PendingEffect(waiting) else {
        return Err(Changed)
      }
      let original = match waiting.signing_original(checkpoint_cid, clock()) {
        Ok(value) => value
        Err(_) => return Err(Changed)
      }
      read_node_effect_captured_material(rows, original.checkpoint, storage).bind(evidence => {
          let (_, capture) = evidence
          try {
            let writer = @encode.writer(16384, 128, 16)
            guard waiting.write_summary(writer) else { return Err(Changed) }
            let summary_wire = @encode.finish(writer)
            Ok({ original, summary_wire, capture, })
          } catch {
            _ => Err(Changed)
          }
        },
      )
    })
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
#export_name("clientAdmitNodeEffectSigningMaterials")
pub fn client_admit_node_effect_signing_materials(
  selected : ClientNodeEffectSigningOriginal,
  text_time : Bool,
  veca : Bool,
  rela : Bool,
  sga : Bool,
  tea : Bool,
  calendar : Bool,
  text_rank : Bool,
) -> Result[
  @publication_host.ClientEffectRunMaterials,
  ClientEffectOriginalBridgeIssue,
] {
  let original = selected.original
  client_program_admit_effect_run_materials(
    original.materials.materials_wire,
    @publication.publication_contract_identity(original.definition),
    text_time,
    veca,
    rela,
    sga,
    tea,
    calendar,
    text_rank,
    Some(original.request),
  )
}

///|
/// The proof-use journal of the already admitted pending Checkpoint. The
/// signer claims a use in this same Store before invoking the private key.
pub(all) struct ClientNodeEffectSigningRecords {
  read : () -> String?
  replace : (String?, String) -> String
}

///|
#export_name("clientBindNodeEffectSigningRecords")
pub fn client_bind_node_effect_signing_records(
  journal : @node_journal.Journal,
  selected : ClientNodeEffectSigningOriginal,
  access : ClientNodeEffectJournalAccess,
) -> ClientNodeEffectSigningRecords {
  let run = selected.original.run
  let key : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_local_signing",
    key: selected.original.checkpoint.checkpoint_cid,
  }
  let conflict = node_effect_journal_error("LocalSigningOriginalConflict")
  let mut cached : (@publication_host.ClientJournalPhysicalRow, String)? = None
  let read = () => {
    let result = journal
      .read_snapshot(rows => {
        access.assert_current()
        let reader = rows.record_reader()
        if !reader.matches(
            "client_runs",
            run.key,
            Some({ revision: run.revision, body: run.body, }),
          ) {
          return Err(conflict)
        }
        let read = client_bind_node_publication_read(
          reader,
          access.fund_body,
          None,
        )
        match read.point(key.namespace_name, key.key, 32768L) {
          Ok(None) => Ok(None)
          Ok(Some(row)) => {
            let wire = @utf8.decode(row.body) catch {
              _ => return Err(conflict)
            }
            Ok(Some((row, wire)))
          }
          Err(_) => Err(conflict)
        }
      })
      .bind(value => value)
    match result {
      Ok(value) => {
        cached = value
        value.map(entry => entry.1)
      }
      Err(cause) => {
        @node_journal.abort_write(cause)
        panic()
      }
    }
  }
  let replace = (previous : String?, next : String) => {
    guard cached.map(entry => entry.1) == previous else {
      @node_journal.abort_write(conflict)
      panic()
    }
    let limit = 32768
    guard next.length() <= limit &&
      (access.fund_body)(3L * next.length().to_int64()) else {
      @node_journal.abort_write(
        node_effect_journal_error("InvalidLocalSigningOperation"),
      )
      panic()
    }
    let body = @utf8.encode(next)
    if body.length() > limit {
      @node_journal.abort_write(
        node_effect_journal_error("InvalidLocalSigningOperation"),
      )
      panic()
    }
    let revision = cached.map(entry => entry.0.revision)
    let guards : FixedArray[@publication_host.ClientJournalPhysicalExactRow] = match
      cached {
      Some((row, _)) =>
        [
          { namespace_name: "client_runs", row: run, },
          { namespace_name: key.namespace_name, row, },
        ]
      None => [{ namespace_name: "client_runs", row: run, }]
    }
    let change : @publication_host.ClientJournalPhysicalMutation = {
      target: key,
      expected_revision: revision,
      body,
    }
    let outcome = journal.drive_write(
      (_rows, stage) => {
        access.assert_current()
        stage({ guards, mutations: [change], exact_replacement: None, })
      },
      () => (),
      cause => @node_journal.JournalFailed(cause),
    )
    match outcome {
      @publication_host.Committed(_) => {
        cached = Some(
          ({ key: key.key, revision: change.successor_revision(), body, }, next),
        )
        next
      }
      @publication_host.OutcomeUnknown(_, _) => {
        @node_journal.abort_write(
          node_effect_journal_error("LocalSigningUnknown"),
        )
        panic()
      }
      @publication_host.Conflict(_) => {
        @node_journal.abort_write(conflict)
        panic()
      }
      @publication_host.Unavailable(cause)
      | @publication_host.DefinitelyNotCommitted(cause) => {
        @node_journal.abort_write(cause)
        panic()
      }
    }
  }
  { read, replace, }
}

///|
pub(all) struct ClientNodeEffectTargetReadFailure {
  decision_action : String
  refusal_code : String
  assert_current : () -> Unit
}

///|
/// Complete a refused preparation on the original Journal before dispatch.
#export_name("clientRefuseUnsentNodeEffectResume")
pub fn client_refuse_unsent_node_effect_resume(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  definition_cid : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  target_read_failure : ClientNodeEffectTargetReadFailure?,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  if target_read_failure is Some(failure) {
    guard failure.decision_action == "deny" ||
      failure.refusal_code == "EffectTargetReadRepeatDeferralUnsupported" else {
      return Ok(None)
    }
    (failure.assert_current)()
  }
  refuse_node_unsent_effect_resume(
    journal,
    input,
    definition_cid,
    access,
    clock,
    None,
  )
}

///|
fn refuse_node_unsent_effect_resume(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  definition_cid : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  current_binding : @checkpoint.ResumeBinding?,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  let { scope, checkpoint_id, checkpoint_cid, .. } = input
  let mut proposal = None
  let outcome = journal.commit_run_write(
    rows => {
      let candidate = read_node_effect_checkpoint(
        rows.record_reader(),
        scope,
        checkpoint_id,
        access,
        None,
      ).bind(original => {
        match original {
          @publication_host.ClosedEffect(original) if original.checkpoint.artifact.checkpoint_cid ==
            checkpoint_cid =>
            original
            .prepare_unsent_refusal(
              definition_cid,
              input.intent_id,
              input.claim,
              clock(),
              (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
              revoked_binding=current_binding,
              stop_binding=current_binding,
            )
            .map(value => {
              let saved = original.checkpoint.binding
              // The refusal already checked the current claim. Report a
              // changed Account binding without granting a terminal Write.
              let denied = value.0 is @publication_host.EffectAlreadyEntered &&
                original.checkpoint.settlement_only &&
                current_binding is Some(binding) &&
                binding.environment_binding_cid == saved.environment_binding_cid &&
                binding.authorization_context_cid !=
                saved.authorization_context_cid
              (value.0, value.1, denied)
            })
            .map_err(issue => Resolution(issue))
          @publication_host.PendingEffect(original) if original.checkpoint.artifact.checkpoint_cid ==
            checkpoint_cid &&
            @publication.publication_contract_identity(original.run.definition) ==
            definition_cid =>
            Ok((@publication_host.EffectNoLongerResuming, None, false))
          _ => Err(Changed)
        }
      })
      proposal = Some(candidate)
      match candidate {
        Ok((_, plan, _)) => plan
        Err(_) => {
          @node_journal.abort_write(
            node_effect_journal_error("CheckpointResumeOriginalUnavailable"),
          )
          panic()
        }
      }
    },
    () => access.assert_current(),
  )
  if proposal is Some(Err(issue)) {
    return Err(issue)
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(
      outcome, "CheckpointRefusalCommitUnknown",
    )
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(_ => {
    guard proposal is Some(Ok((reply, _, denied))) else { return Err(Changed) }
    if denied {
      return Err(ResumeAuthorizationChanged)
    }
    match reply {
      @publication_host.ClosedUnsentEffect(state) =>
        Ok(
          Some(
            if state.status == @publication.Cancelled {
              "cancelled"
            } else {
              "failed"
            },
          ),
        )
      @publication_host.EffectAlreadyEntered
      | @publication_host.EffectNoLongerResuming => Ok(None)
    }
  })
}

///|
pub(all) struct ClientNodeCheckpointReplacementInput {
  request : @publication_host.ClientRequestIdentity
  previous_id : String
  store_binding : String
  claim : @checkpoint.ResumeClaim
  resume_binding : @checkpoint.ResumeBinding
  at : String
}

///|
/// Measure the closed row on the original Read before offering any Write.
#export_name("clientCommitNodeCheckpointReplacement")
pub fn client_commit_node_checkpoint_replacement(
  journal : @node_journal.Journal,
  input : ClientNodeCheckpointReplacementInput,
  next_wire : String,
  effect_authorization : @publication_host.ClientEffectCheckpointAuthorization?,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  @publication_host.ClientCheckpointJournalRecord,
  ClientNodeEffectResolutionIssue,
] {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 4096,
    max_depth: 64,
  }
  if next_wire.length() > limits.max_wire_bytes ||
    !(access.fund_nested)(
      next_wire.length() * 3,
      limits.max_nodes,
      limits.max_depth,
    ) {
    return Err(Capacity)
  }
  guard @checkpoint.seal_checkpoint_body(next_wire, limits) is Ok(next) else {
    return Err(Changed)
  }
  let run_key = @publication_host.client_request_scope_cid(input.request)
  let authority = @publication_host.client_request_authority_scope_cid(
    input.request,
  )
  let locator_key = @publication_host.client_checkpoint_locator_key(
    authority,
    input.previous_id,
  )
  let candidate = journal
    .read_snapshot(rows => {
      access.assert_current()
      let records = client_bind_node_publication_read(
        rows.record_reader(),
        access.fund_body,
        None,
      )
      records
      .point(
        "client_runs",
        run_key,
        @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      )
      .map_err(issue => Read(issue))
      .bind(before => {
        records
        .point(
          "client_checkpoint_id_index",
          locator_key,
          @publication_host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
        )
        .map_err(issue => Read(issue))
        .bind(selected => {
          guard (before, selected) is (Some(before), Some(selected)) else {
            return Err(NotFound)
          }
          @publication_host.prepare_client_checkpoint_replacement(
            before,
            selected,
            input.claim,
            input.resume_binding,
            input.store_binding,
            clock(),
            next,
            input.at,
            access.fund_nested,
            stage => client_fund_node_run_journal_decode(stage, access.fund_run),
            effect_authorization~,
          ).map_err(issue => Replacement(issue))
        })
      })
    })
    .map_err(cause => Loan(cause))
    .bind(value => value)
  candidate.bind(selected => {
    let mut lease_ended = false
    let outcome = journal.commit_run_write(
      _ => {
        match selected.write_plan(clock()) {
          Ok(plan) => Some(plan)
          Err(_) => {
            lease_ended = true
            None
          }
        }
      },
      () => access.assert_current(),
    )
    @node_journal.attempt(() => {
      require_node_effect_journal_commit(
        outcome, "CheckpointReplacementCommitUnknown",
      )
    })
    .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
    .bind(_ => {
      if lease_ended {
        Err(Replacement(@publication_host.ReplacementLeaseEnded))
      } else {
        Ok(selected.next)
      }
    })
  })
}

///|
/// The proof and the Write stay on the same installed Journal.
fn client_submit_node_checkpoint_resolution(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResolutionInput,
  services : ClientNodeEffectResolutionServices,
  limits : @checkpoint.WireLimits,
  storage~ : ClientNodeModelEvidenceStorage? = None,
) -> Result[ClientNodeEffectResolutionReply, ClientNodeEffectResolutionIssue] {
  client_prepare_node_checkpoint_resolution(
    journal,
    input,
    services,
    limits,
    storage~,
  ).bind(original => {
    match original.closed_answer() {
      Some(@publication_host.RepeatAnswer(decision, checkpoint, resolution)) => {
        fn resume_target(value) {
          let (checkpoint_id, run_definition_cid) = value
          {
            scope: input.scope,
            checkpoint_id,
            checkpoint_cid: checkpoint,
            run_definition_cid,
          }
        }
        Ok(
          DuplicateEffect(
            decision,
            checkpoint,
            resolution,
            original.pending_approved_resume().map(resume_target),
            original.pending_model_resume().map(resume_target),
            original.pending_read_resume().map(resume_target),
          ),
        )
      }
      Some(@publication_host.ConflictingAnswer) => Err(ConflictingAnswer)
      Some(@publication_host.ExpiredAnswer) => Err(ExpiredAnswer)
      None =>
        @node_journal.attempt(() => {
          client_commit_node_effect_resolution(
            journal, original, services, limits,
          )
        })
        .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
        .bind(answer => {
          match answer {
            @publication_host.AnswerDecision(decision) =>
              Ok(ResolvedEffect(decision))
            @publication_host.CloseExpiredCheckpoint => Err(ExpiredAnswer)
          }
        })
    }
  })
}

///|
pub(all) struct ClientNodeEffectAnswerInput {
  checkpointCid : String
  resolutionWire : String
  approvalEvidenceWire : String
}

///|
fn client_node_checkpoint_refusal(
  issue : ClientNodeEffectResolutionIssue,
) -> (String, String) {
  match issue {
    ConflictingAnswer => ("conflicting", "CheckpointResolutionConflict")
    ExpiredAnswer => ("expired", "CheckpointExpired")
    NotFound => ("invalid", "CheckpointNotFound")
    InvalidProof | Resolution(@publication_host.ReviewerActorMismatch) =>
      ("invalid", "ResolutionAuthenticationFailed")
    Resolution(@publication_host.ReviewerRefused) =>
      ("invalid", "AnswerPrincipalMismatch")
    Resolution(
      @publication_host.Resolution(
        @checkpoint.CheckpointBindingMismatch("checkpoint_cid"),
      ),
    ) => ("invalid", "ResolutionCheckpointMismatch")
    Loan(cause) | Commit(cause) => {
      @node_journal.abort_write(cause)
      panic()
    }
    _ => ("invalid", "InvalidResolution")
  }
}

///|
/// Admit a signed answer against an installation that has no persisted Runs.
/// An absent original cannot authenticate or commit the answer.
#export_name("clientResolveNodeCheckpointWithoutOriginal")
pub fn client_resolve_node_checkpoint_without_original(
  answer : ClientNodeEffectAnswerInput,
  at : String,
  current : () -> Bool,
  fund_input : (Int32, Int32, Int32) -> Bool,
  select_reviewer : (String) -> @publication_host.ClientEffectResolutionReviewer?,
) -> String {
  let no_original : Result[
    @publication_host.ClientConfiguredResolutionOriginal,
    ClientNodeEffectResolutionIssue,
  ] = Err(NotFound)
  let result = @publication_host.prepare_client_configured_checkpoint_resolution(
    answer.checkpointCid,
    answer.resolutionWire,
    Some(answer.approvalEvidenceWire),
    at,
    current,
    @checkpoint.installed_checkpoint_wire_limits(),
    fund_input,
    select_reviewer,
    _ => no_original,
    issue => Resolution(issue),
    actor_after_original=true,
  )
  let (status, reason) = match result {
    Err(issue) => client_node_checkpoint_refusal(issue)
    Ok(_) => ("invalid", "InvalidResolution")
  }
  (
    {
      "checkpointCid": Json(answer.checkpointCid),
      "status": Json(status),
      "reason": Json(reason),
    } : Json).stringify()
}

///|
pub(all) struct ClientNodeEffectLiveMaterials {
  cid : String
  materials : @publication_host.ClientEffectRunMaterials
}

///|
#export_name("clientNodeEffectLiveMaterials")
pub fn client_node_effect_live_materials(
  issued : @publication_host.ClientEffectJournalMaterials,
) -> ClientNodeEffectLiveMaterials {
  { cid: issued.cid(), materials: issued.originals(), }
}

///|
pub(all) struct ClientNodeCheckpointResumeTarget {
  scope : ClientNodeEffectCheckpointScope
  checkpoint_id : String
  checkpoint_cid : String
  run_definition_cid : String
}

///|
pub(all) struct ClientNodeCheckpointResumeCandidate {
  target : ClientNodeCheckpointResumeTarget
  ready_at_ms : Int64
}

///|
pub(all) struct ClientNodeCheckpointResumePage {
  effects : FixedArray[ClientNodeCheckpointResumeCandidate]
  targets : FixedArray[ClientNodeCheckpointResumeCandidate]
  models : FixedArray[ClientNodeCheckpointResumeCandidate]
  waiting_reviews : FixedArray[ClientNodeCheckpointResumeCandidate]
  next : String
}

///|
/// Locate approved continuations after a lost answer or Host restart. An ID index
/// key is only an address. The original Run and closed Checkpoint must agree.
#export_name("clientReadNodeCheckpointResumePage")
pub fn client_read_node_checkpoint_resume_page(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  store_authority_cid : String,
  device : UInt64,
  inode : UInt64,
  after : String,
  include_model : Bool,
  access : ClientNodeEffectJournalAccess,
) -> Result[ClientNodeCheckpointResumePage, ClientNodeEffectResolutionIssue] {
  guard @publication_host.client_publication_store_binding_body(
      namespace_id, store_authority_cid, device, inode,
    )
    is Ok(store_binding) &&
    (access.current)() else {
    return Err(Changed)
  }
  let scope = { namespace_id, authority_scope_cid, store_binding, }
  let table = "client_checkpoint_id_index"
  journal
  .read((rows, _) => {
    let loan = rows.record_reader()
    let keys = loan.keys_after(table, after, 16)
    let records = client_bind_node_publication_read(
      loan,
      access.fund_body,
      None,
    )
    let read = node_checkpoint_reader(loan, access)
    fn fund(bytes, nodes, depth) {
      access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
    }
    let effects = []
    let targets = []
    let models = []
    let waiting_reviews = []
    for key in keys {
      let locator = match
        records.point(
          table,
          key,
          @publication_host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
        ) {
        Ok(Some(row)) => row
        Ok(None) => return Err(Changed)
        Err(issue) => return Err(Read(issue))
      }
      if locator.revision != 0L {
        continue
      }
      match fund(locator.body.length(), 4096, 64) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      guard @publication_host.decode_client_checkpoint_locator(locator)
        is Ok(original) else {
        return Err(Changed)
      }
      let request = original.request
      if @publication_host.client_request_authority_scope_cid(request) !=
        authority_scope_cid {
        continue
      }
      let run_key = @publication_host.client_request_scope_cid(request)
      let row = match read("client_runs", run_key) {
        Ok(Some(row)) => row
        Ok(None) => return Err(Changed)
        Err(issue) => return Err(issue)
      }
      let decoded = match decode_node_effect_waiting_run(access, row) {
        Ok(decoded) => decoded
        Err(issue) => return Err(issue)
      }
      if decoded.0.effect_material_originals is None && !include_model {
        continue
      }
      match
        @publication_host.read_client_checkpoint_review_original(
          namespace_id,
          authority_scope_cid,
          store_binding,
          locator,
          (name, key) => {
            if name == "client_runs" && key == run_key {
              Ok(Some(row))
            } else {
              read(name, key)
            }
          },
          _ => Ok(decoded),
          Changed,
          fund,
          peak => access.fund_saved_task(peak),
          before_submission=access.submission_decoder(),
          close_cancelled_model=true,
        ) {
        Ok(Some(@publication_host.EffectReview(ClosedEffect(closed)))) =>
          if closed.pending_approved_run()
            is Some((checkpoint_id, checkpoint_cid, run_definition_cid)) &&
            closed.checkpoint.resume_intent is Some(intent) {
            effects.push({
              target: {
                scope,
                checkpoint_id,
                checkpoint_cid,
                run_definition_cid,
              },
              ready_at_ms: intent.lease_expires_ms,
            })
          }
        Ok(Some(@publication_host.TargetReadReview(ClosedEffect(closed))))
        | Ok(Some(@publication_host.SourceReadReview(ClosedEffect(closed)))) =>
          if closed.pending_approved_read_run()
            is Some((checkpoint_id, checkpoint_cid, run_definition_cid)) &&
            closed.checkpoint.resume_intent is Some(intent) {
            targets.push({
              target: {
                scope,
                checkpoint_id,
                checkpoint_cid,
                run_definition_cid,
              },
              ready_at_ms: intent.lease_expires_ms,
            })
          }
        Ok(Some(@publication_host.ClosedModelReview(closed))) => {
          let checkpoint = closed.checkpoint
          if checkpoint.state.status == @publication.Resuming &&
            checkpoint.resume_intent is Some(intent) &&
            intent.state != @checkpoint.ResumeCompleted &&
            checkpoint.artifact.checkpoint.subject
            is @checkpoint.RunUnit(run_definition_cid~, ..) {
            models.push({
              target: {
                scope,
                checkpoint_id: checkpoint.artifact.checkpoint.checkpoint_id,
                checkpoint_cid: checkpoint.artifact.checkpoint_cid,
                run_definition_cid,
              },
              ready_at_ms: intent.lease_expires_ms,
            })
          }
        }
        Ok(Some(review)) => {
          guard review.waiting_original() is Some((run, checkpoint, _)) else {
            continue
          }
          let artifact = checkpoint.artifact
          let ready_at = if run.cancellation_requested() &&
            review is ModelReview(_) {
            Some(0L)
          } else {
            checkpoint.expiry_milliseconds()
          }
          guard ready_at is Some(expires) &&
            artifact.checkpoint.subject
            is @checkpoint.RunUnit(run_definition_cid~, ..) else {
            return Err(Changed)
          }
          waiting_reviews.push({
            target: {
              scope,
              checkpoint_id: artifact.checkpoint.checkpoint_id,
              checkpoint_cid: artifact.checkpoint_cid,
              run_definition_cid,
            },
            ready_at_ms: expires,
          })
        }
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    Ok({
      next: if keys.length() == 16 {
        keys[15]
      } else {
        ""
      },
      effects: FixedArray::from_array(effects),
      targets: FixedArray::from_array(targets),
      models: FixedArray::from_array(models),
      waiting_reviews: FixedArray::from_array(waiting_reviews),
    })
  })
  .map_err(issue => Loan(issue))
  .bind(result => result)
}

///|
pub(all) struct ClientNodeEffectOpenedResume {
  input : ClientNodeEffectResumeAdmissionInput
  material : ClientNodeEffectResumeMaterials
}

///|
pub struct ClientNodeEffectRevalidation {
  definition : @publication.PublicationContract
  request : @publication_host.ClientRequestIdentity
  locator : ClientNodeEffectCaptureLocator
  stop_input : ClientNodeEffectResumeAdmissionInput?
  priv original : @publication_host.ClientEffectClosedOriginal
  priv input : ClientNodeEffectResumeAdmissionInput
}

///|
pub struct ClientNodeEffectResumeSelection {
  opened : ClientNodeEffectOpenedResume?
  revoked : ClientNodeEffectRevalidation?
}

///|
fn select_node_effect_revalidation(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[ClientNodeEffectRevalidation?, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    read_node_effect_resume_original(rows.record_reader(), input, access).bind(original => {
      let checkpoint = original.checkpoint
      let partial = original.has_partially_applied_effect()
      guard original.companion &&
        checkpoint.settlement_only &&
        checkpoint.binding != input.resume_binding &&
        original.owns_resume_claim(input.intent_id, input.claim) &&
        original.current is Some((_, (run, _, _))) &&
        !run.cancellation_requested() &&
        !checkpoint.effect_ledger.is_empty() &&
        checkpoint.unknown_effects.is_empty() &&
        (
          checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared) ||
          partial
        ) else {
        return Ok(None)
      }
      guard read_node_effect_capture_locator(
          rows,
          checkpoint.artifact,
          storage.fund,
        )
        is Some(locator) else {
        return Err(Changed)
      }
      Ok(
        Some({
          definition: run.definition,
          request: run.request,
          locator,
          stop_input: if partial {
            Some({ ..input, resume_binding: checkpoint.binding, })
          } else {
            None
          },
          original,
          input,
        }),
      )
    })
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
/// The revoked claim can only issue a failed receipt for the original Preview.
/// The Run and its exact receipt witness still guard the terminal Write.
#export_name("clientCloseNodeEffectRevalidation")
pub fn client_close_node_effect_revalidation(
  journal : @node_journal.Journal,
  selected : ClientNodeEffectRevalidation,
  preview : @publication.EffectPreviewIdentity,
  definition_cid : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  @publication_host.ClientEffectRevalidationReceipt?,
  ClientNodeEffectResolutionIssue,
] {
  let mut receipt = None
  let mut issue : ClientNodeEffectResolutionIssue? = None
  let outcome = journal.commit_run_write(
    rows => {
      let input = selected.input
      let original = selected.original
      let fund = (bytes, nodes, depth) => {
        access.fund_output(bytes, nodes, depth)
      }
      let planned = if selected.stop_input is Some(_) {
        let records = client_bind_node_publication_read(
          rows.record_reader(),
          access.fund_body,
          None,
        )
        original
        .prepare_partial_revalidation_refusal(
          definition_cid,
          input.intent_id,
          input.claim,
          input.resume_binding,
          preview,
          clock,
          (namespace_name, key, bound) => {
            records.point(namespace_name, key, bound)
          },
          fund,
        )
        .map(value => Some(value))
        .map_err(cause => ClientNodeEffectResolutionIssue::Dispatch(cause))
      } else {
        original
        .prepare_unsent_revalidation_refusal(
          definition_cid,
          input.intent_id,
          input.claim,
          input.resume_binding,
          preview,
          clock(),
          fund,
        )
        .map_err(cause => Resolution(cause))
      }
      match planned {
        Ok(None) => None
        Ok(Some((issued, plan))) => {
          receipt = Some(issued)
          Some(plan)
        }
        Err(cause) => {
          issue = Some(cause)
          @node_journal.abort_write(
            node_effect_journal_error("EffectTerminalOriginalUnavailable"),
          )
          None
        }
      }
    },
    () => access.assert_current(),
  )
  if issue is Some(cause) {
    return Err(cause)
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, "EffectTerminalCommitUnknown")
    receipt
  }).map_err(cause => Commit(cause))
}

///|
pub(all) struct ClientNodeEffectResumeDescription {
  checkpoint_wire : String
  continuation : String
  capture : ClientNodeEffectCaptureLocator
  intent_id : String
  claimant : String
  generation : Int64
  resolution_cid : String
  verified_resolution_cid : String
  reviewer_id : String
  decision_subject_cid : String
  configuration_cid : String?
  requested_claims : FixedArray[String]
  observed_claims : FixedArray[String]
  approval_expires_at : String?
  lease_expires_ms : Int64
  admitted_at : String
}

///|
/// Project the original authority for the installed provider gate. No
/// physical send is entered until the Journal confirms its dispatch claim.
#export_name("clientDescribeNodeEffectResume")
pub fn client_describe_node_effect_resume(
  opened : ClientNodeEffectOpenedResume,
) -> Result[ClientNodeEffectResumeDescription, ClientNodeEffectResolutionIssue] {
  let { admission, continuation, capture, .. } = opened.material
  let approval = admission.approval
  Ok({
    checkpoint_wire: admission.checkpoint.wire,
    continuation: @utf8.decode(continuation),
    capture,
    intent_id: admission.intent_id,
    claimant: admission.claim.claimant,
    generation: admission.claim.generation,
    resolution_cid: approval.resolution_cid,
    verified_resolution_cid: approval.verified_resolution_cid,
    reviewer_id: approval.reviewer_id,
    decision_subject_cid: admission.authorization.decision_subject_cid,
    configuration_cid: admission.authorization.configuration_cid,
    requested_claims: FixedArray::from_array(
      admission.authorization.requested_claims.map(
        @checkpoint.checkpoint_requirement_token,
      ),
    ),
    observed_claims: FixedArray::from_array(approval.claims),
    approval_expires_at: approval.expires_at,
    lease_expires_ms: admission.lease_expires_ms,
    admitted_at: admission.admitted_at,
  }) catch {
    _ => Err(Changed)
  }
}

///|
/// Claim the exact approved target and reopen its authenticated material on
/// the same Journal. Neither action is a physical Effect dispatch.
#export_name("clientOpenNodeEffectResume")
pub fn client_open_node_effect_resume(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  claimant : String,
  lease_ms : Int64,
  resume_binding : @checkpoint.ResumeBinding,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  storage : ClientNodeModelEvidenceStorage,
  clock : () -> Int64,
) -> Result[ClientNodeEffectResumeSelection?, ClientNodeEffectResolutionIssue] {
  let { scope, checkpoint_id, checkpoint_cid, run_definition_cid, } = target
  @node_journal.attempt(() => {
    client_claim_node_effect_resume(
      journal,
      {
        scope,
        checkpoint_id,
        checkpoint_cid,
        claimant,
        lease_ms,
        resume_binding,
      },
      access,
      clock,
    )
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(reply => {
    match reply {
      @publication_host.EffectResumeBusy
      | @publication_host.EffectResumeCompleted => Ok(None)
      @publication_host.ReserveEffectResume(offer) => {
        let input : ClientNodeEffectResumeAdmissionInput = {
          scope,
          checkpoint_id,
          checkpoint_cid,
          intent_id: offer.intent_id,
          claim: offer.claim,
          resume_binding,
        }
        match
          client_admit_node_effect_resume(
            journal, input, access, fund_submission, storage, clock,
          ) {
          Ok(material) =>
            Ok(Some({ opened: Some({ input, material, }), revoked: None, }))
          Err(ResumeAdmission(@publication_host.ResumeSettlementOnly)) =>
            select_node_effect_revalidation(journal, input, access, storage).bind(revoked => {
                match revoked {
                  Some(_) => Ok(Some({ opened: None, revoked, }))
                  None =>
                    refuse_node_unsent_effect_resume(
                      journal,
                      input,
                      run_definition_cid,
                      access,
                      clock,
                      Some(resume_binding),
                    ).bind(status => {
                      if status is Some(_) {
                        Ok(None)
                      } else {
                        Err(
                          ResumeAdmission(
                            @publication_host.ResumeSettlementOnly,
                          ),
                        )
                      }
                    })
                }
              },
            )
          Err(issue) => Err(issue)
        }
      }
    }
  })
}

///|
pub(all) struct ClientNodeEffectAnswer {
  wire : String
  committed_run_definition_cid : String?
  resume_target : ClientNodeCheckpointResumeTarget?
  model_resume_target : ClientNodeCheckpointResumeTarget?
  target_resume_target : ClientNodeCheckpointResumeTarget?
}

///|
/// Return one standard Client answer and its exact newly approved target
/// after the original resolution Write or its verified same-attempt return.
#export_name("clientResolveNodeCheckpoint")
pub fn client_resolve_node_checkpoint(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  store_authority_cid : String,
  device : UInt64,
  inode : UInt64,
  resume_binding : @checkpoint.ResumeBinding?,
  answer : ClientNodeEffectAnswerInput,
  services : ClientNodeEffectResolutionServices,
  storage : ClientNodeModelEvidenceStorage?,
  installed_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
) -> ClientNodeEffectAnswer {
  let { checkpointCid, resolutionWire, approvalEvidenceWire, } = answer
  let store_binding = match
    @publication_host.client_publication_store_binding_body(
      namespace_id, store_authority_cid, device, inode,
    ) {
    Ok(binding) => binding
    Err(_) => {
      @node_journal.abort_write(
        node_effect_journal_error("CheckpointStoreUnavailable"),
      )
      panic()
    }
  }
  let scope = { namespace_id, authority_scope_cid, store_binding, }
  fn refused(status : String, reason : String) -> ClientNodeEffectAnswer {
    let wire = (
      {
        "checkpointCid": Json(checkpointCid),
        "status": Json(status),
        "reason": Json(reason),
      } : Json).stringify()
    {
      wire,
      committed_run_definition_cid: None,
      resume_target: None,
      model_resume_target: None,
      target_resume_target: None,
    }
  }
  let answer_without_account = installed_policy.can_answer_without_account(
    authority_scope_cid,
  )
  let waiting_binding = match resume_binding {
    Some(binding) if !answer_without_account =>
      @publication_host.ExactResumeBinding(binding)
    None if answer_without_account => @publication_host.ConfiguredMetadata
    _ => return refused("invalid", "InvalidResolution")
  }
  fn answered(
    status : String,
    decision : @checkpoint.ResolutionDecision,
    cid : String,
    committed_run_definition_cid : String?,
    resume_target : ClientNodeCheckpointResumeTarget?,
    model_resume_target : ClientNodeCheckpointResumeTarget?,
    target_resume_target : ClientNodeCheckpointResumeTarget?,
  ) -> ClientNodeEffectAnswer {
    let disposition = if decision == @checkpoint.Approved {
      "approved"
    } else {
      "rejected"
    }
    let wire = (
      {
        "checkpointCid": Json(checkpointCid),
        "status": Json(status),
        "decision": Json(disposition),
        "resolutionCid": Json(cid),
      } : Json).stringify()
    {
      wire,
      committed_run_definition_cid,
      resume_target: if answer_without_account {
        None
      } else {
        resume_target
      },
      model_resume_target: if answer_without_account {
        None
      } else {
        model_resume_target
      },
      target_resume_target: if answer_without_account {
        None
      } else {
        target_resume_target
      },
    }
  }
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  match
    client_submit_node_checkpoint_resolution(
      journal,
      {
        scope,
        waiting_binding,
        checkpoint_cid: checkpointCid,
        resolution_wire: resolutionWire,
        approval_evidence_wire: approvalEvidenceWire,
        at: (services.clock)(),
      },
      services,
      limits,
      storage~,
    ) {
    Ok(ResolvedEffect(receipt)) => {
      let run_definition_cid = @publication.publication_contract_identity(
        receipt.definition,
      )
      let target = receipt.verified.resume_intent_id.map(_ => {
        scope,
        checkpoint_id: receipt.checkpoint_id,
        checkpoint_cid: receipt.verified.checkpoint_cid,
        run_definition_cid,
      })
      answered(
        "committed",
        receipt.verified.decision,
        receipt.verified.resolution_cid,
        Some(run_definition_cid),
        if receipt.checkpoint_kind == @checkpoint.EffectSet {
          target
        } else {
          None
        },
        if receipt.checkpoint_kind == @checkpoint.ModelInvocation {
          target
        } else {
          None
        },
        if receipt.checkpoint_kind == @checkpoint.ReadAccess {
          target
        } else {
          None
        },
      )
    }
    Ok(DuplicateEffect(decision, _, cid, effect, model, target)) =>
      answered("duplicate", decision, cid, None, effect, model, target)
    Err(issue) => {
      let (status, reason) = client_node_checkpoint_refusal(issue)
      refused(status, reason)
    }
  }
}

///|
fn require_node_effect_journal_commit(
  outcome : @publication_host.ClientJournalCommitObservation[
    @publication_host.ClientJournalOriginalDataStamp,
    @node_journal.HostError,
    @node_journal.HostError,
    @node_journal.HostError,
  ],
  unknown : String,
) -> Unit {
  match outcome {
    @publication_host.Committed(_) => ()
    @publication_host.Conflict(cause)
    | @publication_host.DefinitelyNotCommitted(cause)
    | @publication_host.Unavailable(cause)
    | @publication_host.OutcomeUnknown(_, Some(cause)) =>
      @node_journal.abort_write(cause)
    @publication_host.OutcomeUnknown(_, None) =>
      @node_journal.abort_write(node_effect_journal_error(unknown))
  }
}

///|
extern "js" fn node_effect_journal_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), { code })"
