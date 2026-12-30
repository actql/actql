///|
/// One exact checked receiving port and producing Model occurrence. This
/// declaration is authenticated with its selected settings file and carries
/// no successful attempt, typed result, input-read, or exchange authority.
priv struct NativeModelOutputDeclaration {
  input : Int32
  stage : Int32
  step : Int32
  task : String
  binding : String
  profile : String
  schema : String
  receiving_binding : String
  classification : @environment.DataClassification
}

///|
/// Closed output evidence declared by the adopter. Transport and file custody
/// are kept by the caller that lends this original policy to a receiving Work.
priv struct NativeModelOutputPolicy {
  receiving_task : String
  receiving_profile : String
  declarations : Array[NativeModelOutputDeclaration]
}

///|
fn native_model_output_policy_cid(
  fields : @decode.ObjectView,
  field : String,
) -> String? {
  guard native_model_http_policy_text(fields, field, 71) is Some(cid) &&
    cid.length() == 71 &&
    cid.has_prefix("sha256:") else {
    return None
  }
  for index in 7..<71 {
    let digit = cid[index].to_int()
    if !((48 <= digit && digit <= 57) || (97 <= digit && digit <= 102)) {
      return None
    }
  }
  Some(cid)
}

///|
fn native_model_output_declaration(
  cursor : @decode.Cursor,
) -> NativeModelOutputDeclaration? {
  guard @decode.closed_object(cursor, [
      "classification", "input_index", "producer_binding_cid", "producer_profile_cid",
      "producer_schema_cid", "producer_stage", "producer_step", "producer_task_cid",
      "receiving_binding_cid",
    ])
    is Ok(fields) &&
    native_model_http_policy_integer(fields, "input_index", 0L, 2147483647L)
    is Some(input) &&
    native_model_http_policy_integer(fields, "producer_stage", 0L, 2147483647L)
    is Some(stage) &&
    native_model_http_policy_integer(fields, "producer_step", 0L, 2147483647L)
    is Some(step) &&
    native_model_output_policy_cid(fields, "producer_task_cid") is Some(task) &&
    native_model_output_policy_cid(fields, "producer_binding_cid")
    is Some(binding) &&
    native_model_output_policy_cid(fields, "producer_profile_cid")
    is Some(profile) &&
    native_model_output_policy_cid(fields, "producer_schema_cid")
    is Some(schema) &&
    native_model_output_policy_cid(fields, "receiving_binding_cid")
    is Some(receiving_binding) else {
    return None
  }
  let classification : @environment.DataClassification = match
    native_model_http_policy_text(fields, "classification", 16) {
    Some("public") => Public
    Some("internal") => Internal
    Some("confidential") => Confidential
    Some("restricted") => Restricted
    _ => return None
  }
  Some({
    input: input.to_int(),
    stage: stage.to_int(),
    step: step.to_int(),
    task,
    binding,
    profile,
    schema,
    receiving_binding,
    classification,
  })
}

///|
fn read_native_model_output_policy(
  cursor : @decode.Cursor,
  max_declarations : Int32,
  fund~ : (Int32) -> Bool = _ => true,
) -> NativeModelOutputPolicy? {
  guard @decode.closed_object(cursor, [
      "inputs", "receiving_profile_cid", "receiving_task_cid", "version",
    ])
    is Ok(fields) &&
    native_model_http_policy_text(fields, "version", 64) ==
    Some("actql-local-model-output-policy/0.1") else {
    return None
  }
  read_native_model_output_policy_inputs(fields, max_declarations, fund)
}

///|
fn read_native_model_output_policy_inputs(
  fields : @decode.ObjectView,
  max_declarations : Int32,
  fund : (Int32) -> Bool,
) -> NativeModelOutputPolicy? {
  guard native_model_output_policy_cid(fields, "receiving_task_cid")
    is Some(receiving_task) &&
    native_model_output_policy_cid(fields, "receiving_profile_cid")
    is Some(receiving_profile) &&
    @decode.lookup(fields, "inputs") is Some(inputs) &&
    @decode.array_length(inputs) is Some(count) &&
    count > 0 &&
    count <= max_declarations &&
    fund(count) else {
    return None
  }
  let declarations = Array(capacity=count)
  let mut previous = (-1, -1, -1)
  for index in 0..<count {
    guard @decode.element_at(inputs, index).bind(
        native_model_output_declaration,
      )
      is Some(declaration) else {
      return None
    }
    let current = (declaration.input, declaration.stage, declaration.step)
    if current <= previous {
      return None
    }
    previous = current
    declarations.push(declaration)
  }
  Some({ receiving_task, receiving_profile, declarations, })
}

///|
/// The old form has an implicit receiving occurrence and must match at most
/// once. Explicit receivers are indexed by checked stage and step, so the
/// same Task and profile may be reused at different occurrences.
priv enum NativeMockOutputPolicy {
  Single(NativeModelOutputPolicy)
  ByOccurrence(Map[(Int32, Int32), NativeModelOutputPolicy])
}

///|
fn read_native_mock_output_policy(
  cursor : @decode.Cursor,
  max_declarations : Int32,
  fund : (@execution.PreparationRepresentationUnits) -> Bool,
) -> NativeMockOutputPolicy? {
  let fund_inputs = count => {
    fund(native_model_output_policy_construction(count))
  }
  guard @decode.closed_object(cursor, ["receivers", "version"]) is Ok(fields) else {
    return read_native_model_output_policy(
      cursor,
      max_declarations,
      fund=fund_inputs,
    ).map(policy => NativeMockOutputPolicy::Single(policy))
  }
  guard native_model_http_policy_text(fields, "version", 64) ==
    Some("actql-local-model-output-policy/0.1") &&
    @decode.lookup(fields, "receivers") is Some(receivers) &&
    @decode.array_length(receivers) is Some(count) &&
    count > 0 &&
    count <= max_declarations else {
    return None
  }
  // Each receiver reserves its table entry, coordinate and temporary selected
  // Work reference before constructing the table. Inputs use the original
  // representation quote and a single aggregate limit for this document.
  let extent = count.to_int64()
  guard @shape.collection_construction_extent({
      records: 2L + 3L * extent,
      record_references: 4L + 4L * extent,
      record_words: 2L + 2L * extent,
      reference_arrays: 1L,
      reference_items: extent,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 1L,
      map_entries: extent,
    })
    is Some(table) &&
    fund({
      record_headers: table.record_headers,
      reference_slots: table.reference_slots,
      scalar_words: table.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }) else {
    return None
  }
  let policies = Map([], capacity=count)
  let mut remaining = max_declarations
  for index in 0..<count {
    guard @decode.element_at(receivers, index) is Some(receiver) &&
      @decode.closed_object(receiver, [
        "inputs", "receiving_profile_cid", "receiving_stage", "receiving_step", "receiving_task_cid",
      ])
      is Ok(receiver) &&
      native_model_http_policy_integer(
        receiver, "receiving_stage", 0L, 2147483647L,
      )
      is Some(stage) &&
      native_model_http_policy_integer(
        receiver, "receiving_step", 0L, 2147483647L,
      )
      is Some(step) else {
      return None
    }
    let coordinate = (stage.to_int(), step.to_int())
    guard !policies.contains(coordinate) &&
      read_native_model_output_policy_inputs(receiver, remaining, fund_inputs)
      is Some(policy) else {
      return None
    }
    remaining -= policy.declarations.length()
    policies[coordinate] = policy
  }
  Some(ByOccurrence(policies))
}

///|
/// Bind the same declaration against the checked receiving inventory and its
/// original provider evidence. A declaration may only strengthen the class.
fn NativeModelOutputPolicy::matches_receiving(
  self : Self,
  pending : @host.ClientInferPendingEgress,
  task : String,
  profile : String,
  binding : String,
) -> Bool {
  self.receiving_task == task &&
  self.receiving_profile == profile &&
  self.declarations.length() ==
  @host.client_infer_pending_egress_dependency_count(pending) &&
  self.declarations.all(declaration => {
    declaration.receiving_binding == binding &&
    @host.client_infer_pending_egress_accepts_classification(
      pending,
      declaration.classification,
    )
  })
}

///|
fn NativeModelPendingEgress::matches_original_producers(
  self : Self,
  receiving : @host.ClientInferPlanGraph,
  receiving_index : Int32,
  count : Int32,
  plan : (Int32) -> @host.ClientInferPlanGraph,
  matches_declaration : (Int32, NativeModelOutputDeclaration) -> Bool,
) -> Bool {
  for declaration in self.policy.declarations {
    let mut matched = false
    for index in 0..<count {
      let producer = plan(index)
      let (_, stage, step) = @host.client_infer_occurrence_coordinates(
        producer.occurrence,
      )
      if (stage, step) != (declaration.stage, declaration.step) {
        continue
      }
      if matched ||
        index >= receiving_index ||
        !@host.client_infer_pending_egress_dependency_matches(
          self.selection,
          receiving,
          declaration.input,
          producer,
        ) ||
        !matches_declaration(index, declaration) {
        return false
      }
      matched = true
    }
    if !matched {
      return false
    }
  }
  true
}

///|
fn NativeClientMockModelWork::mock_output_declaration_matches(
  self : Self,
  declaration : NativeModelOutputDeclaration,
  fund~ : (String) -> Bool = _ => true,
) -> Bool {
  self.mock_provider_output_identity(fund~)
  is Ok((task, binding, profile, schema)) &&
  (task, binding, profile, schema) ==
  (
    declaration.task,
    declaration.binding,
    declaration.profile,
    declaration.schema,
  )
}

///|
fn native_model_output_policy_construction(
  count : Int32,
) -> @execution.PreparationRepresentationUnits {
  let count = count.to_int64()
  {
    record_headers: 5L + count,
    reference_slots: 11L + 7L * count,
    scalar_words: 1L + 4L * count,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
/// The Work may retain its existing Binding before scope admission. The
/// policy read funds that overlap on the same original Read.
fn native_mock_policy_binding_retained(
  provider : String,
) -> @execution.PreparationRepresentationUnits? {
  guard @host.measure_client_model_provider_binding_construction(provider)
    is Some((bytes, nodes, depth)) &&
    @canonical.source_conversion_construction_extent(
      nodes, nodes, nodes, nodes, depth, bytes,
    )
    is Some(binding) else {
    return None
  }
  Some({
    record_headers: binding.retained.record_headers + 4L,
    reference_slots: binding.retained.reference_slots + 5L,
    scalar_words: binding.retained.scalar_words + 3L,
    owned_utf16_units: binding.retained_utf16_units + bytes.to_int64() + 71L,
    owned_wire_bytes: 0L,
  })
}

///|
fn native_model_output_policy_cursor(
  body : Bytes,
  limits : @environment.Limits,
) -> @decode.Cursor? {
  @source.parse_json_bytes_preserving(body, {
    max_input_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
  })
  .to_option()
  .bind(source => {
    @decode.admit(source, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    }).to_option()
  })
}

///|
/// Validate the selected closed declaration before staging an adoption.
pub fn native_model_output_policy_valid(
  body : Bytes,
  limits : @environment.Limits,
) -> Bool {
  native_model_output_policy_cursor(body, limits).bind(cursor => {
    read_native_mock_output_policy(cursor, limits.max_members, _ => true)
  })
  is Some(_)
}

///|
/// Select the installed policy once on the original Effect Read. Project
/// locators are first-adoption input and never renew this selection.
fn NativeLocalJournalCapture::select_mock_model_output_policy_in_original_read(
  self : Self,
  models : Array[NativeClientMockModelWork],
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.retained_operator_settings() is Some((selected, _, _)) &&
    selected.upstream_model_outputs is Some(name) &&
    models.all(work => work.provider_role is Mock(_)) else {
    return Ok(())
  }
  let settings = self.session.settings
  guard settings.files.iter().find_first(file => file.name == name)
    is Some(original) &&
    !original.unavailable else {
    return Err(Original(CustodyLost))
  }
  self
  .with_current_adoption_material_in_original_read((_, _, operations) => {
    let limits = @host.client_local_model_task_limits().bodies
    guard native_model_http_profile_construction(original.body, limits)
      is Some((retained, working)) else {
      return Err(ConfigurationLimit)
    }
    fund_native_model_http_configuration(operations, retained, working).bind(_ => {
      guard native_model_output_policy_cursor(original.body, limits)
        is Some(cursor) else {
        return Err(CustodyLost)
      }
      let mut funding_issue = None
      let fund = units => {
        match fund_native_model_http_configuration(operations, units, units) {
          Ok(_) => true
          Err(issue) => {
            funding_issue = Some(issue)
            false
          }
        }
      }
      guard read_native_mock_output_policy(cursor, limits.max_members, fund)
        is Some(policy) else {
        return Err(funding_issue.unwrap_or(CustodyLost))
      }
      let fund_binding = provider => {
        guard native_mock_policy_binding_retained(provider) is Some(units) else {
          funding_issue = Some(ConfigurationLimit)
          return false
        }
        fund(units)
      }
      let selected : Array[
        (NativeClientMockModelWork, NativeModelPendingEgress),
      ] = Array(
        capacity=match policy {
          Single(_) => 1
          ByOccurrence(policies) => policies.length()
        },
      )
      for index, receiver in models {
        guard physical_equal(receiver.capture, self) &&
          receiver.provider_role is Mock(profile) &&
          receiver.mock_output_policy is None &&
          !receiver.open_attempted else {
          return Err(CustodyLost)
        }
        let execution = @host.client_infer_plan_graph_execution_contract(
          receiver.graph,
        )
        let task = @environment.model_execution_task(execution)
        let task_cid = @environment.model_task_identity(task).2
        let (_, stage, step) = @host.client_infer_occurrence_coordinates(
          receiver.graph.occurrence,
        )
        let receiving = match policy {
          Single(declared) if task_cid == declared.receiving_task => declared
          Single(_) => continue
          ByOccurrence(policies) =>
            match policies.get((stage, step)) {
              Some(declared) if declared.receiving_task == task_cid => declared
              _ => continue
            }
        }
        let region = @environment.model_task_region_at(task, 0).unwrap_or("")
        let pending = match
          @host.prepare_client_infer_occurrence_egress(
            receiver.graph.occurrence,
            execution,
            () => {
              if receiver.closing {
                None
              } else {
                @mock_model.observe_model_egress(profile, region)
              }
            },
          ) {
          Ok(@host.EgressAdmitted(_)) => continue
          Ok(@host.EgressPending(pending)) => pending
          Err(_) => return Err(CustodyLost)
        }
        guard receiver.mock_provider_output_identity(fund=fund_binding)
          is Ok((task_cid, binding, profile_cid, _)) &&
          receiving.matches_receiving(pending, task_cid, profile_cid, binding) else {
          return Err(funding_issue.unwrap_or(CustodyLost))
        }
        if policy is Single(_) && !selected.is_empty() {
          return Err(CustodyLost)
        }
        let original : NativeModelPendingEgress = {
          selection: pending,
          settings,
          original,
          policy: receiving,
        }
        guard original.matches_original_producers(
          receiver.graph,
          index,
          models.length(),
          producer => models[producer].graph,
          (producer, declaration) => {
            models[producer].mock_output_declaration_matches(
              declaration,
              fund=fund_binding,
            )
          },
        ) else {
          return Err(funding_issue.unwrap_or(CustodyLost))
        }
        selected.push((receiver, original))
      }
      // The same Project may contain other Programs. A policy for a Task not
      // selected by this Program cannot admit a different receiving Work.
      Ok(selected)
    })
  })
  .map_err(issue => NativeClientMockModelIssue::Original(issue))
  .map(selection => {
    for (work, pending) in selection {
      work.mock_output_policy = Some(pending)
    }
  })
}
