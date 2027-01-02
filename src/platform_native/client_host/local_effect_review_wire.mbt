///|
pub(all) struct NativeLocalEffectReviewMaterials {
  materials : @host.ClientEffectRunMaterials
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  schema_wires : Array[String]
  codec_cids : Array[String]
  manifest : @publication.PublicationContract
  receipt : @publication.PublicationContract
  captured : @publication.PreparedCapturedEffectRun
  preview_identity : @publication.EffectPreviewIdentity
  review_wire : String
  authoring_cid : String
  store_authority : String
  snapshots : Array[@publication.CapturedResultSnapshot]
  connector_recovery : Array[@host.EffectConnectorRecovery]
}

///|
fn NativeLocalEffectReviewMaterials::captured_contract(
  self : Self,
) -> @publication.PublicationContract {
  @publication.prepared_captured_effect_run_contract(self.captured)
}

///|
fn NativeLocalEffectReviewMaterials::emit_continuation(
  self : Self,
  writer : @encode.Writer,
  request : @host.ClientRequestIdentity,
  review_projection_cid : String?,
  preview_wire_cid : String,
) -> Unit raise @encode.EncodeFailure {
  @host.emit_client_effect_capture_reference(
    writer,
    request,
    self.materials.run_definition,
    self.invocation,
    self.definitions,
    self.artifacts,
    self.derivations,
    self.orderings,
    self.retentions,
    self.schema_wires,
    self.codec_cids,
    self.manifest,
    self.receipt,
    self.captured_contract(),
    self.authoring_cid,
    preview_wire_cid,
    connector_recovery=self.connector_recovery,
    review_projection_cid~,
  )
}

///|
fn NativeLocalEffectReviewMaterials::emit_direct_continuation(
  self : Self,
  writer : @encode.Writer,
  request : @host.ClientRequestIdentity,
  preview_wire_cid : String,
) -> Unit raise @encode.EncodeFailure {
  @host.emit_client_installed_effect_continuation(
    writer,
    self.materials.run_definition,
    @host.client_effect_compilation_unit_id(self.materials.compilation),
    @publication.effect_preview_semantic_identity(self.preview_identity),
    provider => {
      self.emit_continuation(provider, request, None, preview_wire_cid)
    },
  )
}

///|
fn NativeLocalJournalCapture::prepare_direct_effect_continuation_wire(
  self : Self,
  original : NativeLocalEffectReviewMaterials,
  request : @host.ClientRequestIdentity,
  limits : @checkpoint.WireLimits,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard original.materials.request == Some(request) &&
    @scalar.utf8_length_within(original.review_wire, limits.max_wire_bytes)
    is Some(preview_bytes) else {
    return Err(CustodyLost)
  }
  match
    self.prepare_model_entry_construction(
      Some(preview_bytes),
      nodes=limits.max_nodes,
      depth=limits.max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let preview_wire_cid = "sha256:" +
    @sha.hex(@utf8.encode(original.review_wire))
  try {
    let measure = @encode.measuring_writer(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    original.emit_direct_continuation(measure, request, preview_wire_cid)
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
    match
      self.prepare_model_entry_construction(
        Some(bytes),
        nodes~,
        depth~,
        retain_output=true,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let writer = @encode.writer(bytes, nodes, depth)
    original.emit_direct_continuation(writer, request, preview_wire_cid)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(ConfigurationLimit)
  }
}

///|
pub enum NativeEffectReviewOrigin {
  StartedEffectReview(NativeClientWorkFirstStart)
  RecoveredModelEffectReview(
    NativeModelCompletionOwner,
    @host.ClientModelResumePreparationOriginal,
    @host.ClientEffectRunMaterials,
  )
}

///|
fn NativeEffectReviewOrigin::request(
  self : Self,
) -> @host.ClientRequestIdentity {
  match self {
    StartedEffectReview(first) => first.request
    RecoveredModelEffectReview(owner, _, _) => owner.request()
  }
}

///|
fn NativeEffectReviewOrigin::definition_cid(self : Self) -> String {
  match self {
    StartedEffectReview(first) => first.definition_cid
    RecoveredModelEffectReview(owner, _, _) =>
      match owner {
        CheckpointOwner(claim) =>
          claim.original.input.receipt.run_definition_cid
        SettledOwner(settled) => settled.definition_cid
      }
  }
}

///|
pub(all) struct NativeLocalDirectEffectReviewOwner {
  origin : NativeEffectReviewOrigin
  namespace_id : String
  principal : String
  current_time : () -> String
  owner_current : () -> Bool
  retain : (NativeLocalEffectReview) -> Unit
}

///|
pub(all) enum NativeLocalEffectReviewSaveIssue {
  Unavailable
  Persistence(NativeClientMockModelIssue)
}

///|
/// The last producer owns the review output. Only the original start or
/// the Work at the claimed occurrence can attest to progress on the Run.
fn NativeLocalFileEffectWork::model_progress_owner(
  self : Self,
  models : Array[NativeClientMockModelWork],
) -> NativeClientMockModelWork? {
  match self.resumed_model {
    None => models.get(0)
    Some((_, continuation)) => {
      guard physical_equal(models, continuation.works) else { return None }
      Some(continuation.claimed())
    }
  }
}

///|
/// Publish the waiting Checkpoint on the same accepted Run. The model Work
/// retains its own partial write. A direct run lends its original start and
/// retains its partial write before any Store operation.
fn NativeLocalFileEffectWork::save_effect_review_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  borrow_materials : () -> NativeLocalEffectReviewMaterials,
  models : Array[NativeClientMockModelWork],
  direct : () -> NativeLocalDirectEffectReviewOwner?,
  connection : String,
  max_bytes : Int32,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[
  @host.ClientCheckpointWaitingProjection,
  NativeLocalEffectReviewSaveIssue,
] {
  let saved = match models {
    [_, ..] => {
      let model = models.last().unwrap()
      guard self.model_progress_owner(models) is Some(starter) &&
        physical_equal(starter.capture, journal) &&
        physical_equal(model.capture, journal) else {
        return Err(Unavailable)
      }
      model.save_effect_review_in_original_read(
        starter,
        store,
        borrow_materials,
        connection,
        max_bytes,
        https_write~,
        resumed=self.resumed_model.map(pair => (pair.0, self.first.materials)),
      )
    }
    [] => {
      guard direct() is Some(owner) else { return Err(Unavailable) }
      journal.save_original_effect_review_in_original_read(
        owner,
        store,
        borrow_materials,
        connection,
        max_bytes,
        https_write~,
      )
    }
  }
  saved.map_err(issue => Persistence(issue))
}

///|
fn NativeClientMockModelWork::save_effect_review_in_original_read(
  self : Self,
  starter : Self,
  store : @publication_store.Store,
  borrow_materials : () -> NativeLocalEffectReviewMaterials,
  connection : String,
  max_bytes : Int32,
  https_write~ : NativeLocalConfiguredHttpsWrite?,
  resumed~ : (
    @host.ClientModelResumePreparationOriginal,
    @host.ClientEffectRunMaterials,
  )? = None,
) -> Result[@host.ClientCheckpointWaitingProjection, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.effect_review is None &&
    !starter.closing &&
    !starter.closed &&
    starter.request == self.request &&
    physical_equal(starter.definition, self.definition) &&
    self.completed_observation_originals() is Some(_) else {
    return Err(ForeignOriginal)
  }
  let origin = match resumed {
    None => {
      guard starter.first_start is Some(first) else {
        return Err(ForeignOriginal)
      }
      StartedEffectReview(first)
    }
    Some((saved, materials)) => {
      guard physical_equal(self, starter) &&
        self.resumption is Some({ mode: ClaimedModel, owner, .. }) &&
        physical_equal(saved.definition, self.definition) &&
        @host.client_request_identity_relation(saved.request, self.request)
        is SameRequest else {
        return Err(ForeignOriginal)
      }
      RecoveredModelEffectReview(owner, saved, materials)
    }
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  self.capture.save_original_effect_review_in_original_read(
    {
      origin,
      namespace_id: self.namespace_id,
      principal: self.principal,
      current_time: self.current_time,
      owner_current: () => {
        !self.closing && !self.closed && !starter.closing && !starter.closed
      },
      retain: saved => self.effect_review = Some(saved),
    },
    store,
    borrow_materials,
    connection,
    max_bytes,
    model=Some(self),
    https_write~,
  )
}

///|
/// Persist in the captured Read after the original first-start proof. The
/// original command retains every partial Store child before the next call.
fn NativeLocalJournalCapture::save_original_effect_review_in_original_read(
  self : Self,
  owner : NativeLocalDirectEffectReviewOwner,
  store : @publication_store.Store,
  borrow_materials : () -> NativeLocalEffectReviewMaterials,
  connection : String,
  max_bytes : Int32,
  model~ : NativeClientMockModelWork? = None,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[@host.ClientCheckpointWaitingProjection, NativeClientMockModelIssue] {
  let { origin, namespace_id, principal, current_time, owner_current, retain, } = owner
  let request = origin.request()
  let policy = @host.client_standard_effect_computation_limits().effects
  let max_nodes = policy.max_admission_nodes
  let max_depth = policy.max_admission_depth
  try {
    let (key_bytes, key_nodes, key_depth) = native_private_evidence_read_codec_limits
    mock_model_require(
      self
      .prepare_model_entry_construction(
        Some(key_bytes),
        nodes=key_nodes,
        depth=key_depth,
        additional=Some((65536, 4096, 64)),
        additional_controls=Some({
          // Closed emitter field pairs/Array, two digest/hex controls and the
          // following measurement Writer. Include the 6 references of the
          // review owner, the 17 of the borrowed material record, and the
          // shared capture holder's record and link from the Review.
          record_headers: 55L,
          reference_slots: 113L,
          // Same saved-review carrier adds one constructor-inventory word.
          scalar_words: 425L,
          owned_utf16_units: 256L,
          owned_wire_bytes: 192L,
        }),
      )
      .map_err(issue => Original(issue)),
    )
    let original = borrow_materials()
    let {
      materials,
      invocation,
      definitions,
      artifacts,
      derivations,
      orderings,
      retentions,
      schema_wires,
      codec_cids,
      manifest,
      receipt,
      captured,
      preview_identity,
      review_wire,
      authoring_cid,
      store_authority,
      snapshots,
      ..
    } = original
    if model is Some(work) &&
      (
        materials.request != Some(work.request) ||
        !physical_equal(materials.run_definition, work.definition)
      ) {
      return Err(ForeignOriginal)
    }
    let definition = materials.run_definition
    if materials.request != Some(request) ||
      origin.definition_cid() !=
      @publication.publication_contract_identity(definition) {
      return Err(ForeignOriginal)
    }
    if definitions.length() != artifacts.length() ||
      definitions.length() != derivations.length() ||
      definitions.length() != orderings.length() ||
      definitions.length() != retentions.length() ||
      definitions.length() != schema_wires.length() ||
      definitions.length() != codec_cids.length() ||
      definitions.length() != snapshots.length() {
      return Err(ForeignOriginal)
    }
    let binding = mock_model_require(
      @publication.prepare_effect_capture_holding_binding(
        definition,
        invocation,
        definitions,
        artifacts,
        manifest,
        receipt,
        original.captured_contract(),
        preview_identity,
        store_authority,
        store.effect_capture_max_bytes(),
        max_nodes,
        max_depth,
        prepared=Some(captured),
      ).map_err(issue => Review(Binding(issue))),
    )
    let review = mock_model_require(
      self.project_saved_effect_review(
        request,
        preview_identity,
        review_wire,
        (max_bytes, max_nodes, max_depth),
      ),
    )
    let review_projection_cid = @publication.run_evidence_value_identity(review)
    let preview_wire_cid = "sha256:" + @sha.hex(@utf8.encode(review_wire))
    let measure = @encode.measuring_writer(max_bytes, max_nodes, max_depth)
    original.emit_continuation(
      measure,
      request,
      Some(review_projection_cid),
      preview_wire_cid,
    )
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
    mock_model_require(
      self
      .prepare_model_entry_construction(
        Some(bytes),
        nodes~,
        depth~,
        // Both returned private metadata Strings survive beside Store children.
        // Checkpoint admission retains its existing separate 64KiB wire limit.
        additional_controls=Some({
          record_headers: 2L,
          reference_slots: 0L,
          scalar_words: 0L,
          owned_utf16_units: bytes.to_int64() + 65536L,
          owned_wire_bytes: 0L,
        }),
      )
      .map_err(issue => Original(issue)),
    )
    let writer = @encode.writer(bytes, nodes, depth)
    original.emit_continuation(
      writer,
      request,
      Some(review_projection_cid),
      preview_wire_cid,
    )
    let continuation = @encode.finish(writer)
    guard @publication.run_definition_run_id(definition) is Ok(run_id) &&
      @publication.run_definition_lifetime(definition) is Some((_, until)) else {
      return Err(ForeignOriginal)
    }
    let created_at = current_time()
    if !@host.client_effect_run_start_current(
        materials.allowed,
        definition,
        created_at,
      ) {
      return Err(ForeignOriginal)
    }
    let checkpoint = @checkpoint.seal_checkpoint(
        {
          checkpoint_id: run_id + "/effect-review",
          continuation_state_cid: "sha256:" +
          @sha.hex(@utf8.encode(continuation)),
          subject: @checkpoint.RunUnit(
            run_id~,
            unit_id=@host.client_effect_compilation_unit_id(
              materials.compilation,
            ),
            run_definition_cid=@publication.publication_contract_identity(
              definition,
            ),
          ),
          phase: @checkpoint.Commit,
          kind: @checkpoint.EffectSet,
          required_artifact_cid: @publication.effect_preview_semantic_identity(
            preview_identity,
          ),
          review_projection_cid,
          requirements: [@checkpoint.EffectScopeApproved],
          reason_code: "effect_review",
          human_summary: "Approve the complete Effect Set",
          created_at,
          expires_at: until,
        },
        native_checkpoint_limits(),
      ).map_err(issue => Review(Checkpoint(@host.Checkpoint(issue))))
      |> mock_model_require
    let metadata = @execution.preparation_representation_cost({
      record_headers: 2L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: continuation.length().to_int64() +
      checkpoint.wire.length().to_int64(),
      owned_wire_bytes: 0L,
    }).unwrap()
    self.save_effect_review_original_in_scope(
      origin,
      definition,
      namespace_id,
      principal,
      current_time,
      owner_current,
      retain,
      store,
      materials.allowed,
      Computed({
        binding,
        preview_identity,
        review_wire,
        preview_wire_cid,
        review,
        authoring_cid,
        limits: { max_wire_bytes: max_bytes, max_nodes, max_depth, },
        results: snapshots.mapi((index, snapshot) => {
          (snapshot, orderings[index], codec_cids[index])
        }),
      }),
      checkpoint,
      continuation,
      {
        authorization_context_cid: @host.client_request_authority_scope_cid(
          request,
        ),
        environment_binding_cid: @host.prepared_client_effect_computation_environment_cid(
          materials.prepared,
        ),
      },
      connection,
      metadata,
      https_write~,
    )
  } catch {
    NativeMockModelStop(issue) => Err(issue)
    _ => Err(Encoding)
  }
}

///|
fn NativeLocalJournalCapture::project_saved_effect_review(
  self : Self,
  request : @host.ClientRequestIdentity,
  preview : @publication.EffectPreviewIdentity,
  wire : String,
  preview_limits : (Int32, Int32, Int32),
) -> Result[@publication.RunEvidenceValue, NativeClientMockModelIssue] {
  guard self.original_resources is Some(original) &&
    @publication.effect_review_original_projection_input_inventory(
      preview,
      wire,
      preview_limits.0,
      preview_limits.1,
      preview_limits.2,
    )
    is Some(input) &&
    observed_read_inventory_cost(input) is Some(input_bytes) else {
    return Err(Encoding)
  }
  let maximum = @publication.EvidenceLeaf.limit()
  let fund = (retained, scratch, block) => {
    let offset = original.metadata_retained()
    original.host
    .prepare_domain_original_read_construction(
      original.read,
      offset + retained,
      offset + scratch,
      block,
    )
    .map(_ => original.retain_metadata_total(offset + retained))
  }
  let preview_block = @sqlite.publication_construction_block_bound(
    preview_limits.1.min(wire.length()),
    preview_limits.1.min(wire.length()),
    wire.length(),
  )
  if fund(0L, input_bytes, preview_block) is Err(issue) {
    return Err(Original(OriginalResources(@arena.Read(issue))))
  }
  let capacity_failure = Ref(None)
  let review = @publication.project_effect_review_projection(
    preview,
    wire,
    @host.client_request_authority_scope_cid(request),
    ["effect_scope_approved"],
    @host.client_local_effect_review_redaction_policy_cid(),
    maximum,
    preview_limits.1,
    preview_limits.2,
    preview_limits=Some(preview_limits),
    before_emission=Some(geometry => {
      guard @publication.effect_review_projection_sealing_inventory(geometry)
        is Some(output) &&
        observed_read_inventory_cost(output) is Some(output_bytes) else {
        return false
      }
      let block = @sqlite.publication_construction_block_bound(
        geometry.nodes + 1,
        geometry.fields + 1,
        geometry.bytes + 100,
      )
      match
        fund(output_bytes, input_bytes + output_bytes, block.max(preview_block)) {
        Ok(_) => true
        Err(issue) => {
          capacity_failure.val = Some(issue)
          false
        }
      }
    }),
  )
  if capacity_failure.val is Some(issue) {
    return Err(Original(OriginalResources(@arena.Read(issue))))
  }
  review.map_err(_ => Encoding)
}
