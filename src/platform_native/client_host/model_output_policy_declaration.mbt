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
/// Admit only the existing closed wire. The caller funds the selected array
/// against its known receiving inventory (or the bounded adoption document).
fn read_native_model_output_policy(
  cursor : @decode.Cursor,
  max_declarations : Int32,
  fund~ : (Int32) -> Bool = _ => true,
) -> NativeModelOutputPolicy? {
  guard @decode.closed_object(cursor, [
      "inputs", "receiving_profile_cid", "receiving_task_cid", "version",
    ])
    is Ok(fields) &&
    native_model_output_policy_cid(fields, "receiving_task_cid")
    is Some(receiving_task) &&
    native_model_output_policy_cid(fields, "receiving_profile_cid")
    is Some(receiving_profile) &&
    native_model_http_policy_text(fields, "version", 64) ==
    Some("actql-local-model-output-policy/0.1") &&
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
  @host.client_infer_pending_egress_result_count(pending) &&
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
        !@host.client_infer_pending_egress_result_matches(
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
  profile : @environment.ModelMockProfile,
  declaration : NativeModelOutputDeclaration,
) -> Bool {
  self.mock_provider_output_identity(profile)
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
    read_native_model_output_policy(cursor, limits.max_members)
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
      guard read_native_model_output_policy(cursor, limits.max_members, fund=count => {
          let units = native_model_output_policy_construction(count)
          match fund_native_model_http_configuration(operations, units, units) {
            Ok(_) => true
            Err(issue) => {
              funding_issue = Some(issue)
              false
            }
          }
        })
        is Some(policy) else {
        return Err(funding_issue.unwrap_or(CustodyLost))
      }
      let mut selected = None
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
        if @environment.model_task_identity(task).2 != policy.receiving_task {
          continue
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
        guard receiver.mock_provider_output_identity(profile)
          is Ok((task_cid, binding, profile_cid, _)) &&
          policy.matches_receiving(pending, task_cid, profile_cid, binding) &&
          selected is None else {
          return Err(CustodyLost)
        }
        let original : NativeModelPendingEgress = {
          selection: pending,
          settings,
          original,
          policy,
        }
        guard original.matches_original_producers(
          receiver.graph,
          index,
          models.length(),
          producer => models[producer].graph,
          (producer, declaration) => {
            let work = models[producer]
            work.provider_role is Mock(upstream) &&
            work.mock_output_declaration_matches(upstream, declaration)
          },
        ) else {
          return Err(CustodyLost)
        }
        selected = Some((receiver, original))
      }
      // The same Project may contain other Programs. A policy for a Task not
      // selected by this Program cannot admit a different receiving Work.
      Ok(selected)
    })
  })
  .map_err(issue => NativeClientMockModelIssue::Original(issue))
  .map(selection => {
    if selection is Some((work, pending)) {
      work.mock_output_policy = Some(pending)
    }
  })
}
