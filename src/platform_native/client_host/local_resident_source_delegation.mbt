///|
fn NativeLocalJournalCapture::installed_source_answering_authorities(
  self : Self,
  principal : String,
  connection : String,
  source_ref : String,
) -> Array[String]? {
  guard self.retained_operator_settings() is Some((settings, _, _)) &&
    settings.principal == principal &&
    settings.connection == connection else {
    return None
  }
  settings.source_acquisition_answering_authorities
  .iter()
  .find_first(selection => selection.0 == source_ref)
  .map(selection => selection.1)
}

///|
// The transport supplies an answer port. Account and scope are projected from
// the installed Run authority every time the common decision needs them.
priv struct NativeLocalSourceDecision {
  principal : String
  connection : String
  scope : String
  answer : NativeLocalSourceHostAnswer
  current_account : () -> @authorization.AdmittedAccountConfiguration?
}

///|
fn NativeLocalRunPolicyBinding::source_decision(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
) -> NativeLocalSourceDecision? {
  if self.https_write is Some(write) {
    return write.source_decision()
  }
  self.local_source_answer.map(answer => {
    principal: self.principal,
    connection: self.connection,
    scope: self.scope,
    answer,
    current_account: () => {
      self.current_local_account_in_original_read(capture, Some(request), true)
    },
  })
}

///|
fn NativeLocalSourceDecision::matches(
  self : Self,
  request : @host.ClientRequestIdentity,
  decision : @authorization.DecisionRequest,
) -> Bool {
  let subject = decision.subject()
  @host.client_request_authority_scope_cid(request) == self.scope &&
  subject.tuple.principal == self.principal &&
  (self.current_account)() is Some(account) &&
  account.account_id() == subject.account_id &&
  account.configuration_cid() == subject.configuration_cid &&
  @authorization.evaluate_account(account, subject.tuple) is Delegate(matched) &&
  matched.entry_id == subject.entry_id
}

///|
/// Lend the callback only for a DecisionRequest already bound by the installed
/// Host to approved answering authorities. The caller owns the callback wait
/// and enters the original Read again before admitting its answer.
fn NativeLocalSourceDecision::prepare_source_decision(
  self : Self,
  original : @host.ClientRequestIdentity,
  source : @host.ClientSourceAcquisitionOriginal,
  decision : @authorization.DecisionRequest,
) -> (
  async () -> @authorization.HostAnswer noraise,
  (@authorization.HostAnswer) -> @authorization.DispatchAuthorization?,
)? {
  let subject = decision.subject()
  guard @host.client_request_authority_scope_cid(original) == self.scope &&
    @host.client_request_scope_cid(original) == subject.context_cid &&
    subject.boundary is Acquisition &&
    subject.tuple ==
    {
      principal: self.principal,
      connection: self.connection,
      resource: source.source_ref,
      operation: "read",
    } &&
    @host.client_source_acquisition_read_tuple_cid(subject.tuple) ==
    Some(source.read_tuple_cid) &&
    @host.client_source_acquisition_subject_cid(source) ==
    Some(subject.subject_cid) &&
    (self.current_account)() is Some(account) &&
    account.account_id() == subject.account_id &&
    account.configuration_cid() == subject.configuration_cid &&
    @authorization.evaluate_account(account, subject.tuple) is Delegate(matched) &&
    matched.entry_id == subject.entry_id else {
    return None
  }
  let invoke : async () -> @authorization.HostAnswer noraise = () => {
    (self.answer)(decision)
  }
  Some(
    (
      invoke,
      host_answer => {
        guard (self.current_account)() is Some(current) &&
          current.configuration_cid() == subject.configuration_cid &&
          @authorization.admit_host_answer(decision, host_answer)
          is Ok(AuthorizedForDispatch(HostPermit(_, _, _)) as admitted) else {
          return None
        }
        @authorization.bind_dispatch_authorization(
          current,
          subject.tuple,
          Acquisition,
          subject.subject_cid,
          subject.context_cid,
          delegated_action=Some(admitted),
        ).to_option()
      },
    ),
  )
}

///|
priv enum NativeLocalSourceDelegationIssue {
  SourceDecisionRefused((String, String))
  SourceDecisionOriginal(NativeLocalAdoptionIssue)
}

///|
fn resident_source_refused(code : String) -> NativeLocalSourceDelegationIssue {
  SourceDecisionRefused(
    (code, @host.client_submit_problem_classification(code)),
  )
}

///|
// Both the Query requirements and the physical configuration are the originals
// supplied to this Run's resident entry. The captured file body identifies the
// installed binding, independently of the checked logical Source and Query.
fn configured_resident_source_acquisition_original(
  requirement : @planning.QueryRequirement,
  coordinates : (Int32, Int32, Int32),
  installation : NativeLocalCooperativeResidentSourceInstallation,
  tuple : @authorization.AccessTuple,
) -> @host.ClientSourceAcquisitionOriginal? {
  let source = installation.source
  let binding = installation.original
  guard @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) &&
    facts.source_ref == source.source_ref &&
    facts.source_contract_cid == source.source_contract_cid &&
    @host.client_source_acquisition_read_tuple_cid(tuple)
    is Some(read_tuple_cid) else {
    return None
  }
  let physical : Json = {
    "database": Json::string(source.database_path),
    "schema": Json::string(source.database_schema),
    "table": Json::string(source.table),
  }
  let physical_binding_cid = @canonical.cid_value(
    @canonical.from_json(physical, 16, 4, 65536, data_keys=true),
    65536,
    16,
    4,
  ) catch {
    _ => return None
  }
  let binding_cid = "sha256:" + @sha.hex(binding.body)
  let (stage, input, task) = coordinates
  let (input_contract, output_contract) = @planning.query_requirement_contracts(
    requirement,
  )
  Some({
    coordinates: [stage, input, task],
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    source_view_contract_cid: facts.source_view_contract_cid,
    whole_input: false,
    selection_cids: [
      @planning.query_requirement_cid(requirement),
      input_contract,
      output_contract,
    ],
    read_tuple_cid,
    physical_binding_cid,
    connector_id: "duckdb",
    connector_registration: binding.name,
    connector_revision: binding_cid,
    binding_cid,
  })
}

///|
fn resident_source_delegation_matches_work(
  original : @host.ClientSourceDelegationOriginal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @host.PreparedClientProgram,
  managed : @local.ClientInstalledManagedRun,
  installations : Array[NativeLocalCooperativeResidentSourceInstallation],
  principal : String,
  connection : String,
) -> Bool {
  guard original.mutation_for(request, definition) is Some(_) &&
    @local.installed_managed_capture_duckdb_requirements_original(
      managed, prepared, request,
    )
    is Some(requirements) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) &&
    @host.client_direct_acquisition_occurrence_count(occurrences) ==
    requirements.length() else {
    return false
  }
  for index, requirement in requirements {
    let (resource, _) = @planning.query_requirement_source(requirement)
    let tuple : @authorization.AccessTuple = {
      principal,
      connection,
      resource,
      operation: "read",
    }
    guard installations
      .iter()
      .find_first(item => item.original.source_ref == resource)
      is Some(installation) &&
      @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      configured_resident_source_acquisition_original(
        requirement, coordinates, installation, tuple,
      )
      is Some(source) &&
      original.matches_acquisition(index, source) else {
      return false
    }
  }
  true
}

///|
// Only an existing checked resident Query can offer a delegated acquisition.
// The JS wait runs with the original Journal Read suspended. Its verified
// answer is consumed in that same Read before the existing Run admission.
async fn NativeLocalJournalCapture::authorize_resident_source(
  self : Self,
  source_decision : NativeLocalSourceDecision,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  installations : Array[NativeLocalCooperativeResidentSourceInstallation],
) -> Result[
  @host.ClientSourceDelegationOriginal?,
  NativeLocalSourceDelegationIssue,
] noraise {
  let denied = resident_source_refused("ACTQL_E_ACCOUNT_DENIED")
  guard (source_decision.current_account)() is Some(account) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) else {
    return Err(denied)
  }
  let count = @host.client_direct_acquisition_occurrence_count(occurrences)
  let width = count.to_int64()
  guard @execution.preparation_representation_cost({
      record_headers: 4L + 3L * width,
      reference_slots: 8L + 9L * width,
      scalar_words: 12L + 10L * width,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(inventory) &&
    self.fund_saved_result_read_metadata(inventory, inventory) else {
    return Err(SourceDecisionOriginal(ConfigurationLimit))
  }
  let tuples : Array[@authorization.AccessTuple] = []
  let outcomes : Array[@authorization.AccountOutcome] = []
  for index in 0..<count {
    guard @host.client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
      return Err(SourceDecisionOriginal(CustodyLost))
    }
    let tuple : @authorization.AccessTuple = {
      principal: source_decision.principal,
      connection: source_decision.connection,
      resource: facts.source_ref,
      operation: "read",
    }
    let outcome = self.evaluate_read_account(account, tuple)
    if outcome is @authorization.Deny(_) {
      return Err(denied)
    }
    tuples.push(tuple)
    outcomes.push(outcome)
  }
  if !outcomes.any(outcome => outcome is Delegate(_)) {
    return Ok(None)
  }
  guard @local.installed_managed_capture_duckdb_requirements_original(
      managed, prepared, request,
    )
    is Some(requirements) &&
    requirements.length() == count else {
    return Err(denied)
  }
  let originals : Array[@host.ClientSourceAcquisitionOriginal] = []
  let decisions : FixedArray[@authorization.DispatchAuthorization?] = FixedArray::make(
    count,
    None,
  )
  for index in 0..<count {
    let tuple = tuples[index]
    guard installations
      .iter()
      .find_first(item => item.original.source_ref == tuple.resource)
      is Some(installation) &&
      @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      configured_resident_source_acquisition_original(
        requirements[index],
        coordinates,
        installation,
        tuple,
      )
      is Some(source) else {
      return Err(SourceDecisionOriginal(CustodyLost))
    }
    originals.push(source)
    if outcomes[index] is Delegate(matched) {
      guard self.installed_source_answering_authorities(
          tuple.principal,
          tuple.connection,
          tuple.resource,
        )
        is Some(authorities) &&
        @host.client_source_acquisition_subject_cid(source) is Some(subject_cid) &&
        @authorization.prepare_decision_request(
          matched,
          configuration_cid=account.configuration_cid(),
          boundary=Acquisition,
          subject_cid~,
          context_cid=@host.client_request_scope_cid(request),
          answering_authorities=authorities,
        )
        is Ok(decision) &&
        source_decision.prepare_source_decision(request, source, decision)
        is Some((invoke, admit)) else {
        return Err(denied)
      }
      match self.suspend_original_read_for_preparation() {
        Err(issue) => return Err(SourceDecisionOriginal(issue))
        Ok(_) => ()
      }
      let answer = invoke()
      // Application code ran while this Read was suspended. Recheck the
      // adopted settings and Journal before accepting the plain answer.
      let current = match (self.original_resources, self.opening) {
        (Some(original), JournalAcquired(host)) =>
          original.check_journal_current(host)
        _ => Err(OriginalResourceScopePending)
      }
      let resumed = self.resume_original_read_after_preparation()
      match (current, resumed) {
        (Err(issue), _) | (_, Err(issue)) =>
          return Err(SourceDecisionOriginal(issue))
        (Ok(_), Ok(_)) => ()
      }
      if answer is @authorization.Failure(reason) {
        return Err(
          resident_source_refused(
            @authorization.decision_failure_error_code(reason),
          ),
        )
      }
      guard self.installed_source_answering_authorities(
          tuple.principal,
          tuple.connection,
          tuple.resource,
        ) ==
        Some(authorities) &&
        admit(answer) is Some(permit) else {
        return Err(denied)
      }
      decisions[index] = Some(permit)
    }
  }
  self
  .with_original_journal_queries((_, queries) => {
    @host.prepare_client_source_delegation_original(
      prepared,
      request,
      definition,
      {
        environment_cid: @host.prepared_client_check_environment_cid(prepared),
        acquisitions: FixedArray::from_array(originals),
      },
      decisions,
      source_decision.principal,
      source_decision.connection,
      (bytes, nodes, depth) => {
        queries
        .prepare_row_construction(bytes, nodes, depth)
        .map_err(_ => @host.CapacityExceeded)
      },
    ).map_err(issue => {
      Journal(
        match issue {
          CapacityExceeded => CapacityExceeded
          Encoding => CustodyLost
        },
      )
    })
  })
  .map(original => Some(original))
  .map_err(issue => SourceDecisionOriginal(issue))
}
