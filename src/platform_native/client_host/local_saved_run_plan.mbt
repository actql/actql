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
  self.lookup_submitted_run_plan_for_original_with_operations(
    crypto,
    principal,
    connection,
    selected,
    operations~,
    capture~,
  )
}

///|
fn NativeLocalHostConnection::lookup_submitted_run_plan_for_original_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  selected : NativeClientOriginalRunSelection,
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
  limits~ : (Int32, Int32, Int32)? = None,
  authority~ : NativeLocalPolicyAuthority? = None,
  for_sample~ : Bool = false,
) -> Result[NativeClientSavedRunPlan, NativeClientSavedRunStateIssue] {
  let current = () => {
    // The configured Account already authorized this exact Read. Looking
    // it up as a Local principal would replace its memo before disclosure.
    if authority is Some(admitted) &&
      admitted.configured_read_account is Some(_) {
      return capture is Some(read) &&
        admitted.scope == selected.scope &&
        admitted.principal == principal &&
        admitted.connection == connection &&
        physical_equal(admitted.host, self) &&
        admitted.current_in_original_run_read(read)
    }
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
            match (original.observation.plan(), limits) {
              (None, _) => None
              (Some(plan), None) => Some(plan.view)
              (Some(plan), Some(limits)) => {
                // The retained Read authenticated this plan. Fund selection
                // from its actual size even when only a Sample is returned.
                let capacity = if for_sample {
                  3L * plan.view.length().to_int64()
                } else {
                  limits.0.to_int64()
                }
                guard @scalar.admit_utf8_length64(plan.view, capacity)
                  is Ok(bytes) &&
                  operations.reads.before_metadata_construction is Some(reserve) else {
                  return Err(CapacityExceeded)
                }
                if native_fund_execution_decision_decode(bytes, reserve)
                  is Err(issue) {
                  return Err(issue)
                }
                if !for_sample &&
                  @host.client_check_retained_run_plan_limits(
                    plan,
                    run.definition,
                    @host.client_request_program_cid(run.request),
                    limits,
                  )
                  is Err(_) {
                  return Err(CapacityExceeded)
                }
                Some(plan.view)
              }
            }
          }
        }
        let attempts = if !for_sample && plan is Some(_) && capture is Some(_) {
          match
            native_saved_run_execution_attempts(
              run.request,
              run.definition,
              operations.reads,
              capacity=limits.map(value => value.0).unwrap_or(2147483519),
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
  capacity~ : Int32,
) -> Result[String?, NativeClientRunJournalIssue] {
  guard reads.before_metadata_construction is Some(reserve) else {
    return Err(CustodyLost)
  }
  let attempts = match
    native_read_saved_run_execution_attempts(
      request,
      definition,
      reads,
      (capacity, capacity, capacity),
      range=RunDecisions,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @host.client_run_execution_attempts_wire(
    attempts,
    capacity,
    capacity,
    capacity,
    fund_output=Some((bytes, nodes, depth) => {
      native_fund_execution_decision_output(bytes, nodes, depth, reserve)
      is Ok(_)
    }),
  ).map_err(issue => {
    match issue {
      CapacityExceeded => CapacityExceeded
      _ => Encoding
    }
  })
}

///|
fn native_read_saved_run_execution_attempts(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  reads : NativeClientJournalReadAccess,
  limits : (Int32, Int32, Int32),
  range~ : @host.ClientRunExecutionDecisionRange,
) -> Result[
  Array[@host.ClientRunExecutionDecision],
  NativeClientRunJournalIssue,
] {
  guard reads.before_metadata_construction is Some(reserve) else {
    return Err(CustodyLost)
  }
  match
    @host.read_client_run_execution_attempts(
      request,
      definition,
      limits.0,
      limits.1,
      limits.2,
      range~,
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
        match native_fund_execution_decision_decode(bytes, reserve) {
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
    Ok(value) => Ok(value)
    Err(Observation(issue)) => Err(issue)
    Err(InvalidDecision(CapacityExceeded)) => Err(CapacityExceeded)
    Err(InvalidDecision(_)) => Err(CustodyLost)
  }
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

///|
/// Read the Plan of the already selected original under the same current
/// RunRead authorization as the CLI entrance.
pub fn NativeLocalJournalCapture::lookup_submitted_run_plan_for_original_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  limits : (Int32, Int32, Int32),
  for_sample~ : Bool = false,
) -> Result[
  Result[NativeClientSavedRunPlan, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_original_run_read(self) &&
    authority.scope == original.scope else {
    return Err(CustodyLost)
  }
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    Ok(
      host.lookup_submitted_run_plan_for_original_with_operations(
        self.crypto,
        authority.principal,
        authority.connection,
        original,
        operations~,
        capture=Some(self),
        limits=Some(limits),
        authority=Some(authority),
        for_sample~,
      ),
    )
  })
}
