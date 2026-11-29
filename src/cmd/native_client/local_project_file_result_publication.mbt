///|
priv struct LocalProjectFileResultExport {
  original : LocalNativeMockEffectUnitResult
  mut public_result : LocalProjectFilePublicResult?
}

///|
// These are the same public occurrence and canonical rows as the checked
// keyed export. The private Effect Artifact retains its separate purpose.
priv struct LocalProjectFilePublicResult {
  ordinal : Int
  definition : @publication.PublicationContract
  artifact : @publication.PublicationContract
  _retained_derivation : @publication.PublicationContract
  _retained_ordering : @publication.PublicationContract
  _retained_retention : @publication.PublicationContract
  _retained_schema : String
  _retained_codec : String
  _retained_snapshot : @publication.CapturedResultSnapshot
}

///|
priv struct LocalProjectFilePublicResultSet {
  _retained_results : Array[LocalProjectFilePublicResult]
  _retained_manifest : @publication.PublicationContract
  mut _retained_receipt : @publication.PublicationContract?
  mut review_arguments : LocalProjectFileReviewArguments?
}

///|
priv struct LocalProjectFileReviewArguments {
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  schemas : Array[String]
  codecs : Array[String]
}

///|
// Select by the checked port and original Artifact, never by an equal wire
// or a caller-selected name. Other Unit dependencies remain private.
fn LocalCommandBusinessPreparation::prepare_project_file_public_result(
  self : Self,
  materials : @run_host.ClientEffectRunMaterials,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  publication : LocalProjectFileKeyedPublication,
  result_export : LocalProjectFileResultExport,
  construction : LocalNativeMockEffectImportConstruction,
  limits : @run_host.PublicationOutputExportLimits,
  source : (String, Array[String], Int, Int, Int, Int),
  max_bytes : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let original = self.original
  let entry = result_export.original
  guard current() &&
    result_export.public_result is None &&
    entry.artifact is Some(artifact) &&
    entry.exported is Some(exported) &&
    entry.stream is Some(stream) &&
    entry.receipt is Some(receipt) else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let count = @strategy.graph_result_count(graph)
  let policy = @run_host.client_standard_effect_computation_limits().effects
  guard count > 0 && count <= policy.max_work else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let mut selected = None
  for index in 0..<count {
    if @run_host.client_effect_local_result_artifact_matches_public_result(
        materials.prepared,
        inputs,
        artifact,
        index,
      ) {
      guard selected is None else {
        stop("LocalOriginalFileStoreResultEvidenceUnavailable")
      }
      selected = Some(index)
    }
  }
  guard selected is Some(ordinal) else { return }
  let max_nodes = policy.max_admission_nodes
  let max_depth = policy.max_admission_depth
  let report = issue => {
    original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  guard @strategy.graph_result_name(graph, ordinal) is Some(name) &&
    name.length() <= (2147483647 - 512) / 6 else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let name_bound = 512 + 6 * name.length()
  // prepare_result_definition prices its exact UTF-8 escape bound and five
  // sealed fields. The borrowed output adds one wrapper and no new pin.
  construction
  .prepare_body_result(
    native_mock_effect_canonical_body_capacity(name_bound, 5, 1).bind(body => {
      @execution.preparation_representation_cost({
        record_headers: 7L,
        reference_slots: 22L,
        scalar_words: 14L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
      .bind(bytes => @execution.execution_capacity(0L, bytes))
      .bind(extra => @execution.add_execution_capacity(body, extra))
    }),
  )
  .native_effect_proposal_with_cause(report)
  let output = @run_host.borrow_captured_effect_result_publication_export(
      captured, inputs, ordinal, exported, stream, receipt, limits,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
    .native_effect_proposal_with_cause(report)
  // This alias never releases the original Effect export or pin.
  defer output.cancel()
  let definition = output
    .definition()
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
    .native_effect_proposal_with_cause(report)
  let (computation, relations, scope, data_policy, authority) = @run_host.client_effect_keyed_source_public_result_evidence_refs(
      materials,
      inputs,
      publication.source_unit,
      artifact,
      ordinal,
      publication.invocation,
      publication.observation,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Artifact(issue))
    .native_effect_proposal_with_cause(report)
  let retention = @run_host.client_effect_local_result_retention(artifact)
  let (rows, fields, extent, nodes, count, depth) = source
  construction.fund_file_store_result_contracts(
    definition,
    publication.invocation,
    receipt,
    retention,
    (computation, relations, scope, data_policy, authority),
    (max_bytes, max_nodes, max_depth),
    report,
  )
  output
  .issue_result_evidence(
    computation, relations, scope, data_policy, authority, max_bytes, max_nodes,
    max_depth,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
  .native_effect_proposal_with_cause(report)
  let result = output
    .issue_artifact(
      publication.invocation,
      retention,
      max_bytes,
      max_nodes,
      max_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
    .native_effect_proposal_with_cause(report)
  // The original completed export emitted these bytes and these fields once.
  // The public snapshot rechecks them against its own checked Result contract.
  construction.fund_file_store_result_snapshot(
    extent,
    nodes,
    depth,
    count,
    fields.length(),
    report,
  )
  let snapshot = @publication.start_captured_result_snapshot(
      definition,
      result,
      rows,
      fields,
      max_bytes,
      max_nodes,
      max_depth,
      limits.max_result_workspace_entries,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::CapturedSource(issue))
    .native_effect_proposal_with_cause(report)
  defer snapshot.cancel()
  while !snapshot
        .advance(64)
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::CapturedSource(issue)
        })
        .native_effect_proposal_with_cause(report).0 {
    if !current() {
      stop("LocalOriginalFileStoreResultEvidenceUnavailable")
    }
  }
  let completed = snapshot
    .finish()
    .map_err(issue => LocalNativeMockEffectProposalIssue::CapturedSource(issue))
    .native_effect_proposal_with_cause(report)
  result_export.public_result = Some({
    ordinal,
    definition,
    artifact: result,
    _retained_derivation: file_store_public_result(output.derivation(), report),
    _retained_ordering: file_store_public_result(output.ordering(), report),
    _retained_retention: retention,
    _retained_schema: file_store_public_result(
      output.result_schema_wire(),
      report,
    ),
    _retained_codec: file_store_public_result(
      output.codec_contract_cid(),
      report,
    ),
    _retained_snapshot: completed,
  })
  if !current() {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
}

///|
fn[T] file_store_public_result(
  value : Result[T, @run_host.PublicationOutputExportIssue],
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> T raise ClientStop {
  value
  .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
  .native_effect_proposal_with_cause(report)
}

///|
fn LocalNativeMockEffectImportConstruction::fund_file_store_result_contracts(
  construction : Self,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  receipt : @execution.CompletedRelationExportReceipt,
  retention : @publication.PublicationContract,
  references : (String, Array[String], String, String, String),
  limits : (Int, Int, Int),
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  let (max_bytes, max_nodes, max_depth) = limits
  let (computation, relations, scope, data_policy, authority) = references
  construction
  .prepare_body_result(
    @encode.measuring_writer_construction_extent(max_nodes, max_depth)
    .bind(writer => {
      @execution.preparation_representation_cost({
        record_headers: writer.record_headers + 12L,
        reference_slots: writer.reference_slots + 14L,
        scalar_words: writer.scalar_words + 48L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
    })
    .bind(bytes => @execution.execution_capacity(0L, bytes)),
  )
  .native_effect_proposal_with_cause(report)
  let measured = @publication.local_result_metadata_construction_geometry(
      @publication.publication_contract_identity(definition),
      @publication.publication_contract_identity(invocation),
      @execution.logical_relation_cid(
        @execution.completed_relation_export_identity(receipt),
      ),
      @execution.relation_schema_cid(
        @execution.completed_relation_export_schema_identity(receipt),
      ),
      computation,
      relations,
      scope,
      data_policy,
      @publication.result_export_issuer_id(),
      authority,
      @publication.publication_contract_identity(retention),
      @execution.completed_relation_export_measurement(receipt).row_count,
      max_bytes,
      max_nodes,
      max_depth,
    )
    .map_err(issue => {
      LocalNativeMockEffectProposalIssue::PublicExport(Evidence(issue))
    })
    .native_effect_proposal_with_cause(report)
  let contracts = [
    "derivation_evidence", "ordering_evidence", "result_artifact",
  ]
  guard measured.length() == contracts.length() else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  for index, part in measured {
    // Common measures the preimage. The registry supplies the actual
    // additional field name and SHA-256 has a fixed canonical width.
    guard @publication.publication_contract_identity_field_for_name(
        contracts[index],
      )
      is Some(field) &&
      part.nodes < 2147483647 else {
      stop("LocalOriginalFileStoreResultEvidenceUnavailable")
    }
    let sealed_bytes = Int64::min(
      max_bytes.to_int64(),
      part.bytes.to_int64() + field.length().to_int64() + 77L,
    ).to_int()
    let sealed_nodes = Int::min(max_nodes, part.nodes + 1)
    let quote = native_mock_effect_canonical_body_capacity(
      sealed_bytes,
      sealed_nodes,
      part.depth,
    ).bind(complete => {
      native_mock_effect_dependency_body_capacity(
        part.bytes,
        part.nodes,
        part.depth,
      ).bind(preimage => {
        @execution.execution_capacity(
          0L,
          @execution.execution_capacity_execution_bytes(preimage),
        ).bind(scratch => @execution.add_execution_capacity(complete, scratch))
      })
    })
    construction
    .prepare_body_result(quote)
    .native_effect_proposal_with_cause(report)
  }
}

///|
fn LocalNativeMockEffectImportConstruction::fund_file_store_result_snapshot(
  construction : Self,
  bytes : Int,
  nodes : Int,
  depth : Int,
  rows : Int,
  fields : Int,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  // Keep one new parsed immutable Snapshot; the two field tables and the
  // per-row key visits are temporary alongside that exact admitted body.
  let controls = @execution.preparation_representation_cost({
    record_headers: 8L + rows.to_int64(),
    reference_slots: 25L + fields.to_int64() * (rows.to_int64() + 4L),
    scalar_words: 28L + 2L * rows.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
  construction
  .prepare_body_result(
    native_mock_effect_canonical_body_capacity(bytes, nodes, depth).bind(capacity => {
      controls.bind(cost => {
        @execution.add_execution_capacity(
          capacity,
          @execution.execution_capacity(0L, cost).unwrap(),
        )
      })
    }),
  )
  .native_effect_proposal_with_cause(report)
}

///|
// Seal the ordered public set before any captured review can be saved.
// Every graph ordinal must have exactly one completed original export.
fn LocalCommandBusinessPreparation::prepare_project_file_public_results(
  self : Self,
  run : @local_values.ClientRequestEffectKeyedRun,
  captured : @strategy.CapturedEffectRunDAG,
  publication : LocalProjectFileKeyedPublication,
  content : LocalProjectFileLookupContent,
  lookup : @run_host.ClientKeyedLookupInput,
  construction : LocalNativeMockEffectImportConstruction,
  max_bytes : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  guard current() && content._retained_public_results is None else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let count = @strategy.graph_result_count(graph)
  let report = issue => {
    self.original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  let policy = @run_host.client_standard_effect_computation_limits().effects
  let max_nodes = policy.max_admission_nodes
  let max_depth = policy.max_admission_depth
  guard count > 0 && content.result_exports.length() <= policy.max_work / count else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let slots = count.to_int64()
  let retained = @execution.preparation_array_representation(1L, slots, false).bind(backing => {
      @execution.preparation_representation_cost({
        ..backing,
        // The completed receipt adds its exact retained slot and Some.
        record_headers: backing.record_headers + 2L,
        reference_slots: backing.reference_slots + 5L,
        scalar_words: backing.scalar_words + 1L,
      })
    },
  )
  let temporary = @execution.preparation_array_representation(
    // Two Result alias vectors, the ordered two-Source evidence vector,
    // and the four empty groups checked by the existing Receipt issuer.
    7L,
    2L * slots + 2L,
    false,
  ).bind(backing => {
    @execution.preparation_representation_cost({
      ..backing,
      record_headers: backing.record_headers + 15L,
      reference_slots: backing.reference_slots + 31L,
      scalar_words: backing.scalar_words + 19L,
    })
  })
  let capacity = retained.bind(held => {
    temporary.bind(workspace => {
      @execution.execution_capacity(held, held + workspace)
    })
  })
  construction
  .prepare_body_result(capacity)
  .native_effect_proposal_with_cause(report)
  let results : Array[LocalProjectFilePublicResult] = Array(capacity=count)
  let definitions : Array[@publication.PublicationContract] = Array(
    capacity=count,
  )
  let artifacts : Array[@publication.PublicationContract] = Array(
    capacity=count,
  )
  for index in 0..<count {
    let mut original = None
    for entry in content.result_exports {
      if entry.public_result is Some(result) && result.ordinal == index {
        guard original is None else {
          stop("LocalOriginalFileStoreResultEvidenceUnavailable")
        }
        original = Some(result)
      }
    }
    guard current() && original is Some(result) else {
      stop("LocalOriginalFileStoreResultEvidenceUnavailable")
    }
    definitions.push(result.definition)
    artifacts.push(result.artifact)
    results.push(result)
  }
  let limits = (max_bytes, max_nodes, max_depth)
  let manifest = @publication.issue_result_manifest(
      run.definition,
      publication.invocation,
      definitions,
      artifacts,
      max_bytes,
      max_nodes,
      max_depth,
      funding=Some(construction.public_manifest_funding(count, limits, report)),
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicManifest(issue))
    .native_effect_proposal_with_cause(report)
  guard current() &&
    @execution.preparation_representation_cost({
      record_headers: 0L,
      reference_slots: 1L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(field) &&
    construction.prepare_body(
      self.original,
      @execution.execution_capacity(field, field),
    ) &&
    current() else {
    stop("LocalOriginalFileStoreReviewUnavailable")
  }
  let held : LocalProjectFilePublicResultSet = {
    _retained_results: results,
    _retained_manifest: manifest,
    _retained_receipt: None,
    review_arguments: None,
  }
  content._retained_public_results = Some(held)
  // Both Source bodies were bound in this order by the same original
  // invocation. Borrow them while its lookup and observation remain live.
  guard current() &&
    @run_host.client_keyed_native_source_evidence(lookup, 0) is Some(listing) &&
    @run_host.client_keyed_lookup_native_completion(lookup) is Some(completed) else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let materials = publication.materials
  let journal = @run_host.restore_client_effect_run_normalization(materials)
    .map_err(issue => {
      LocalNativeMockEffectProposalIssue::PublicNormalization(issue)
    })
    .native_effect_proposal_with_cause(report)
  // The same template check opens its original canonical wire. The empty
  // binding evidence and the parsed Template coexist during that check;
  // after the frame returns both may reuse the Receipt constructor peak.
  let template = @run_host.client_effect_compilation_template(
    materials.compilation,
  )
  guard @publication.run_evidence_value_wire_usage(template)
    is Some((bytes, nodes, depth)) &&
    native_mock_effect_dependency_body_capacity(bytes, nodes, depth)
    is Some(template_capacity) &&
    // Canonical empty bindings has one empty object, two string fields and
    // the root. Its complete 157 ASCII bytes include the self CID.
    native_mock_effect_canonical_body_capacity(157, 4, 2) is Some(empty_binding) &&
    @execution.add_execution_capacity(template_capacity, empty_binding)
    is Some(binding) else {
    report(Managed(InsufficientCapacity))
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  construction
  .prepare_body_result(
    @execution.execution_capacity(
      0L,
      @execution.execution_capacity_execution_bytes(binding),
    ),
  )
  .native_effect_proposal_with_cause(report)
  @run_host.client_effect_run_receipt_bindings(
    materials, max_bytes, max_nodes, max_depth,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::PublicBindings(issue))
  .native_effect_proposal_with_cause(report)
  |> ignore
  let mut inventory = 0L
  let before_inventory = fn(slots) {
    let capacity = native_mock_effect_receipt_inventory(slots, max_depth)
    if current() &&
      construction
      .prepare_body_result(
        capacity.bind(bytes => @execution.execution_capacity(0L, bytes)),
      )
      .retain_mock_effect_proposal_issue(report) {
      inventory = capacity.unwrap()
      current()
    } else {
      false
    }
  }
  let before_body = fn(bytes, nodes, depth) {
    current() &&
    construction
    .prepare_body_result(
      native_mock_effect_receipt_body_capacity(
        bytes, nodes, depth, max_bytes, max_nodes, inventory,
      ),
    )
    .retain_mock_effect_proposal_issue(report) &&
    current()
  }
  let receipt = @publication.issue_effect_free_run_receipt(
      @run_host.client_effect_allowed_run_admission(materials.allowed),
      materials.run_definition,
      publication.invocation,
      publication.observation,
      definitions,
      artifacts,
      manifest,
      journal,
      [],
      [],
      [listing.observation, completed.source],
      [],
      [],
      max_bytes,
      max_nodes,
      max_depth,
      funding=Some((before_inventory, before_body)),
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicReceipt(issue))
    .native_effect_proposal_with_cause(report)
  held._retained_receipt = Some(receipt)
  if !current() {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
}
