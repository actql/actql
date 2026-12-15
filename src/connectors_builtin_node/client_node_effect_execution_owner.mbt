///|
#external
priv type NodeEffectLiveMaterials

///|
extern "js" fn new_node_effect_live_materials() -> NodeEffectLiveMaterials = "() => new WeakMap()"

///|
extern "js" fn NodeEffectLiveMaterials::read(
  self : Self,
  prepared : NodeEffectResumePrepared,
) -> NodeEffectResumeMaterial = "(records, prepared) => records.get(prepared)"

///|
extern "js" fn NodeEffectLiveMaterials::write(
  self : Self,
  prepared : NodeEffectResumePrepared,
  cid : String,
  materials : NodeEffectResumeReference,
  capacity : NodeEffectResumeReference,
) -> Unit = "(records, prepared, cid, materials, publicationCapacity) => { records.set(prepared, {cid, materials, publicationCapacity}); }"

///|
struct NodeEffectExecutionOwner {
  live_materials : NodeEffectLiveMaterials
  mut content_store : @js_async.Promise[NodeEffectResumeReference]?
}

///|
#export_name("clientOwnNodeEffectExecution")
pub fn client_own_node_effect_execution() -> NodeEffectExecutionOwner {
  { live_materials: new_node_effect_live_materials(), content_store: None, }
}

///|
#export_name("clientReadNodeEffectLiveMaterial")
pub fn client_read_node_effect_live_material(
  owner : NodeEffectExecutionOwner,
  prepared : NodeEffectResumePrepared,
) -> NodeEffectResumeMaterial {
  owner.live_materials.read(prepared)
}

///|
#export_name("clientRetainNodeEffectLiveMaterial")
pub fn client_retain_node_effect_live_material(
  owner : NodeEffectExecutionOwner,
  prepared : NodeEffectResumePrepared,
  cid : String,
  materials : NodeEffectResumeReference,
  publication_capacity : NodeEffectResumeReference,
) -> Unit {
  owner.live_materials.write(prepared, cid, materials, publication_capacity)
}

///|
#export_name("clientBorrowNodeEffectContentStore")
pub fn client_borrow_node_effect_content_store(
  owner : NodeEffectExecutionOwner,
  open : () -> @js_async.Promise[NodeEffectResumeReference],
) -> @js_async.Promise[NodeEffectResumeReference] {
  match owner.content_store {
    Some(original) => original
    None => {
      let original = open()
      owner.content_store = Some(original)
      original
    }
  }
}

///|
pub(all) struct NodeOrdinaryEffectPorts {
  compiler_available : Bool
  current : () -> Bool
  compatible : (NodeEffectResumePrepared) -> Bool
  assert_owned : (NodeEffectResumePrepared) -> Unit
  prepare_model : (NodeEffectResumePrepared) -> Unit
  request_identity : (NodeEffectResumePrepared) -> NodeEffectResumeReference
  clock : () -> Double
  issue : (NodeEffectResumePrepared, NodeEffectResumeReference, String, String) -> NodeEffectResumeReference
  has_model : (NodeEffectResumePrepared) -> Bool
  adopt_model : (NodeEffectResumeReference) -> NodeEffectResumeReference
  issue_materials : (NodeEffectResumeReference) -> @publication_host.ClientEffectJournalMaterials
  has_content : (NodeEffectResumePrepared) -> Bool
  prepare_definition : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  prepare_content_definition : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  read_managed : (NodeEffectResumePrepared, NodeEffectResumeReference) -> NodeEffectResumeReference
  fund_candidate : () -> (Int64, Int64) -> Bool
  start_current : (NodeEffectResumeReference, String) -> Bool
}

///|
extern "js" fn effect_prepared_present(
  prepared : NodeEffectResumePrepared,
) -> Bool = "prepared => typeof prepared === 'object' && prepared !== null"

///|
extern "js" fn effect_issued_objects_present(
  issued : NodeEffectResumeReference,
) -> Bool = "({definition, compilation}) => typeof definition === 'object' && definition !== null && typeof compilation === 'object' && compilation !== null"

///|
extern "js" fn effect_timestamp(time : Double) -> String = "time => new Date(time).toISOString()"

///|
extern "js" fn no_node_effect_value() -> NodeEffectResumeReference = "() => undefined"

///|
extern "js" fn effect_preparation_facts(
  issued : NodeEffectResumeReference,
  prepared : NodeEffectResumePrepared,
  identity : NodeEffectResumeReference,
  model_compiled : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "(issued, prepared, identity, modelCompiled) => Object.freeze({...issued, prepared, identity, modelCompiled})"

///|
extern "js" fn effect_publication_capacity(
  definition : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "definition => definition.publicationCapacity"

///|
extern "js" fn effect_live_material_reference(
  materials : @publication_host.ClientEffectRunMaterials,
) -> NodeEffectResumeReference = "materials => materials"

///|
extern "js" fn ordinary_node_effect_preparation(
  facts : NodeEffectResumeReference,
  managed : NodeEffectResumeReference,
  capacity : NodeEffectResumeReference,
  materials : @publication_host.ClientEffectJournalMaterials,
  start : Double,
  max_records : Int32,
  fund_candidate : (Int64, Int64) -> Bool,
  start_current : (String) -> Bool,
) -> NodeEffectResumeReference =
  #|(facts, managed, publicationCapacity, materials, startedAt, maxRecords, fundCandidate, startCurrent) =>
  #|  Object.freeze({requested: facts.identity, definition: facts.definition, facts, managed,
  #|    publicationCapacity, modelCompiled: facts.modelCompiled, startCurrent,
  #|    firstWrite: {managedRun: managed.value, materials, startedAt, maxRecords, fundCandidate}})

///|
extern "js" fn reject_node_effect_execution(
  cause : @node_journal.HostError,
) -> NodeEffectResumeReference = "cause => Promise.reject(cause)"

///|
#export_name("clientPrepareOrdinaryNodeEffect")
pub fn client_prepare_ordinary_node_effect(
  owner : NodeEffectExecutionOwner,
  prepared : NodeEffectResumePrepared,
  max_records : Int32,
  ports : NodeOrdinaryEffectPorts,
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      guard ports.compiler_available &&
        effect_prepared_present(prepared) &&
        restore_effect_port(ports.current) &&
        restore_effect_port(() => (ports.compatible)(prepared)) else {
        raise effect_restore_unavailable("ClientProgramUnsupported")
      }
      restore_effect_port(() => (ports.assert_owned)(prepared))
      restore_effect_port(() => (ports.prepare_model)(prepared))
      let identity = restore_effect_port(() => {
        (ports.request_identity)(prepared)
      })
      guard !identity.absent() else {
        raise effect_restore_unavailable("ClientProgramNeedsInputs")
      }
      let start = (ports.clock)()
      let issued = restore_effect_port(() => {
        (ports.issue)(
          prepared,
          identity,
          effect_timestamp(start),
          effect_timestamp(start + 86400000.0),
        )
      })
      guard effect_issued_objects_present(issued) else {
        raise effect_restore_unavailable("ClientProgramUnsupported")
      }
      let model_compiled = if restore_effect_port(() => {
          (ports.has_model)(prepared)
        }) {
        restore_effect_port(() => (ports.adopt_model)(issued))
      } else {
        no_node_effect_value()
      }
      let facts = effect_preparation_facts(
        issued, prepared, identity, model_compiled,
      )
      let materials = restore_effect_port(() => (ports.issue_materials)(facts))
      let definition = if restore_effect_port(() => {
          (ports.has_content)(prepared)
        }) {
        await_effect_restore_port(() => {
          (ports.prepare_content_definition)(facts)
        })
      } else {
        await_effect_restore_port(() => (ports.prepare_definition)(facts))
      }
      let capacity = effect_publication_capacity(definition)
      guard !capacity.absent() else {
        raise effect_restore_unavailable(
          "HostEffectResultPublicationUnavailable",
        )
      }
      let managed = restore_effect_port(() => {
        (ports.read_managed)(prepared, identity)
      })
      let live = client_node_effect_live_materials(materials)
      owner.live_materials.write(
        prepared,
        live.cid,
        effect_live_material_reference(live.materials),
        capacity,
      )
      let fund = restore_effect_port(ports.fund_candidate)
      ordinary_node_effect_preparation(
        facts,
        managed,
        capacity,
        materials,
        start,
        max_records,
        fund,
        at => (ports.start_current)(issued, at),
      )
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
#external
priv type NodeEffectSourcePayloads

///|
extern "js" fn new_node_effect_source_payloads() -> NodeEffectSourcePayloads = "() => new Map()"

///|
extern "js" fn NodeEffectSourcePayloads::read(
  self : Self,
  loan : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "(payloads, loan) => payloads.get(loan)"

///|
extern "js" fn NodeEffectSourcePayloads::write(
  self : Self,
  loan : NodeEffectResumeReference,
  payload : NodeEffectResumeReference,
  source : NodeEffectResumeReference,
) -> Unit = "(payloads, loan, payload, source) => { payloads.set(loan, {payload, source}); }"

///|
extern "js" fn effect_source_payload(
  value : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "value => value.payload"

///|
extern "js" fn effect_source_payload_size(
  payload : NodeEffectResumeReference,
) -> Int64 = "payload => payload.physical.size"

///|
extern "js" fn effect_source_holding(
  payload : NodeEffectResumeReference,
) -> String = "payload => payload.material"

///|
extern "js" fn effect_source_assert_current(
  payload : NodeEffectResumeReference,
) -> Unit = "payload => payload.physical.assertCurrent()"

///|
extern "js" fn new_effect_capture_rows() -> NodeEffectResumeReference = "() => []"

///|
extern "js" fn keep_effect_payload_row(
  rows : NodeEffectResumeReference,
  payload : NodeEffectResumeReference,
) -> NodeEffectResumeReference =
  #|(rows, {point, row, prepared}) => {
  #|  rows.push({namespace_name: point.namespace, row: {key: point.key, ...row}});
  #|  return prepared;
  #|}

///|
extern "js" fn keep_effect_source_share(
  shares : NodeEffectResumeReference,
  prior : NodeEffectResumeReference,
  current : NodeEffectResumeReference,
) -> Unit = "(shares, prior, member_source) => { shares.push({original: prior.source, member_source}); }"

///|
struct NodeEffectRunCustody {
  run_definition_cid : String
  original_current : () -> Unit
  direct_current : () -> Unit
  mut direct_committed : Bool
  mut result_capture : NodeEffectResumeReference?
  mut waiting_capture : NodeEffectResumeReference?
  mut waiting_checkpoint : NodeEffectResumeReference?
  source_payloads : NodeEffectSourcePayloads
  originals : NodeEffectResumeReference
  source_shares : NodeEffectResumeReference
}

///|
#export_name("clientOwnNodeEffectRun")
pub fn client_own_node_effect_run(
  run_definition_cid : String,
  original_current : () -> Unit,
  direct_current : () -> Unit,
) -> NodeEffectRunCustody {
  {
    run_definition_cid,
    original_current,
    direct_current,
    direct_committed: false,
    result_capture: None,
    waiting_capture: None,
    waiting_checkpoint: None,
    source_payloads: new_node_effect_source_payloads(),
    originals: new_effect_capture_rows(),
    source_shares: new_effect_capture_rows(),
  }
}

///|
#export_name("clientAssertNodeEffectRunCurrent")
pub fn client_assert_node_effect_run_current(
  run : NodeEffectRunCustody,
) -> Unit {
  if run.direct_committed {
    (run.direct_current)()
  } else {
    (run.original_current)()
  }
}

///|
#export_name("clientKeepNodeEffectResultCapture")
pub fn client_keep_node_effect_result_capture(
  run : NodeEffectRunCustody,
  capture : NodeEffectResumeReference,
) -> Unit {
  run.result_capture = Some(capture)
}

///|
#export_name("clientKeepNodeEffectPayload")
pub fn client_keep_node_effect_payload(
  run : NodeEffectRunCustody,
  payload : NodeEffectResumeReference,
) -> NodeEffectResumeReference {
  keep_effect_payload_row(run.originals, payload)
}

///|
#export_name("clientReadNodeEffectSourcePayload")
pub fn client_read_node_effect_source_payload(
  run : NodeEffectRunCustody,
  loan : NodeEffectResumeReference,
  max_bytes : Int64,
) -> NodeEffectResumeReference {
  let entry = run.source_payloads.read(loan)
  if !entry.absent() {
    let payload = effect_source_payload(entry)
    if effect_source_payload_size(payload) <= max_bytes {
      effect_source_assert_current(payload)
      return payload
    }
  }
  @node_journal.abort_write(
    @node_journal.coded_error("HostEffectResultPublicationUnavailable"),
  )
  no_node_effect_value()
}

///|
#export_name("clientRetainNodeEffectSourcePayload")
pub fn client_retain_node_effect_source_payload(
  run : NodeEffectRunCustody,
  loan : NodeEffectResumeReference,
  shared_holding : String?,
  original : () -> NodeEffectResumeReference,
  seal : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ],
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      guard run.result_capture is Some(capture) else {
        raise effect_restore_unavailable(
          "HostEffectResultPublicationUnavailable",
        )
      }
      restore_effect_port(() => client_assert_node_effect_run_current(run))
      let raw = restore_effect_port(original)
      if shared_holding is Some(cid) {
        let prior = run.source_payloads.read(loan)
        guard !prior.absent() else {
          raise effect_restore_unavailable(
            "HostEffectResultPublicationUnavailable",
          )
        }
        let payload = effect_source_payload(prior)
        guard effect_source_holding(payload) == cid else {
          raise effect_restore_unavailable(
            "HostEffectResultPublicationUnavailable",
          )
        }
        restore_effect_port(() => effect_source_assert_current(payload))
        keep_effect_source_share(run.source_shares, prior, raw)
      } else {
        let payload = await_effect_restore_port(() => seal(capture))
        restore_effect_port(() => client_assert_node_effect_run_current(run))
        run.source_payloads.write(loan, payload, raw)
        keep_effect_payload_row(run.originals, payload) |> ignore
      }
      no_node_effect_value()
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
#export_name("clientRetainNodeEffectDependency")
pub fn client_retain_node_effect_dependency(
  run : NodeEffectRunCustody,
  seal : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ],
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      guard run.result_capture is Some(capture) else {
        raise effect_restore_unavailable(
          "HostEffectResultPublicationUnavailable",
        )
      }
      restore_effect_port(() => client_assert_node_effect_run_current(run))
      let payload = await_effect_restore_port(() => seal(capture))
      restore_effect_port(() => client_assert_node_effect_run_current(run))
      keep_effect_payload_row(run.originals, payload)
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
extern "js" fn node_effect_waiting_capture(
  originals : NodeEffectResumeReference,
  claims : NodeEffectResumeReference,
  publish : NodeEffectResumeReference,
  shares : NodeEffectResumeReference,
  max_bytes : Int32,
) -> NodeEffectResumeReference = "(originals, claims, publish, source_shares, source_record_bytes) => ({originals, claims, publish, source_shares, source_record_bytes})"

///|
#export_name("clientKeepNodeEffectWaitingCapture")
pub fn client_keep_node_effect_waiting_capture(
  run : NodeEffectRunCustody,
  claims : NodeEffectResumeReference,
  publish : NodeEffectResumeReference,
  max_bytes : Int32,
) -> Unit {
  run.waiting_capture = Some(
    node_effect_waiting_capture(
      run.originals,
      claims,
      publish,
      run.source_shares,
      max_bytes,
    ),
  )
}

///|
struct NodeEffectHeldReview {
  mut evidence : (NodeEffectResumeReference, String)?
}

///|
#export_name("clientOwnNodeEffectReview")
pub fn client_own_node_effect_review() -> NodeEffectHeldReview {
  { evidence: None, }
}

///|
#export_name("clientHoldNodeEffectReview")
pub fn client_hold_node_effect_review(
  run : NodeEffectRunCustody,
  held : NodeEffectHeldReview,
  run_definition_cid : String,
  review : NodeEffectResumeReference,
  continuation : String,
) -> Unit {
  if run_definition_cid != run.run_definition_cid {
    @node_journal.abort_write(
      @node_journal.coded_error("EffectContinuationRunMismatch"),
    )
  }
  held.evidence = Some((review, continuation))
}

///|
#export_name("clientPersistNodeEffectReview")
pub fn client_persist_node_effect_review(
  run : NodeEffectRunCustody,
  held : NodeEffectHeldReview,
  signed : Bool,
  with_capture : Bool,
  write : (String, NodeEffectResumeReference, NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ],
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      guard signed &&
        held.evidence is Some((review, continuation)) &&
        (!with_capture || run.waiting_capture is Some(_)) else {
        raise effect_restore_unavailable("OriginalEffectReviewUnavailable")
      }
      held.evidence = None
      let record = await_effect_restore_port(() => {
        write(
          continuation,
          review,
          run.waiting_capture.unwrap_or(no_node_effect_value()),
        )
      })
      run.waiting_checkpoint = Some(record)
      record
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
pub(all) struct NodeDirectEffectExecutionPorts {
  prepare : () -> NodeEffectResumeReference
  preparation_refusal : (@node_journal.HostError) -> Bool
  observe_pre_effect_failure : () -> Unit
  retain_capture : () -> Unit
  publish_capture : (
    NodeEffectResumeReference,
    (NodeEffectResumeReference) -> @js_async.Promise[NodeEffectResumeReference],
  ) -> @js_async.Promise[NodeEffectResumeReference]
  reserve : (NodeEffectResumeReference, NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  commit_prepared : (NodeEffectResumeReference, NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  acknowledge_resume : (() -> Unit)?
  apply : (
    NodeEffectResumeReference,
    NodeEffectResumeReference,
    NodeEffectReceiptHeads,
  ) -> @js_async.Promise[NodeEffectResumeReference]
  read_receipts : (NodeEffectResumeReference) -> @publication_host.ClientDirectEffectReceipts
  publish_result : (
    NodeEffectResumeReference,
    @publication_host.ClientDirectEffectReceipts,
  ) -> Unit
  queue_source_retirement : () -> Unit
}

///|
struct NodeEffectReceiptHeads {
  entries : Map[String, NodeEffectResumeReference]
}

///|
#export_name("clientKeepNodeEffectReceiptHeads")
pub fn client_keep_node_effect_receipt_heads(
  heads : NodeEffectReceiptHeads,
  entries : FixedArray[NodeEffectResumeReference],
  locator : (NodeEffectResumeReference) -> String,
) -> Unit {
  for entry in entries {
    heads.entries[locator(entry)] = entry
  }
}

///|
#export_name("clientReadNodeEffectReceiptHead")
pub fn client_read_node_effect_receipt_head(
  heads : NodeEffectReceiptHeads,
  cid : String,
) -> NodeEffectResumeReference {
  heads.entries.get(cid).unwrap_or(no_node_effect_value())
}

///|
extern "js" fn node_effect_set_status(
  status : String,
) -> NodeEffectResumeReference = "status => ({status})"

///|
#export_name("clientRunNodeDirectEffect")
pub fn client_run_node_direct_effect(
  run : NodeEffectRunCustody,
  ports : NodeDirectEffectExecutionPorts,
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      restore_effect_port(() => client_assert_node_effect_run_current(run))
      let apply = match @node_journal.attempt(ports.prepare) {
        Ok(value) => value
        Err(cause) => {
          if restore_effect_port(() => (ports.preparation_refusal)(cause)) {
            restore_effect_port(ports.observe_pre_effect_failure)
            return node_effect_set_status("failed_without_effect_dispatch")
          }
          raise NodeEffectRestoreHostFailure(cause)
        }
      }
      restore_effect_port(ports.retain_capture)
      guard run.waiting_capture is Some(capture) else {
        raise effect_restore_unavailable("OriginalEffectReviewUnavailable")
      }
      let reservation : Ref[NodeEffectResumeReference?] = Ref(None)
      let confirmed = await_effect_restore_port(() => {
        (ports.publish_capture)(capture, locator => {
          @js_async.Promise::from_async(() => {
            try {
              reservation.val = Some(
                await_effect_restore_port(() => {
                  (ports.reserve)(capture, locator)
                }),
              )
              no_node_effect_value()
            } catch {
              NodeEffectRestoreHostFailure(cause) =>
                reject_node_effect_execution(cause)
            }
          })
        })
      })
      guard reservation.val is Some(reserved) else {
        raise effect_restore_unavailable("OriginalEffectReviewUnavailable")
      }
      let prepared = await_effect_restore_port(() => {
        (ports.commit_prepared)(reserved, confirmed)
      })
      if ports.acknowledge_resume is Some(acknowledge) {
        run.direct_committed = true
        restore_effect_port(acknowledge)
      }
      let heads = { entries: Map([]), }
      await_effect_restore_port(() => (ports.apply)(apply, prepared, heads))
      |> ignore
      let receipts = restore_effect_port(() => (ports.read_receipts)(prepared))
      match client_direct_effect_receipt_disposition(receipts) {
        1 => node_effect_set_status("needs_reconciliation")
        0 => {
          restore_effect_port(() => (ports.publish_result)(prepared, receipts))
          restore_effect_port(ports.queue_source_retirement)
          node_effect_set_status("published")
        }
        _ => {
          restore_effect_port(ports.queue_source_retirement)
          node_effect_set_status("failed_effect_set")
        }
      }
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
extern "js" fn node_effect_run_status(
  value : NodeEffectResumeReference,
) -> String? = "value => value?.status"

///|
extern "js" fn node_effect_run_checkpoint(
  result : NodeEffectResumeReference,
  checkpoint : NodeEffectResumeReference,
) -> NodeEffectResumeReference = "(result, checkpoint) => ({...result, checkpoint})"

///|
extern "js" fn node_effect_run_has_checkpoint(
  result : NodeEffectResumeReference,
) -> Bool = "result => 'checkpoint' in result"

///|
#export_name("clientRunNodeEffectWithTarget")
pub fn client_run_node_effect_with_target(
  run : NodeEffectRunCustody,
  needs_reconciliation : Bool,
  read_target : () -> @js_async.Promise[NodeEffectResumeReference],
  execute : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ],
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      let target = await_effect_restore_port(read_target)
      let result = await_effect_restore_port(() => execute(target))
      match node_effect_run_status(result) {
        Some("waiting_checkpoint") =>
          if run.waiting_checkpoint is Some(checkpoint) {
            node_effect_run_checkpoint(result, checkpoint)
          } else if node_effect_run_has_checkpoint(result) {
            node_effect_run_checkpoint(result, result.checkpoint_value())
          } else {
            no_node_effect_value()
          }
        Some("failed_without_effect_dispatch" | "failed_effect_set") => result
        Some("needs_reconciliation") if needs_reconciliation => result
        _ => no_node_effect_value()
      }
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
extern "js" fn NodeEffectResumeReference::checkpoint_value(
  self : Self,
) -> NodeEffectResumeReference = "result => result.checkpoint"

///|
pub(all) struct NodeEffectComputationRequirements {
  acquired : Bool
  source_free_result_policy : Bool
}

///|
#export_name("clientNodeEffectComputationRequirements")
pub fn client_node_effect_computation_requirements(
  model : Bool,
  acquisitions : Int32,
  serialization : Int32,
) -> NodeEffectComputationRequirements {
  {
    acquired: model || acquisitions != 0 || serialization != 0,
    source_free_result_policy: model && acquisitions == 0,
  }
}

///|
#export_name("clientNodeEffectRunStore")
pub fn client_node_effect_run_store(
  has_content : Bool,
  open_content : () -> @js_async.Promise[NodeEffectResumeReference],
  default_store : NodeEffectResumeReference,
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      if has_content {
        await_effect_restore_port(open_content)
      } else {
        default_store
      }
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
pub(all) struct NodeEffectComputationPorts {
  open_source_free : () -> @js_async.Promise[NodeEffectResumeReference]
  acquisition : () -> NodeEffectResumeReference
  prepare_model_inputs : () -> @js_async.Promise[NodeEffectResumeReference]
  source_selection : () -> NodeEffectResumeReference
  borrow_keyed_store : () -> @js_async.Promise[NodeEffectResumeReference]
  borrow_source_content : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  prepare_source_continuation : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  open_acquired : (
    NodeEffectResumeReference,
    NodeEffectResumeReference,
    NodeEffectResumeReference,
    NodeEffectResumeReference,
    NodeEffectResumeReference,
  ) -> @js_async.Promise[NodeEffectResumeReference]
}

///|
#export_name("clientOpenNodeEffectComputation")
pub fn client_open_node_effect_computation(
  run : NodeEffectRunCustody,
  acquired : Bool,
  resumed_model : Bool,
  needs_keyed_store : Bool,
  captures_source : Bool,
  ports : NodeEffectComputationPorts,
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      if !acquired {
        return await_effect_restore_port(ports.open_source_free)
      }
      let acquisition = restore_effect_port(ports.acquisition)
      if !resumed_model {
        await_effect_restore_port(ports.prepare_model_inputs) |> ignore
      }
      restore_effect_port(() => client_assert_node_effect_run_current(run))
      let plan = restore_effect_port(ports.source_selection)
      let keyed = if needs_keyed_store {
        await_effect_restore_port(ports.borrow_keyed_store)
      } else {
        no_node_effect_value()
      }
      let content = await_effect_restore_port(() => {
        (ports.borrow_source_content)(keyed)
      })
      let continuation = if captures_source {
        await_effect_restore_port(() => {
          (ports.prepare_source_continuation)(acquisition)
        })
      } else {
        no_node_effect_value()
      }
      await_effect_restore_port(() => {
        (ports.open_acquired)(acquisition, plan, keyed, content, continuation)
      })
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
pub(all) struct NodeEffectCapturePublicationPorts {
  fund : () -> Bool
  prepare : () -> @js_async.Promise[NodeEffectResumeReference]
  commit : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  abort : (NodeEffectResumeReference) -> @js_async.Promise[
    NodeEffectResumeReference,
  ]
  report_abort_failure : (@node_journal.HostError) -> Unit
  observed_checkpoint : (() -> @js_async.Promise[NodeEffectResumeReference])?
}

///|
#export_name("clientPublishNodeEffectCapture")
pub fn client_publish_node_effect_capture(
  checkpoint : Bool,
  resumed : Bool,
  ports : NodeEffectCapturePublicationPorts,
) -> @js_async.Promise[NodeEffectResumeReference] {
  @js_async.Promise::from_async(() => {
    try {
      guard restore_effect_port(ports.fund) else {
        raise effect_restore_unavailable(
          "ClientEffectCheckpointEvidenceUnavailable",
        )
      }
      let owner = await_effect_restore_port(ports.prepare)
      let retained = await_effect_restore_port(() => (ports.commit)(owner)) catch {
        NodeEffectRestoreHostFailure(cause) => {
          let _ = await_effect_restore_port(() => (ports.abort)(owner)) catch {
            NodeEffectRestoreHostFailure(cleanup) => {
              restore_effect_port(() => (ports.report_abort_failure)(cleanup))
              no_node_effect_value()
            }
          }
          raise NodeEffectRestoreHostFailure(cause)
        }
      }
      if checkpoint && resumed && ports.observed_checkpoint is Some(notify) {
        await_effect_restore_port(notify) |> ignore
      }
      retained
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_effect_execution(cause)
    }
  })
}

///|
#export_name("clientRetainNodeLocalFileEffectRun")
pub fn client_retain_node_local_file_effect_run(
  installed : Bool,
  capture : NodeEffectResumePrepared,
  retain : () -> Unit,
) -> Unit {
  if installed {
    if !effect_prepared_present(capture) {
      @node_journal.abort_write(
        @node_journal.coded_error("ForeignInstalledLocalFileEffectRun"),
      )
    }
    retain()
  }
}
