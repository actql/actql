///|
/// The checked acquisition owns the logical view. The Account is asked about
/// its physical connection and resource, which need not be that view's name.
fn source_acquisition_original(
  facts : @planning.QuerySourceEvidenceFacts,
  coordinates : (Int32, Int32, Int32),
  tuple : @authorization.AccessTuple,
  selection_cids : FixedArray[String],
  physical_binding_cid : String,
  connector_id : String,
  connector_registration : String,
  connector_revision : String,
  binding_cid : String,
  whole_input~ : Bool = false,
) -> @host.ClientSourceAcquisitionOriginal? {
  guard @host.client_source_acquisition_read_tuple_cid(tuple)
    is Some(read_tuple_cid) else {
    return None
  }
  let (stage, input, task) = coordinates
  Some({
    coordinates: [stage, input, task],
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    source_view_contract_cid: facts.source_view_contract_cid,
    whole_input,
    selection_cids,
    read_tuple_cid,
    physical_binding_cid,
    connector_id,
    connector_registration,
    connector_revision,
    binding_cid,
  })
}

///|
fn source_query_selection(
  requirement : @planning.QueryRequirement,
) -> FixedArray[String] {
  let (input, output) = @planning.query_requirement_contracts(requirement)
  [@planning.query_requirement_cid(requirement), input, output]
}

///|
fn NativeLocalManagedFileSources::work_source(
  self : Self,
  owner : @local.ClientInstalledManagedRun,
) -> NativeLocalWorkSourceOriginal {
  match self {
    Query(inputs, keyed) => ManagedRelationFiles(owner, inputs, keyed)
    WholeSet(inputs, keyed) => ManagedWholeRelationFiles(owner, inputs, keyed)
  }
}

///|
fn NativeLocalManagedFileSources::borrows_all_inputs(self : Self) -> Bool {
  self is Query(inputs, _) &&
  !inputs.is_empty() &&
  inputs.all(input => input.input is BorrowInput(_))
}

///|
priv struct NativeLocalRowReadSelection {
  bindings : Map[String, NativeLocalRowReadBinding]
  manifest_cid : String
}

///|
/// Use the same settings manifest, including the original Site documents,
/// as the current Host. It is never reconstructed from a caller's request.
fn NativeLocalAdoptionSession::selected_row_reads(
  self : Self,
) -> NativeLocalRowReadSelection? {
  guard self.source_originals is Some(sources) &&
    sources.row_read_bindings is Some(bindings) else {
    return None
  }
  Some({ bindings, manifest_cid: self.settings.manifest_cid, })
}

///|
/// Before both the answer and the first start, borrow the exact preparation
/// that owns every slot. A mixed or keyed input cannot borrow an answer for
/// a different acquisition.
fn NativeLocalManagedFileSources::decision_plan(
  self : Self,
  session : NativeLocalAdoptionSession,
  managed : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  reference_checks : Bool,
) -> NativeLocalSourceDecisionPlan {
  let held_plan = if reference_checks && self.borrows_all_inputs() {
    @local.installed_managed_catalog_query_plan_original(
      managed, prepared, request,
    )
  } else {
    None
  }
  { rows: self, bindings: session.selected_row_reads(), held_plan, }
}

///|
fn NativeLocalSourceDecisionPlan::acquisition_original(
  self : Self,
  index : Int32,
  coordinates : (Int32, Int32, Int32),
  tuple : @authorization.AccessTuple,
) -> @host.ClientSourceAcquisitionOriginal? {
  if self.held_plan is Some(plan) {
    guard self.rows is Query(inputs, _) &&
      inputs.get(index) is Some(source) &&
      source.input is BorrowInput(selected) &&
      selected.installation.source.physical is @resident.Cooperative(_) &&
      selected.installation.source.source_ref == tuple.resource &&
      @local.prepared_installed_catalog_query_capacity(plan, index)
      is Some(capacity) &&
      selected.original.matches_query_capacity(capacity) else {
      return None
    }
    return configured_resident_source_acquisition_original(
      selected.original.requirement(),
      coordinates,
      selected.installation,
      tuple,
    )
  }
  guard self.bindings is Some(installed) else { return None }
  self.rows.row_acquisition_original(index, coordinates, tuple, installed)
}

///|
fn NativeLocalManagedFileSources::row_acquisition_original(
  self : Self,
  index : Int32,
  coordinates : (Int32, Int32, Int32),
  tuple : @authorization.AccessTuple,
  installed : NativeLocalRowReadSelection,
) -> @host.ClientSourceAcquisitionOriginal? {
  let input = match self {
    Query(sources, _) => sources.get(index).map(source => source.input)
    WholeSet(sources, _) => sources.get(index).map(source => SupplyRows(source))
  }
  let (declaration, facts, selection, target) = match input {
    Some(ReadRows({ declaration, acquisition, authority, .. })) => {
      let requirement = @rows.row_acquisition_requirement(acquisition)
      guard @planning.query_requirement_source_evidence_facts(requirement)
        is Some(facts) else {
        return None
      }
      let target = authority.file_locator
      (declaration, facts, source_query_selection(requirement), target)
    }
    Some(SupplyRows(source)) => {
      guard source.declaration is Some(declaration) else { return None }
      let acquisition = @local.installed_whole_source_acquisition(
        source.capacity,
      )
      let program = @rows.row_input_program(acquisition)
      guard source.authority is Some(authority) else { return None }
      let target = authority.file_locator
      (
        declaration,
        @rows.row_input_acquisition_facts(acquisition),
        [
          @context.program_identity_definition_cid(program),
          @context.program_identity_parameter_values_cid(program),
        ],
        target,
      )
    }
    _ => return None
  }
  guard installed.bindings.get(facts.source_ref) is Some(binding) &&
    @rows.row_declaration_view(declaration, facts.source_ref) is Some(view) &&
    view.resource == tuple.resource &&
    view.view_cid == facts.source_view_contract_cid else {
    return None
  }
  let physical = match (binding, target) {
    (
      FileView(directory, name, view_cid, scope),
      Some((selected_directory, selected_name)),
    ) if selected_directory == directory &&
      selected_name == name &&
      view.view_cid == view_cid => scope
    (SiteView(_, view_cid, schema_cid), None) if view.view_cid == view_cid &&
      view.carrier_schema_cid == schema_cid => installed.manifest_cid
    _ => return None
  }
  source_acquisition_original(
    facts,
    coordinates,
    tuple,
    selection,
    physical,
    declaration.connector_id,
    declaration.connector_registration,
    declaration.connector_version,
    declaration.manifest_entry_cid,
    whole_input=input is Some(SupplyRows(_)),
  )
}

///|
/// Pin the same ordered acquisition originals on the unclaimed Work entry.
/// The ready entry owns its private snapshot of all File and Site inputs.
fn NativeClientRelationFileWorkEntry::bind_row_source_delegation(
  self : Self,
  delegation : @host.ClientSourceDelegationOriginal,
) -> Bool {
  guard self.ready &&
    !self.used &&
    !self.closed &&
    self.access is Some(access) &&
    access.base.source_read_grant is NoSourceReadGrant &&
    self.payload is Some((prepared, _, definition)) &&
    delegation.mutation_for(access.base.request, definition) is Some(_) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) else {
    return false
  }
  let (rows, owner) = match access.source {
    ManagedRelationFiles(owner, inputs, keyed) =>
      (NativeLocalManagedFileSources::Query(inputs, keyed), owner)
    ManagedWholeRelationFiles(owner, inputs, keyed) =>
      (NativeLocalManagedFileSources::WholeSet(inputs, keyed), owner)
    _ => return false
  }
  let plan = rows.decision_plan(
    access.base.host.session,
    owner,
    prepared,
    access.base.request,
    true,
  )
  let mut index = 0
  let checked = rows.authorize(access.base.principal, access.base.connection, (
    tuple,
    _,
  ) => {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      plan.acquisition_original(index, coordinates, tuple) is Some(original) &&
      delegation.matches_acquisition(index, original) else {
      return Err(OtherDenied)
    }
    index += 1
    Ok(())
  })
  guard checked is Ok(_) &&
    index == @host.client_direct_acquisition_occurrence_count(occurrences) else {
    return false
  }
  self.access = Some({
    ..access,
    base: {
      ..access.base,
      source_read_grant: ImmediateSourceReadGrant(
        access.base.request,
        delegation,
      ),
    },
  })
  true
}
