///|
priv struct LocalProjectFileEffectProposal {
  plan : @strategy.CapturedEffectProposalPlan
  target : @strategy.CapturedEffectCommandTarget
  result_index : Int
  store : LocalProjectFileStoreInstallation
  mut rows : Array[LocalProjectFileEffectRow]
  mut recovery : (String, String)?
}

///|
priv enum LocalProjectFileEffectRow {
  ProposedFileStore(String, String)
  BoundFileStore(String, String)
}

///|
// These are the checked identities of the original Catalog and Mapping. The
// Catalog reader verified its canonical self-CID, so this does not hash or
// parse a second Catalog. The captured planner checks the nominal pair again.
fn local_project_file_store_pair_matches(
  store : LocalProjectFileStoreInstallation,
  pair : @compiler_environment.StoreCommandBinding,
) -> Bool {
  let mapping = @compiler_environment.store_command_mapping(pair)
  let command = @compiler_environment.store_command_target(pair)
  let (connector, version, catalog) = @compiler_environment.catalog_identity(
    @compiler_environment.command_target_catalog(command),
  )
  guard @decode.open_object(
      @compiler_environment.member_body(
        @compiler_environment.mapping_shape_member(mapping),
      ),
    )
    is Ok(body) &&
    @decode.lookup(body, "resource_identity_cid") is Some(resource) &&
    @decode.text(resource) is Ok(identity) else {
    return false
  }
  connector == store.file.name &&
  version == store.declaration.connector_version &&
  catalog == store.declaration.catalog_cid &&
  @compiler_environment.command_target_resource_kind(command) ==
  "file_collection" &&
  @compiler_environment.command_target_cid(command) == store.target.command_cid &&
  @compiler_environment.mapping_shape_target(mapping) == store.target.target_ref &&
  @compiler_environment.mapping_shape_cid(mapping) == store.target.mapping_cid &&
  identity == store.target.resource_identity_cid
}

///|
// The installed root supplies the scope, Account and checked identities.
// Currentness is a live borrow of that exact Project and Run. It confers
// neither write permission nor an approval/dispatch attempt.
fn issue_local_project_file_store_reference(
  store : LocalProjectFileStoreInstallation,
  current : () -> Bool,
) -> @admitted.CheckedValue raise ClientStop {
  guard current() &&
    store.file.declaration is Some((_, scope, _)) &&
    local_project_file_cid_text(scope) &&
    local_project_file_cid_text(store.authority) &&
    local_project_file_cid_text(store.declaration.catalog_cid) &&
    local_project_file_cid_text(store.target.resource_identity_cid) else {
    stop("LocalOriginalFileStoreTargetUnavailable")
  }
  let contract = local_file_resource_reference_contract(collection=true).unwrap_or_else(() => {
      stop("LocalOriginalFileStoreTargetUnavailable")
    },
  )
  let wire = local_project_file_resource_wire(
    scope,
    store.authority,
    store.target.resource_identity_cid,
    collection_boundary=Some(store.declaration.catalog_cid),
  ) catch {
    _ => stop("LocalOriginalFileStoreTargetUnavailable")
  }
  let issuer = @admitted.bind_reference_issuer(
    (selected, original) => {
      @contract.nonnull_resource_ref_kind(selected) == Some("file_collection") &&
      original == wire
    },
    original => original == wire && current(),
  )
  guard @admitted.issue_reference(issuer, contract, wire, {
      max_bytes: local_project_file_resource_wire_bytes,
      max_nodes: 9,
      max_depth: 1,
      max_text_units: local_project_file_resource_wire_bytes,
    })
    is Ok(reference) &&
    current() else {
    stop("LocalOriginalFileStoreTargetUnavailable")
  }
  reference
}

///|
fn LocalCommandBusinessPreparation::prepare_project_file_proposals(
  self : Self,
  inputs : @strategy.CapturedEffectInputs,
  content : LocalProjectFileLookupContent,
  stage : Int,
  construction : LocalNativeMockEffectImportConstruction,
  limits : @run_host.PublicationOutputExportLimits,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let original = self.original
  guard current() &&
    original.file_inputs is Some(files) &&
    files.publication is Some(publication) &&
    files.holds_journal(self.capture) &&
    physical_equal(publication.environment, self.environment) &&
    publication.principal == self.principal &&
    local_project_file_environment_owner_current(original, files) &&
    content.proposals.is_empty() else {
    stop("LocalOriginalFileStoreTargetUnavailable")
  }
  let count = @strategy.captured_effect_inputs_count(inputs)
  let result_count = @strategy.captured_effect_local_result_count(inputs)
  let work = limits.max_result_mapping_work
  guard count > 0 &&
    result_count + publication.stores.length() <= work / count &&
    @execution.preparation_array_representation(1L, count.to_int64(), true)
    is Some(array) &&
    @execution.preparation_representation_cost(array) is Some(entries) &&
    construction.prepare_body(
      original,
      @execution.execution_capacity(entries, entries),
    ) &&
    @decode.preserving_json_admission_construction_inventory(128, 32, 4)
    is Some(parser) &&
    local_project_file_reference_quote({
      record_headers: parser.record_headers + 4L,
      reference_slots: parser.reference_slots + 13L,
      scalar_words: parser.scalar_words + 4L,
      owned_utf16_units: parser.owned_utf16_units,
      owned_wire_bytes: 128L,
    })
    is Some((retained, peak)) else {
    stop("LocalOriginalFileEffectProposalsUnavailable")
  }
  for member_index in 0..<count {
    let pair = @strategy.captured_effect_published_store_binding(
        inputs, member_index, work,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Proposal(issue))
      .native_effect_proposal(original)
      .unwrap_or_else(() => stop("LocalOriginalFileStoreTargetUnavailable"))
    let mut chosen = None
    for store in publication.stores {
      if local_project_file_store_pair_matches(store, pair) {
        guard chosen is None else {
          stop("LocalOriginalFileStoreTargetUnavailable")
        }
        chosen = Some(store)
      }
    }
    guard chosen is Some(store) &&
      construction.prepare_body(
        original,
        @execution.execution_capacity(retained, peak),
      ) else {
      stop("LocalOriginalFileStoreTargetUnavailable")
    }
    let target_current = () => {
      current() &&
      local_project_file_environment_owner_current(original, files) &&
      files.publication is Some(selected) &&
      physical_equal(selected, publication) &&
      files.owns_file(store.file) &&
      files.environment_declaration(store.file) is Some(declaration) &&
      physical_equal(declaration, store.declaration) &&
      store.file.root == store.target.root
    }
    let reference = issue_local_project_file_store_reference(
      store, target_current,
    )
    let target = @strategy.bind_captured_effect_command_target(
        inputs, member_index, pair, reference, work,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Proposal(issue))
      .native_effect_proposal(original)
    let mut result_index = None
    for index in 0..<result_count {
      if @strategy.captured_effect_local_result_matches_member(
          inputs, index, member_index,
        ) {
        guard result_index is None else {
          stop("LocalOriginalFileEffectProposalsUnavailable")
        }
        result_index = Some(index)
      }
    }
    guard result_index is Some(result_index) &&
      @strategy.captured_effect_local_result_at(inputs, result_index)
      is Some(result) &&
      @strategy.captured_effect_local_result_stage(result) == stage else {
      stop("LocalOriginalFileEffectProposalsUnavailable")
    }
    // Plain AQL STORE lowers without a Command input_key. A member that
    // requires one still needs the existing whole-Result proof to get a Plan.
    let plan = @strategy.prepare_captured_effect_proposal_plan(
        inputs,
        member_index,
        limits.max_result_fields,
        work,
        published_target=Some(target),
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Proposal(issue))
      .native_effect_proposal(original)
    content.proposals.push({
      plan,
      target,
      result_index,
      store,
      rows: [],
      recovery: None,
    })
  }
}

///|
// The existing Command projector writes the collection selector first, then
// retains it while writing the input. Both writers share one sequential peak.
// Charge its bound next to the live decoded Result row before projection;
// retain the actual returned pair before keeping it for the review.
fn LocalCommandBusinessPreparation::project_original_file_proposal_row(
  self : Self,
  proposal : LocalProjectFileEffectProposal,
  construction : LocalNativeMockEffectImportConstruction,
  limits : @run_host.PublicationOutputExportLimits,
  row_workspace : Int64,
  row : @canonical.CanonicalValue,
  index : Int,
) -> Unit raise ClientStop {
  let wire = limits.payload_wire
  let selectors = local_project_file_resource_wire_bytes
  let work = @run_host.client_standard_effect_computation_limits().effects.max_work
  let original = self.original
  guard @execution.preparation_array_representation(
      1L,
      wire.max_columns.to_int64(),
      true,
    )
    is Some(fields) &&
    @execution.preparation_representation_cost({
      ..fields,
      record_headers: fields.record_headers + wire.max_columns.to_int64() * 2L,
      reference_slots: fields.reference_slots + wire.max_columns.to_int64() * 3L,
    })
    is Some(projected) &&
    native_mock_effect_proposal_write_workspace(
      row_workspace,
      projected,
      wire.max_bytes,
      wire.max_nodes,
      wire.max_depth,
      selectors,
    )
    is Some(temporary) &&
    construction.prepare_body(original, Some(temporary)) else {
    stop("LocalOriginalFileEffectProposalsUnavailable")
  }
  let (selector, changes) = @strategy.project_captured_effect_proposal_row(
      proposal.plan,
      row,
      index,
      wire.max_columns,
      work,
      wire.max_bytes,
      wire.max_nodes,
      wire.max_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Proposal(issue))
    .native_effect_proposal(original)
  guard @execution.preparation_representation_cost({
      record_headers: 3L,
      reference_slots: 2L,
      scalar_words: 2L,
      owned_utf16_units: selector.length().to_int64() +
      changes.length().to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    construction.prepare_body(
      original,
      @execution.execution_capacity(retained, retained),
    ) else {
    stop("LocalOriginalFileEffectProposalsUnavailable")
  }
  proposal.rows.push(ProposedFileStore(selector, changes))
}
