///|
pub fn NativeLocalJournalCapture::saved_run_explanation_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  selection : NativeClientOriginalRunSelection,
  limits : (Int32, Int32, Int32),
  context : Bool,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard authority.belongs_to_original_run_read(self) &&
    authority.scope == selection.scope else {
    return Err(Journal(AuthorizationDenied))
  }
  self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      let run = match
        host.journal.retained(selection.request, reads=Some(reads)) {
        Ok(Some(run)) => run
        Ok(None) => return Err(Journal(CustodyLost))
        Err(issue) => return Err(Journal(issue))
      }
      guard @publication.publication_contract_identity(run.definition) ==
        @publication.publication_contract_identity(selection.definition) else {
        return Err(Journal(ForeignRun))
      }
      let reply = native_saved_run_explanation(
        run,
        authority.scope,
        reads,
        limits,
        context,
      ).map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      guard authority.current_in_original_run_read(self) else {
        return Err(Journal(AuthorizationDenied))
      }
      reply
    })
  })
}

///|
fn native_saved_run_explanation(
  run : NativeClientRunRecord,
  scope : String,
  reads : NativeClientJournalReadAccess,
  limits : (Int32, Int32, Int32),
  context : Bool,
) -> Result[String, NativeClientRunJournalIssue] {
  guard reads.before_metadata_construction is Some(reserve) &&
    @publication.publication_contract_run_definition_scope(run.definition)
    is Some(namespace_id) else {
    return Err(CustodyLost)
  }
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let program_cid = @host.client_request_program_cid(run.request)
  let parameters_cid = @host.client_request_parameters_cid(run.request)
  let original_plan = run.observation_original.bind(original => {
    original.observation.plan()
  })
  let effect = if run.effect_material_originals is Some(_) {
    let point = @host.client_effect_run_explanation_point(run.request)
    match
      read_native_explanation_row(
        reads,
        point,
        @host.CLIENT_EFFECT_RUN_EXPLANATION_RECORD_BYTES,
      ) {
      Err(issue) => return Err(issue)
      Ok(None) => None
      Ok(Some(row)) => {
        match
          native_fund_execution_decision_decode(
            row.body.length().to_int64(),
            reserve,
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        match
          @host.read_client_effect_run_explanation_record(
            row,
            run.request,
            run.definition,
          ) {
          Ok(value) => Some(value)
          Err(_) => return Err(CustodyLost)
        }
      }
    }
  } else {
    None
  }
  let mut plan = original_plan.map(value => value.plan)
  let mut view = original_plan.map(value => value.view)
  let mut facts : @host.ClientRetainedExplanationFacts = Missing
  let mut context_wire = None
  let mut template = None
  if effect is Some(wires) {
    let (value, geometry) = match
      native_cold_run_plan_input("compiled_plan", wires.compiled_plan, reserve) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    guard @publication.admit_saved_compiled_plan_value(
        wires.compiled_plan,
        value,
        geometry.0,
        geometry.1,
        geometry.2,
      )
      is Ok(compiled) else {
      return Err(CustodyLost)
    }
    plan = Some(compiled)
    view = Some(wires.plan)
    facts = Retained(wires.facts)
    context_wire = Some(wires.context)
    template = Some(wires.invocation_template)
  } else if !context && run.effect_material_originals is None {
    let point = @host.client_local_run_explanation_facts_point(
      @host.client_request_scope_cid(run.request),
    )
    match
      read_native_explanation_row(
        reads, point, @host.client_local_run_explanation_facts_limit,
      ) {
      Err(Physical(@sqlite.BodyTooLarge)) => facts = Refused(ReadLimit)
      Err(issue) => return Err(issue)
      Ok(None) => ()
      Ok(Some(row)) => {
        guard row.revision == 0L && original_plan is Some(_) else {
          return Err(CustodyLost)
        }
        if row.body.length() > limits.0 {
          facts = Refused(ReadLimit)
        } else {
          match
            native_fund_execution_decision_decode(
              row.body.length().to_int64(),
              reserve,
            ) {
            Err(issue) => return Err(issue)
            Ok(_) => ()
          }
          facts = Retained(@utf8.decode(row.body)) catch {
            _ => Refused(EncodingRejected)
          }
        }
      }
    }
  }
  // The Plan still has its own codec when Facts are absent or refused.
  if !context &&
    facts is Retained(wire) &&
    @scalar.utf8_length_within(wire, limits.0) is None {
    facts = Refused(ReadLimit)
  }
  let facts_wire = match facts {
    Retained(wire) => Some(wire)
    _ => None
  }
  if !context || (facts_wire is Some(_) && context_wire is Some(_)) {
    for
      (kind, wire) in [
        ("plan_view", view),
        ("explanation_facts", facts_wire),
        ("explanation_context", if context { context_wire } else { None }),
        ("bound_invocation_template", if context { template } else { None }),
      ] {
      if wire is Some(wire) {
        let (measurement, geometry) = match
          native_cold_plan_preflight(wire, reserve) {
          Err(InvalidStoredEncoding) => {
            // Facts may fail on their own. Plan and Context still require
            // the complete original, including when Facts are malformed.
            guard kind == "explanation_facts" && !context else {
              return Err(CustodyLost)
            }
            facts = Refused(EncodingRejected)
            continue
          }
          Err(Original(issue)) => return Err(issue)
          Ok(value) => value
        }
        @source.cancel_json_source_preflight(measurement)
        guard native_cold_plan_codec(kind, geometry) is Some(layout) else {
          return Err(CapacityExceeded)
        }
        match native_cold_plan_reserve_codec(layout, reserve) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      }
    }
  }
  let decisions = if context {
    []
  } else {
    match
      native_read_saved_run_execution_attempts(
        run.request,
        run.definition,
        reads,
        (limits.0, limits.0, limits.0),
        range=RunDecisions,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
  }
  match
    native_fund_execution_decision_output(limits.0, limits.1, limits.2, reserve) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let bind = (map, compiled) => {
    native_cold_plan_binding_working(map, compiled, limits, reserve) is Ok(_)
  }
  let reply = if context {
    @host.retained_client_run_explanation_context(
      run.definition,
      plan,
      program_cid,
      parameters_cid,
      view,
      facts_wire,
      context_wire,
      template,
      namespace_id,
      definition_cid,
      @host.CLIENT_EFFECT_RUN_EXPLANATION_BYTES,
      limits.0,
      limits.1,
      limits.2,
      bind,
    ).bind(projected => {
      @local.retained_explanation_context_wire(
        projected,
        namespace_id,
        scope,
        definition_cid,
        limits.0,
        limits.1,
        limits.2,
      )
    })
  } else {
    @host.retained_client_run_explanation_view(
      run.definition,
      plan,
      program_cid,
      parameters_cid,
      view,
      facts,
      namespace_id,
      scope,
      definition_cid,
      limits.0,
      limits.1,
      limits.2,
      before_binding=Some(bind),
      execution_decisions=decisions,
    )
  }
  reply.map_err(issue => {
    match issue {
      InvalidReadLimits
      | Encoding(_)
      | Contract(InvalidWire | InvalidLimits)
      | ConstructionUnavailable => CapacityExceeded
      ForeignFacts => ExplanationProjection(issue)
      _ => CustodyLost
    }
  })
}

///|
fn read_native_explanation_row(
  reads : NativeClientJournalReadAccess,
  point : @host.ClientJournalPhysicalKey,
  limit : Int32,
) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
  match
    (reads.read_bounded)(point.namespace_name, point.key, limit.to_int64()) {
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
    Ok(row) =>
      Ok(Some({ key: point.key, revision: row.revision, body: row.body, }))
  }
}
