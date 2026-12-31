///|
pub(all) enum ClientInstalledOriginalSourceRead {
  OriginalQueryRead(
    ClientInstalledSourceRead,
    @planning.QueryRequirement,
    @row_source_host.RowAcquisition,
    ClientInstalledCaptureCapacity,
  )
  OriginalWholeRead(
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  )
  SourceOccurrenceMismatch
}

///|
/// Lend the declared provider the selected acquisition from its original Pure
/// Plan. Both the occurrence check and the choice of acquisition use the
/// retained plan, before opening any read.
pub fn begin_installed_original_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  slot : Int32,
  coordinates~ : (Int32, Int32, Int32)? = None,
) -> Result[ClientInstalledOriginalSourceRead, ClientInstalledManagedRunIssue] {
  if coordinates is Some(expected) {
    let actual = match
      installed_managed_source_occurrence(owner, prepared, request, slot) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    if actual != expected {
      return Ok(SourceOccurrenceMismatch)
    }
  }
  begin_installed_selected_original_source_read(
    owner,
    Pure(prepared),
    request,
    declaration,
    slot,
  )
}

///|
// The admitted plan already selected the shape of this individual receipt.
// Opening it still uses the corresponding original owner and current fence.
fn begin_installed_selected_original_source_read(
  owner : ClientInstalledManagedRun,
  prepared : ClientLocalSequenceOwner,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  slot : Int32,
) -> Result[ClientInstalledOriginalSourceRead, ClientInstalledManagedRunIssue] {
  let kind = match
    installed_original_source_input_kind(owner, prepared, request, slot) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match kind {
    WholeSourceInput => {
      let read = match prepared {
        Pure(prepared) =>
          begin_installed_managed_whole_source_read_at(
            owner, prepared, request, declaration, slot,
          )
        Effect(prepared) =>
          begin_installed_effect_managed_whole_source_read(
            owner, prepared, request, declaration, slot,
          )
      }
      read.map(data => {
        let (read, original, acquisition, capacity) = data
        OriginalWholeRead(read, original, acquisition, capacity)
      })
    }
    QuerySourceInput => {
      let read = match prepared {
        Pure(prepared) =>
          begin_installed_managed_capture_source_read(
            owner, prepared, request, declaration, slot,
          )
        Effect(_) =>
          begin_installed_effect_managed_source_read(owner, declaration, slot)
      }
      read.map(data => {
        let (read, requirement, acquisition, capacity) = data
        OriginalQueryRead(read, requirement, acquisition, capacity)
      })
    }
  }
}

///|
// Lowering packs the two plan inventories differently. Borrow the selected
// Whole capacity from its own slot before interpreting the common shape.
fn installed_original_source_input_kind(
  owner : ClientInstalledManagedRun,
  prepared : ClientLocalSequenceOwner,
  request : @publication_host.ClientRequestIdentity,
  slot : Int32,
) -> Result[
  ClientInstalledEffectSourceInputKind,
  ClientInstalledManagedRunIssue,
] {
  let whole = match prepared {
    Pure(_) =>
      owner.captured_preparation.bind(plan => {
        prepared_installed_managed_whole_source_capacity(plan, slot)
      })
    Effect(prepared) => {
      guard owner.original is Some(original) &&
        physical_equal(original, owner) &&
        owner.ledger is Some(_) &&
        physical_equal(owner.request, request) &&
        owner.preparation is Some(PlannedEffectManaged(_, plan)) &&
        physical_equal(plan.prepared, prepared) &&
        physical_equal(plan.request, request) &&
        plan.whole_sources.get(slot) is Some(selected) else {
        return Err(ForeignOriginal)
      }
      selected.map(pair => pair.1)
    }
  }
  Ok(if whole is Some(_) { WholeSourceInput } else { QuerySourceInput })
}

///|
/// Borrow the original Row acquisition retained by this Pure Plan. The
/// existing Run owns admission/current/cleanup; this tuple creates no query,
/// declaration, provider quote, permission or replacement resource owner.
pub fn begin_installed_managed_capture_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  occurrence : Int32,
) -> Result[
  (
    ClientInstalledSourceRead,
    @planning.QueryRequirement,
    @row_source_host.RowAcquisition,
    ClientInstalledCaptureCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  if owner.preparation is Some(PreparationContentManaged(_, _)) {
    return begin_installed_content_original_source_read(
      owner, prepared, request, declaration, occurrence,
    )
  }
  guard owner.preparation is Some(PureManaged(_, original)) &&
    physical_equal(original, prepared) &&
    physical_equal(owner.request, request) &&
    owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
    capacity.original_input &&
    capacity.acquisition is Some(acquisition) else {
    return Err(ForeignOriginal)
  }
  // A base Row Plan retains its actual acquisition without an extra provider
  // recipe. When a provider was selected, keep its original binding in full;
  // absence cannot replace a selected recipe or manufacture physical backing.
  if capacity.provider is Some((selected, provider)) &&
    (
      !physical_equal(selected, acquisition) ||
      !installed_provider_row_capture_capacity_matches(
        capacity, acquisition, provider,
      )
    ) {
    return Err(ForeignOriginal)
  }
  let requirement = capacity.requirement
  match
    @row_source_host.check_row_acquisition_original(
      acquisition, declaration, requirement,
    ) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  // This existing constructor crosses current once and retains the partial
  // read on the original Run before any following refusal can escape.
  let read = match begin_installed_managed_capture_read(owner, occurrence) {
    Err(issue) => return Err(issue)
    Ok(read) => read
  }
  // Current may reenter. Recheck the captured originals without another
  // callback or reconstructing the acquisition after that same boundary.
  guard owner.preparation is Some(PureManaged(_, original)) &&
    physical_equal(original, prepared) &&
    physical_equal(owner.request, request) &&
    owner.captured_preparation is Some(original_plan) &&
    physical_equal(original_plan, plan) &&
    installed_plan_query_capacity(plan, occurrence) is Some(original_capacity) &&
    physical_equal(original_capacity, capacity) else {
    return Err(ForeignOriginal)
  }
  read.declaration = Some(declaration)
  Ok((read, requirement, acquisition, capacity))
}

///|
/// Borrow the same pending Catalog Query capture retained by the checked Plan.
/// No Row read token, new query, capacity quote or read permission is issued.
pub fn installed_managed_pending_catalog_query(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  occurrence : Int32,
) -> Result[
  (@planning.QueryRequirement, ClientInstalledCaptureCapacity),
  ClientInstalledManagedRunIssue,
] {
  match require_installed_managed_run(owner) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match check_installed_managed_run_binding(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard owner.preparation is Some(PureManaged(_, original)) &&
    physical_equal(original, prepared) &&
    physical_equal(owner.request, request) &&
    owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
    !capacity.original_input &&
    capacity.acquisition is None &&
    capacity.provider is None else {
    return Err(ForeignOriginal)
  }
  Ok((capacity.requirement, capacity))
}

///|
/// The selected Content Plan already owns this original Direct acquisition
/// and capacity. Keep the existing Source read slot/current/retirement owner;
/// no new query, source declaration or quote is produced here.
fn begin_installed_content_original_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  occurrence : Int32,
) -> Result[
  (
    ClientInstalledSourceRead,
    @planning.QueryRequirement,
    @row_source_host.RowAcquisition,
    ClientInstalledCaptureCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.preparation is Some(PreparationContentManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    physical_equal(owner.request, request) &&
    owner.content is KeyedContent(selected, _) &&
    physical_equal(selected.prepared, prepared) &&
    installed_managed_source_occurrence(owner, prepared, request, occurrence)
    is Ok(_) &&
    selected.direct.original_input &&
    selected.direct.provider is None &&
    selected.direct.acquisition is Some(acquisition) else {
    return Err(ForeignOriginal)
  }
  let capacity = selected.direct
  let requirement = capacity.requirement
  match
    @row_source_host.check_row_acquisition_original(
      acquisition, declaration, requirement,
    ) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  let read = match begin_installed_managed_run_source_read(owner, occurrence) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // Current may synchronously retire or replace the selected Run payload.
  // Preserve the original read on refusal, but publish no stale tuple.
  guard owner.preparation is Some(PreparationContentManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    physical_equal(owner.request, request) &&
    owner.content is KeyedContent(original, _) &&
    physical_equal(original, selected) &&
    owner.reads.get(occurrence) is Some(Some(original_read)) &&
    physical_equal(original_read, read) else {
    return Err(ForeignOriginal)
  }
  read.requirement = Some(requirement)
  read.acquisition = Some(acquisition)
  read.declaration = Some(declaration)
  Ok((read, requirement, acquisition, capacity))
}

///|
/// Borrow the Read selected by the installed Plan for the caller's return.
pub fn installed_original_source_read(
  selected : ClientInstalledOriginalSourceRead,
) -> ClientInstalledSourceRead? {
  match selected {
    OriginalQueryRead(read, _, _, _) | OriginalWholeRead(read, _, _, _) =>
      Some(read)
    SourceOccurrenceMismatch => None
  }
}

///|
/// Open the same accounted RowRun for any installed row response.
pub fn start_installed_original_source_rows(
  selected : ClientInstalledOriginalSourceRead,
  ledger : @resources.Ledger,
  nonce : String,
  stop : (@row_source_host.RowAttempt) -> Bool,
  transfer : Int64,
  execution : Int64,
  listing~ : Bool = false,
  response_capacity~ : Bool = false,
) -> Result[@row_source_host.RowRun, ClientInstalledSourceReadIssue] {
  match selected {
    OriginalQueryRead(read, _, acquisition, capacity) => {
      let provider = capacity.provider.map(value => value.1)
      if listing {
        start_installed_source_read_listing_rows(
          read,
          acquisition,
          provider,
          nonce,
          stop,
          transfer,
          execution,
          response_capacity~,
        )
      } else {
        start_installed_source_read_provider_rows(
          read, acquisition, provider, nonce, stop, transfer, execution,
        )
      }
    }
    OriginalWholeRead(read, _, acquisition, _) => {
      guard @row_source_host.row_input_acquisition_is_listing(acquisition) ==
        listing else {
        return Err(ForeignOriginal)
      }
      start_installed_whole_source_read_rows(
        read,
        acquisition,
        nonce,
        stop,
        transfer,
        execution,
        expected_ledger=Some(ledger),
      )
    }
    SourceOccurrenceMismatch => Err(ForeignOriginal)
  }
}

///|
pub fn borrow_installed_original_source_rows(
  selected : ClientInstalledOriginalSourceRead,
  run : @row_source_host.RowRun,
) -> Result[
  @row_source_host.RowRunResponseBorrow,
  @row_source_host.RowHostIssue,
] {
  match selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      @row_source_host.borrow_row_run_responses(run, acquisition)
    OriginalWholeRead(_, _, acquisition, _) =>
      @row_source_host.borrow_row_input_run_responses(run, acquisition)
    SourceOccurrenceMismatch => Err(ForeignDeclaration)
  }
}

///|
pub fn capture_installed_original_source_rows(
  selected : ClientInstalledOriginalSourceRead,
  run : @row_source_host.RowRun,
) -> Result[@row_source_host.RowSourceCapture, ClientInstalledSourceReadIssue] {
  match selected {
    OriginalWholeRead(read, _, _, _) =>
      capture_installed_whole_source_read(read)
    OriginalQueryRead(_) =>
      @row_source_host.capture_row_run(run).map_err(issue => Acquisition(issue))
    SourceOccurrenceMismatch => Err(ForeignOriginal)
  }
}
