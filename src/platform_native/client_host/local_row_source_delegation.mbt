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
    Query(inputs) => ManagedRelationFiles(owner, inputs)
    WholeSet(inputs) => ManagedWholeRelationFiles(owner, inputs)
  }
}

///|
fn NativeLocalManagedFileSources::catalog_queries(self : Self) -> Bool {
  self is Query(inputs) &&
  !inputs.is_empty() &&
  inputs.all(input => input.physical is CatalogQuery(_))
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
priv enum NativeLocalRowReadTarget {
  FileTarget(@row_file.NativeRelationFileSelection)
  SiteTarget(String)
}

///|
fn NativeLocalManagedFileSources::row_acquisition_original(
  self : Self,
  index : Int32,
  coordinates : (Int32, Int32, Int32),
  tuple : @authorization.AccessTuple,
  installed : NativeLocalRowReadSelection,
) -> @host.ClientSourceAcquisitionOriginal? {
  let (declaration, facts, selection, target) = match self {
    Query(sources) => {
      guard sources.get(index) is Some(source) &&
        source.row is Some((declaration, acquisition)) else {
        return None
      }
      let requirement = @rows.row_acquisition_requirement(acquisition)
      guard @planning.query_requirement_source_evidence_facts(requirement)
        is Some(facts) else {
        return None
      }
      let target : NativeLocalRowReadTarget = match source.physical {
        SiteRow(reference, _, _, _) => SiteTarget(reference)
        FileRow(_, selection, _) => FileTarget(selection)
        CatalogQuery(_) => return None
      }
      (declaration, facts, source_query_selection(requirement), target)
    }
    WholeSet(sources) => {
      guard sources.get(index) is Some(source) &&
        source.declaration is Some(declaration) else {
        return None
      }
      let acquisition = @local.installed_whole_source_acquisition(
        source.capacity,
      )
      let program = @rows.row_input_program(acquisition)
      let target : NativeLocalRowReadTarget = match source.physical {
        SiteInput(reference, _, _, _) => SiteTarget(reference)
        FileInput(_, selection, _, _) => FileTarget(selection)
        CatalogInput(_) | CapturedCatalogInput(_, _) => return None
      }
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
  }
  guard installed.bindings.get(facts.source_ref) is Some(binding) &&
    @rows.row_declaration_view(declaration, facts.source_ref) is Some(view) &&
    view.resource == tuple.resource &&
    view.view_cid == facts.source_view_contract_cid else {
    return None
  }
  let physical = match (binding, target) {
    (FileView(directory, name, view_cid, scope), FileTarget(file)) if file.directory ==
      directory &&
      file.name == name &&
      view.view_cid == view_cid => scope
    (SiteView(_, view_cid, schema_cid), SiteTarget(reference)) if reference ==
      facts.source_ref &&
      view.view_cid == view_cid &&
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
    whole_input=self is WholeSet(_),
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
    access.base.source_delegation is None &&
    self.payload is Some((prepared, _, definition)) &&
    delegation.mutation_for(access.base.request, definition) is Some(_) &&
    access.base.host.session.selected_row_reads() is Some(installed) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) else {
    return false
  }
  let rows : NativeLocalManagedFileSources = match access.source {
    ManagedRelationFiles(_, inputs) => Query(inputs)
    ManagedWholeRelationFiles(_, inputs) => WholeSet(inputs)
    _ => return false
  }
  let mut index = 0
  let checked = rows.authorize(access.base.principal, access.base.connection, (
    tuple,
    _,
  ) => {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      rows.row_acquisition_original(index, coordinates, tuple, installed)
      is Some(original) &&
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
    base: { ..access.base, source_delegation: Some(delegation), },
  })
  true
}
