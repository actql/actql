///|
/// Authenticated saved compiler metadata, not current permission, a restored
/// compilation, execution measurements or an operation that can start a Run.
struct NativeClientSavedRunPlan {
  original : NativeClientOriginalRunSelection
  view : String
  execution_attempts : String?
}

///|
pub fn NativeClientSavedRunPlan::original(
  self : NativeClientSavedRunPlan,
) -> NativeClientOriginalRunSelection {
  self.original
}

///|
pub fn NativeClientSavedRunPlan::wire(
  self : NativeClientSavedRunPlan,
) -> String {
  self.view
}

///|
pub fn NativeClientSavedRunPlan::execution_attempts_wire(
  self : Self,
) -> String? {
  self.execution_attempts
}

///|
fn NativeLocalHostConnection::lookup_submitted_run_plan_by_id_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  run_id : String,
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[NativeClientSavedRunPlan, NativeClientSavedRunStateIssue] {
  let selected = match
    self.select_original_run_id(
      crypto,
      principal,
      connection,
      run_id,
      operations~,
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let current = () => {
    saved_run_selection_current(
      self,
      crypto,
      principal,
      connection,
      selected.scope,
      capture~,
    )
  }
  let reads = Some(operations.reads)
  let (view, execution_attempts) = match
    self.journal.transaction_with_reads(
      () => {
        if !current() {
          return Err(AuthorizationDenied)
        }
        let run = match self.journal.retained(selected.request, reads~) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        if @publication.publication_contract_identity(run.definition) !=
          @publication.publication_contract_identity(selected.definition) {
          return Err(ForeignRun)
        }
        let plan = match run.run_observation_originals {
          None => None
          Some(wire) => {
            guard run.observation_original is Some(original) &&
              original.matches(
                wire,
                run.definition,
                Some(@host.client_request_program_cid(run.request)),
              ) else {
              return Err(CustodyLost)
            }
            // The actual retained row already admitted this exact plan.
            // Returning its immutable view does not create another frame.
            original.observation.plan().map(value => value.view)
          }
        }
        let attempts = if plan is Some(_) && capture is Some(_) {
          match
            native_saved_run_execution_attempts(
              run.request,
              run.definition,
              operations.reads,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        } else {
          None
        }
        if !current() {
          return Err(AuthorizationDenied)
        }
        Ok(plan.map(wire => (wire, attempts)))
      },
      reads~,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Unavailable)
    Err(issue) => return Err(Journal(issue))
  }
  if !current() {
    return Err(Journal(AuthorizationDenied))
  }
  Ok({ original: selected, view, execution_attempts, })
}

///|
fn native_saved_run_execution_attempts(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  reads : NativeClientJournalReadAccess,
) -> Result[String?, NativeClientRunJournalIssue] {
  guard reads.before_metadata_construction is Some(reserve) else {
    return Err(CustodyLost)
  }
  let capacity = 2147483519
  let attempts = match
    @host.read_client_run_execution_attempts(
      request,
      definition,
      capacity,
      capacity,
      capacity,
      (table, after) => {
        match (reads.observe_scan_body_extent)(table, after) {
          Ok((key, header)) =>
            Ok(
              Some({
                key,
                revision: header.revision,
                body_bytes: header.body_bytes,
              }),
            )
          Err(@sqlite.NotFound) => Ok(None)
          Err(issue) => Err(NativeClientRunJournalIssue::Physical(issue))
        }
      },
      (point, bytes) => {
        // Body size also bounds the number of decoded JSON nodes and units.
        guard @execution.execution_capacity_inventory_add(
            0L,
            ValueNodeSlots,
            bytes,
            1,
          )
          is Some(values) &&
          @execution.execution_capacity_inventory_add(
            values,
            CanonicalWireBytes,
            bytes,
            1,
          )
          is Some(peak) else {
          return Err(CapacityExceeded)
        }
        match reserve(peak, peak, 0L) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        (reads.read_bounded)(point.namespace_name, point.key, bytes)
        .map(row => {
          let retained : @host.ClientJournalPhysicalRow = {
            key: point.key,
            body: row.body,
            revision: row.revision,
          }
          Some(retained)
        })
        .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
      },
    ) {
    Ok(value) => value
    Err(Observation(issue)) => return Err(issue)
    Err(InvalidDecision(CapacityExceeded)) => return Err(CapacityExceeded)
    Err(InvalidDecision(_)) => return Err(CustodyLost)
  }
  @host.client_run_execution_attempts_wire(
    attempts, capacity, capacity, capacity,
  ).map_err(_ => Encoding)
}

///|
/// Read only the original stored map through this Host's independently current
/// RunRead. Missing legacy plan evidence stays unavailable without recapture.
pub fn NativeLocalHostConnection::lookup_submitted_run_plan_by_id(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  run_id : String,
) -> Result[NativeClientSavedRunPlan, NativeClientSavedRunStateIssue] {
  self.lookup_submitted_run_plan_by_id_with_operations(
    crypto,
    principal,
    connection,
    run_id,
    operations=standalone_journal_access(self.database),
  )
}

///|
/// Same original Read/SQL route as saved status. The outer result preserves
/// scope/return failure independently of the inner saved-metadata refusal.
pub fn NativeLocalJournalCapture::lookup_submitted_run_plan_by_id_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  run_id : String,
) -> Result[
  Result[NativeClientSavedRunPlan, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    Ok(
      host.lookup_submitted_run_plan_by_id_with_operations(
        self.crypto,
        principal,
        connection,
        run_id,
        operations~,
        capture=Some(self),
      ),
    )
  })
}
