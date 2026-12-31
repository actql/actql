///|
/// Bounds for admitting one run materials body. Every body is checked by its
/// existing owner with these limits; nothing is read in full before it is
/// bounded.
pub(all) struct ClientRunMaterialsLimits[Sequence] {
  preparation : ClientProgramPreparationLimits
  sequence : Sequence
  max_sequence_steps : Int32
  max_sequence_work : Int32
  max_evidence_bytes : Int32
  max_evidence_nodes : Int32
  max_evidence_depth : Int32
}

///|
pub type ClientValuesRunMaterialsLimits = ClientRunMaterialsLimits[
  @lower.SequenceLimits,
]

///|
pub(all) enum ClientEffectMaterialSequence {
  /// The caller supplies this bound for its installed consumer.
  Explicit(@lower.SequenceLimits)
  /// Select the Local compiler's original shape from the checked Program.
  CheckedValues
}

///|
pub type ClientEffectRunMaterialsLimits = ClientRunMaterialsLimits[
  ClientEffectMaterialSequence,
]

///|
pub fn[S, T] ClientRunMaterialsLimits::with_sequence(
  self : ClientRunMaterialsLimits[S],
  sequence : T,
) -> ClientRunMaterialsLimits[T] {
  {
    preparation: self.preparation,
    sequence,
    max_sequence_steps: self.max_sequence_steps,
    max_sequence_work: self.max_sequence_work,
    max_evidence_bytes: self.max_evidence_bytes,
    max_evidence_nodes: self.max_evidence_nodes,
    max_evidence_depth: self.max_evidence_depth,
  }
}

///|
pub fn explicit_client_effect_material_limits(
  limits : ClientValuesRunMaterialsLimits,
) -> ClientEffectRunMaterialsLimits {
  limits.with_sequence(Explicit(limits.sequence))
}

///|
pub(all) enum ClientValuesRunMaterialsIssue {
  /// Not an `actql-remote-run-materials/0.1` object of the exact fields.
  MaterialsMalformed
  /// The check environment is not admitted with this Site's profiles.
  MaterialsEnvironment
  MaterialsParameters
  MaterialsProgram(ClientProgramPreparationIssue)
  /// A prepared invocation or Run authorization body is not that evidence.
  MaterialsEvidence(String)
  MaterialsAdmission(@publication.RunPublicationAdmissionIssue)
  MaterialsDefinition(@publication.RunPublicationAdmissionIssue)
  /// The rebuilt Run is not the Run the dispatch names.
  MaterialsRunMismatch
  /// The same Local preparation refused the next codec constructor.
  MaterialsConstructionRefused(String)
  /// A funded original projection failed at this exact encoding boundary.
  MaterialsEncoding(String, @encode.EncodeFailure)
  MaterialsNormalization(ClientLocalNormalizationIssue)
}

///|
let client_run_materials_fields : Array[String] = [
  "check_environment", "check_environment_cid", "client_request_identity", "created_at",
  "effect_target_selections_json", "infer_execution_contract_cid", "infer_execution_contract_json",
  "infer_execution_contracts_json", "infer_native_read_profile_json", "normalization_journal_json",
  "parameters", "prepared_invocation", "program", "program_format", "run_authorization",
  "run_id", "scope_id", "source_free_result_policy_cid", "source_free_result_policy_json",
  "valid_until", "version",
]

///|
fn decode_client_run_materials_parameters(
  parameters_wire : String?,
  before_body~ : ((String, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[@decode.Cursor?, ClientValuesRunMaterialsIssue] {
  match parameters_wire {
    None => Ok(None)
    Some(body) => {
      let parameter_bytes = match
        @scalar.admit_utf8_length(body, @remote.REMOTE_RUN_MATERIALS_MAX_BYTES) {
        Ok(bytes) => bytes
        Err(_) => return Err(MaterialsParameters)
      }
      // All material readers use the admitted UTF-8 extent. Every node
      // consumes at least one input byte, and the original depth still applies.
      let parameter_nodes = Int32::max(1, parameter_bytes)
      if before_body is Some(fund) &&
        !fund("parameters_read", parameter_bytes, parameter_nodes, 64) {
        return Err(MaterialsConstructionRefused("parameters_read"))
      }
      let node = match
        @source.parse_json_bytes(
          @utf8.encode(body),
          {
            max_input_bytes: parameter_bytes,
            max_nodes: parameter_nodes,
            max_depth: 64,
          },
          source_path="Run Materials Parameters",
        ) {
        Ok(value) => value
        Err(_) => return Err(MaterialsParameters)
      }
      match
        @decode.admit(node, {
          max_nodes: parameter_nodes,
          max_depth: 64,
          max_string_bytes: parameter_bytes,
          max_total_string_bytes: parameter_bytes,
        }) {
        Ok(value) => Ok(Some(value))
        Err(_) => return Err(MaterialsParameters)
      }
    }
  }
}

///|
// Both direct issuers authenticate the wire under the existing material
// envelope ceiling and use the same Check Environment decoder as restoration.
fn client_run_materials_environment_wire_matches(
  wire : String,
  cid : String,
) -> Bool {
  @scalar.admit_utf8_length(wire, @remote.REMOTE_RUN_MATERIALS_MAX_BYTES)
  is Ok(_) &&
  admit_client_check_environment_wire(wire, cid) is Some(_)
}

///|
// Both compilation owners project the same bounded original Run body.
fn issue_client_run_materials_input(
  prepared : PreparedClientProgram,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  environment : @checked.CheckEnvironment,
  environment_wire : String,
  program : String,
  parameters_wire : String?,
  infer_input~ : (String, String)? = None,
  infer_inputs_wire~ : String? = None,
  source_free_policy_input~ : (String, String)?,
) -> Result[String, ClientValuesRunMaterialsIssue] {
  let environment_cid = @checked.checking_environment_cid(environment)
  guard environment_cid == prepared_client_check_environment_cid(prepared) &&
    client_run_materials_environment_wire_matches(
      environment_wire, environment_cid,
    ) else {
    return Err(MaterialsEnvironment)
  }
  let parameters = match
    decode_client_run_materials_parameters(parameters_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let checked_input = match
    prepare_effect_free_client_program(
      program,
      Json,
      environment,
      parameters,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(MaterialsProgram(issue))
  }
  guard prepared_client_identity(checked_input) ==
    prepared_client_identity(prepared) else {
    return Err(MaterialsRunMismatch)
  }
  let normalization_wire = match
    client_run_materials_normalization_wire(prepared) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  encode_client_run_materials_body(
    admission,
    definition,
    environment_cid,
    environment_wire,
    program,
    parameters_wire,
    normalization_wire~,
    infer_input~,
    infer_inputs_wire~,
    source_free_policy_input~,
  )
}

///|
// Shared encoding only. Callers must first bind their checked compilation,
// admission and original Run, and recheck the retained Program and values.
fn encode_client_run_materials_body(
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  environment_cid : String,
  environment_wire : String,
  program : String,
  parameters_wire : String?,
  request_wire~ : String? = None,
  normalization_wire~ : String? = None,
  target_selections_wire~ : String? = None,
  infer_input~ : (String, String)? = None,
  infer_inputs_wire~ : String? = None,
  infer_native_read_profile~ : String? = None,
  source_free_policy_input~ : (String, String)?,
  compare_to~ : String? = None,
  before_body~ : ((String, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[String, ClientValuesRunMaterialsIssue] {
  if (infer_input is Some(_) && infer_inputs_wire is Some(_)) ||
    (infer_native_read_profile is Some(_) && infer_input is None) {
    return Err(MaterialsMalformed)
  }
  // This is a read-only projection of an already admitted definition. It does
  // not reissue it (nor extend its original lifetime). A selected Local owner
  // also pays for this unchanged parser before its allocation.
  let definition_wire = @publication.publication_contract_json(definition)
  if !client_effect_material_read_funded(
      "run_definition_read", definition_wire, 10000, 100, before_body,
    ) {
    return Err(MaterialsConstructionRefused("run_definition_read"))
  }
  let parsed = match
    @source.parse_json_bytes(
      @utf8.encode(definition_wire),
      { max_input_bytes: 100000, max_nodes: 10000, max_depth: 100, },
      source_path="Owned Run Definition",
    ) {
    Ok(value) => value
    Err(_) => return Err(MaterialsMalformed)
  }
  let root = match
    @decode.admit(parsed, {
      max_nodes: 10000,
      max_depth: 100,
      max_string_bytes: 100000,
      max_total_string_bytes: 100000,
    }) {
    Ok(value) => value
    Err(_) => return Err(MaterialsMalformed)
  }
  let object = match @decode.open_object(root) {
    Ok(value) => value
    Err(_) => return Err(MaterialsMalformed)
  }
  let text = fn(name : String) -> String? {
    match @decode.lookup(object, name) {
      Some(cursor) => @decode.text(cursor).to_option()
      None => None
    }
  }
  let fields : Array[(String, String?)] = [
    ("check_environment", Some(environment_wire)),
    ("check_environment_cid", Some(environment_cid)),
    ("created_at", text("created_at")),
    ("parameters", parameters_wire),
    (
      "prepared_invocation",
      Some(
        @publication.run_evidence_value_json(
          @publication.run_publication_prepared(admission),
        ),
      ),
    ),
    ("program", Some(program)),
    ("program_format", Some("json")),
    (
      "run_authorization",
      Some(
        @publication.run_evidence_value_json(
          @publication.run_publication_authorization(admission),
        ),
      ),
    ),
    ("run_id", text("run_id")),
    ("scope_id", text("scope_id")),
    ("valid_until", text("valid_until")),
    ("version", Some("actql-remote-run-materials/0.1")),
  ]
  let max_bytes = match (compare_to, before_body) {
    (Some(original), _) =>
      match @scalar.admit_utf8_length(original, 2147483646) {
        Ok(bytes) => bytes
        Err(_) => return Err(MaterialsMalformed)
      }
    (None, None) => @remote.REMOTE_RUN_MATERIALS_MAX_BYTES
    (None, Some(fund)) => {
      let extra = [
        request_wire, normalization_wire, target_selections_wire, infer_inputs_wire,
        infer_native_read_profile,
      ]
      let mut units = 0L
      for name in client_run_materials_fields {
        units += name.length().to_int64() + 2L
      }
      for (_, value) in fields {
        if value is Some(value) {
          units += value.length().to_int64()
        }
      }
      for value in extra {
        if value is Some(value) {
          units += value.length().to_int64()
        }
      }
      for value in [infer_input, source_free_policy_input] {
        if value is Some((cid, wire)) {
          units += cid.length().to_int64() + wire.length().to_int64()
        }
      }
      guard @execution.checked_preparation_add_product(2L, units, 6L)
        is Some(bound) &&
        bound < 2147483647L else {
        return Err(MaterialsConstructionRefused("run_materials"))
      }
      if !fund("run_materials", bound.to_int(), 32, 2) {
        return Err(MaterialsConstructionRefused("run_materials"))
      }
      bound.to_int()
    }
  }
  try {
    let writer = match compare_to {
      None => @encode.writer(max_bytes, 32, 2)
      Some(original) => @encode.comparing_writer(original, max_bytes, 32, 2)
    }
    @encode.begin_object(writer)
    for field in fields {
      if field.0 == "created_at" && request_wire is Some(wire) {
        @encode.key(writer, "client_request_identity")
        @encode.string_value(writer, wire)
      }
      if field.0 == "parameters" && target_selections_wire is Some(wire) {
        @encode.key(writer, "effect_target_selections_json")
        @encode.string_value(writer, wire)
      }
      if field.0 == "parameters" && infer_input is Some((cid, wire)) {
        @encode.key(writer, "infer_execution_contract_cid")
        @encode.string_value(writer, cid)
        @encode.key(writer, "infer_execution_contract_json")
        @encode.string_value(writer, wire)
      }
      if field.0 == "parameters" && infer_inputs_wire is Some(wire) {
        @encode.key(writer, "infer_execution_contracts_json")
        @encode.string_value(writer, wire)
      }
      if field.0 == "parameters" && infer_native_read_profile is Some(wire) {
        @encode.key(writer, "infer_native_read_profile_json")
        @encode.string_value(writer, wire)
      }
      if field.0 == "parameters" && normalization_wire is Some(wire) {
        @encode.key(writer, "normalization_journal_json")
        @encode.string_value(writer, wire)
      }
      if field.0 == "valid_until" &&
        source_free_policy_input is Some((cid, wire)) {
        @encode.key(writer, "source_free_result_policy_cid")
        @encode.string_value(writer, cid)
        @encode.key(writer, "source_free_result_policy_json")
        @encode.string_value(writer, wire)
      }
      @encode.key(writer, field.0)
      match field.1 {
        Some(value) => @encode.string_value(writer, value)
        None =>
          if field.0 == "parameters" {
            @encode.null_value(writer)
          } else {
            return Err(MaterialsMalformed)
          }
      }
    }
    @encode.end_object(writer)
    match compare_to {
      None => Ok(@encode.finish(writer))
      Some(original) =>
        Ok(
          if @encode.finish_comparison_usage(writer).0 {
            original
          } else {
            ""
          },
        )
    }
  } catch {
    @encode.OutputLimit if compare_to is Some(_) => Ok("")
    issue =>
      Err(
        match before_body {
          None => MaterialsMalformed
          Some(_) => MaterialsEncoding("run_materials", issue)
        },
      )
  }
}

///|
// Bounded retained inputs for both compilation owners.
priv struct ClientRunMaterialsInput {
  prepared : PreparedClientProgram
  materials_wire : String
  program : String
  environment_wire : String
  parameters_wire : String?
  infer_input : (String, String)?
  infer_native_read_profile : String?
  infer_inputs_wire : String?
  source_free_policy : @publication.CapturedEffectDependencyBody?
  prepared_wire : String
  authorization_wire : String
  scope_id : String
  run_id : String
  created_at : String
  valid_until : String
}

///|
priv struct ClientRunMaterialsEnvelope {
  object : @decode.ObjectView
  program : String
  environment_wire : String
  environment_cid : String
  prepared_wire : String
  authorization_wire : String
  scope_id : String
  run_id : String
  created_at : String
  valid_until : String
  parameters_wire : String?
}

///|
// The existing material envelope loan also exposes the original Run binding
// to Saved. Parsing the envelope does not rebuild the checked Program.
fn read_client_run_materials_envelope(
  materials : String,
  before_body : ((String, Int32, Int32, Int32) -> Bool)?,
) -> Result[ClientRunMaterialsEnvelope, ClientValuesRunMaterialsIssue] {
  let max_bytes = match before_body {
    None => @remote.REMOTE_RUN_MATERIALS_MAX_BYTES
    Some(fund) => {
      let bytes = match @scalar.admit_utf8_length(materials, 2147483646) {
        Ok(bytes) => bytes
        Err(_) => return Err(MaterialsMalformed)
      }
      if !fund("run_materials_read", bytes, 32, 2) {
        return Err(MaterialsConstructionRefused("run_materials_read"))
      }
      bytes
    }
  }
  let parsed = match
    @source.parse_json_bytes(
      @utf8.encode(materials),
      { max_input_bytes: max_bytes, max_nodes: 32, max_depth: 2, },
      source_path="Run Materials",
    ) {
    Ok(value) => value
    Err(_) => return Err(MaterialsMalformed)
  }
  let root = match
    @decode.admit(parsed, {
      max_nodes: 32,
      max_depth: 2,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(MaterialsMalformed)
  }
  let object = match @decode.closed_object(root, client_run_materials_fields) {
    Ok(value) => value
    Err(_) => return Err(MaterialsMalformed)
  }
  let text = fn(name : String) -> String? {
    match @decode.lookup(object, name) {
      Some(cursor) => @decode.text(cursor).to_option()
      None => None
    }
  }
  guard text("version") == Some("actql-remote-run-materials/0.1") &&
    text("program_format") == Some("json") &&
    text("program") is Some(program) &&
    text("check_environment") is Some(environment_wire) &&
    text("check_environment_cid") is Some(environment_cid) &&
    text("prepared_invocation") is Some(prepared_wire) &&
    text("run_authorization") is Some(authorization_wire) &&
    text("scope_id") is Some(scope_id) &&
    text("run_id") is Some(run_id) &&
    text("created_at") is Some(created_at) &&
    text("valid_until") is Some(valid_until) &&
    @decode.lookup(object, "parameters") is Some(parameters_cursor) else {
    return Err(MaterialsMalformed)
  }
  let parameters_wire = if @decode.is_null(parameters_cursor) {
    None
  } else {
    match @decode.text(parameters_cursor) {
      Ok(body) => Some(body)
      Err(_) => return Err(MaterialsMalformed)
    }
  }
  Ok({
    object,
    program,
    environment_wire,
    environment_cid,
    prepared_wire,
    authorization_wire,
    scope_id,
    run_id,
    created_at,
    valid_until,
    parameters_wire,
  })
}

///|
let client_run_materials_json_children : Array[String] = [
  "program", "check_environment", "parameters", "prepared_invocation", "run_authorization",
  "client_request_identity", "normalization_journal_json", "effect_target_selections_json",
  "infer_execution_contract_json", "infer_execution_contracts_json", "infer_native_read_profile_json",
  "source_free_result_policy_json",
]

///|
/// Lend only the original codec's decoded JSON-valued fields. The sizing
/// caller funds and returns this outer envelope before actual restoration.
/// A malformed envelope cannot reach an inner decoder and is still rejected
/// by that same envelope reader on the normal admission path.
pub fn[E] visit_client_run_materials_json_children(
  wire : String,
  bytes : Int32,
  refused_extent : E,
  visit : (String, String) -> Result[Unit, E],
) -> Result[Unit, E] {
  // The same limit bounds the saved chunk total before custody and this
  // decoder. A larger wire cannot bypass measuring its embedded payloads.
  guard bytes > 0 && bytes <= @remote.REMOTE_RUN_MATERIALS_MAX_BYTES else {
    return Err(refused_extent)
  }
  guard read_client_run_materials_envelope(wire, None) is Ok(envelope) else {
    return Ok(())
  }
  for field in client_run_materials_json_children {
    if @decode.lookup(envelope.object, field) is Some(value) &&
      @decode.text(value) is Ok(body) {
      match visit(field, body) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
    }
  }
  Ok(())
}

///|
fn read_client_run_materials_infer_originals(
  object : @decode.ObjectView,
) -> Result[((String, String)?, String?), ClientValuesRunMaterialsIssue] {
  read_client_effect_original_infer_input(
    @decode.lookup(object, "infer_execution_contract_cid"),
    @decode.lookup(object, "infer_execution_contract_json"),
  ).bind(input => {
    match @decode.lookup(object, "infer_execution_contracts_json") {
      None => Ok((input, None))
      Some(cursor) if input is None =>
        @decode.text(cursor)
        .map(wire => (None, Some(wire)))
        .map_err(_ => MaterialsMalformed)
      _ => Err(MaterialsMalformed)
    }
  })
}

///|
// Parsing/checking is shared; no caller-supplied compilation or authority is
// accepted from the materials.
fn read_client_run_materials_body(
  materials : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  graph~ : Bool,
  numeric_profile_cid~ : String? = None,
  before_body~ : ((String, Int32, Int32, Int32) -> Bool)? = None,
  before_typed_environment~ : ((@execution.PreparationRepresentationUnits) -> Bool)? = None,
  original_environment~ : @checked.CheckEnvironment? = None,
) -> Result[ClientRunMaterialsBody, ClientValuesRunMaterialsIssue] {
  let {
    object,
    program,
    environment_wire,
    environment_cid,
    prepared_wire,
    authorization_wire,
    scope_id,
    run_id,
    created_at,
    valid_until,
    parameters_wire,
  } = match read_client_run_materials_envelope(materials, before_body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let parameters = match
    decode_client_run_materials_parameters(parameters_wire, before_body~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let environment = match original_environment {
    Some(original) => {
      guard before_body is Some(fund) &&
        environment_cid == @checked.checking_environment_cid(original) else {
        return Err(MaterialsEnvironment)
      }
      let wire = @checked.checking_environment_wire(original)
      let (bytes, nodes, depth) = @environment.emission_geometry(wire)
      if !fund("environment", bytes, nodes, depth) {
        return Err(MaterialsConstructionRefused("environment"))
      }
      if !client_effect_environment_matches(wire, environment_wire) {
        return Err(MaterialsEnvironment)
      }
      original
    }
    None => {
      if before_body is Some(fund) {
        let bytes = match
          @scalar.admit_utf8_length(environment_wire, 2147483646) {
          Ok(value) => value
          Err(_) => return Err(MaterialsEnvironment)
        }
        // Match the intrinsic bounds of admit_client_check_environment_wire;
        // retain the outer tree and any earlier parameter tree in the SAME owner.
        if !fund("environment_read", bytes, Int32::max(1, bytes), 64) {
          return Err(MaterialsConstructionRefused("environment_read"))
        }
      }
      let mut capacity_refused = false
      let before_typed = before_typed_environment.map(fund => {
        inventory => {
          let accepted = fund(inventory)
          capacity_refused = !accepted
          accepted
        }
      })
      match
        admit_client_check_environment(
          environment_wire,
          environment_cid,
          expressions,
          operations,
          graph~,
          numeric_profile_cid~,
          before_typed~,
        ) {
        Some(environment) => environment
        None if capacity_refused =>
          return Err(MaterialsConstructionRefused("typed_environment"))
        None => return Err(MaterialsEnvironment)
      }
    }
  }
  let request_wire = match @decode.lookup(object, "client_request_identity") {
    None => None
    Some(cursor) =>
      match @decode.text(cursor) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(MaterialsMalformed)
      }
  }
  let normalization_wire = match
    @decode.lookup(object, "normalization_journal_json") {
    None => None
    Some(cursor) =>
      match @decode.text(cursor) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(MaterialsMalformed)
      }
  }
  let target_selections_wire = match
    @decode.lookup(object, "effect_target_selections_json") {
    None => None
    Some(cursor) =>
      match @decode.text(cursor) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(MaterialsMalformed)
      }
  }
  let (infer_input, infer_inputs_wire) = match
    read_client_run_materials_infer_originals(object) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let infer_native_read_profile = match
    read_client_model_original_native_read_profile(
      @decode.lookup(object, "infer_native_read_profile_json"),
      infer_input,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let source_free_policy_input = match
    read_original_source_free_content_policy_input(
      @decode.lookup(object, "source_free_result_policy_cid"),
      @decode.lookup(object, "source_free_result_policy_json"),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    infer_input,
    infer_native_read_profile,
    infer_inputs_wire,
    source_free_policy_input,
    target_selections_wire,
    normalization_wire,
    request_wire,
    environment_wire,
    parameters_wire,
    program,
    environment,
    parameters,
    prepared_wire,
    authorization_wire,
    scope_id,
    run_id,
    created_at,
    valid_until,
  })
}

///|
priv struct ClientRunMaterialsBody {
  infer_native_read_profile : String?
  infer_input : (String, String)?
  infer_inputs_wire : String?
  source_free_policy_input : (String, String)?
  target_selections_wire : String?
  normalization_wire : String?
  request_wire : String?
  environment_wire : String
  parameters_wire : String?
  program : String
  environment : @checked.CheckEnvironment
  parameters : @decode.Cursor?
  prepared_wire : String
  authorization_wire : String
  scope_id : String
  run_id : String
  created_at : String
  valid_until : String
}

///|
fn read_client_run_materials_input(
  materials : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  limits : ClientValuesRunMaterialsLimits,
  allow_infer~ : Bool = false,
  numeric_profile_cid~ : String? = None,
  restore_normalization~ : ((PreparedClientProgram, String) -> Bool)? = None,
  before_typed_environment~ : ((@execution.PreparationRepresentationUnits) -> Bool)? = None,
  graph~ : Bool,
) -> Result[ClientRunMaterialsInput, ClientValuesRunMaterialsIssue] {
  let body = match
    read_client_run_materials_body(
      materials,
      expressions,
      operations,
      numeric_profile_cid~,
      graph~,
      before_typed_environment~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !allow_infer && body.infer_native_read_profile is Some(_) {
    return Err(MaterialsEvidence("infer_native_read_profile"))
  }
  if body.target_selections_wire is Some(_) {
    return Err(MaterialsEvidence("effect_target_selections"))
  }
  if !allow_infer && body.source_free_policy_input is Some(_) {
    return Err(MaterialsEvidence("source_free_result_policy"))
  }
  if !allow_infer && body.infer_input is Some(_) {
    return Err(MaterialsEvidence("infer_execution_contract"))
  }
  if !allow_infer && body.infer_inputs_wire is Some(_) {
    return Err(MaterialsEvidence("infer_execution_contracts"))
  }
  let prepared = match
    prepare_effect_free_client_program(
      body.program,
      Json,
      body.environment,
      body.parameters,
      limits.preparation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(MaterialsProgram(issue))
  }
  let source_free_policy = if allow_infer {
    match
      restore_original_source_free_content_policy(
        prepared,
        body.source_free_policy_input,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  if body.normalization_wire is Some(wire) {
    match restore_normalization {
      Some(restore) =>
        if !restore(prepared, wire) {
          return Err(
            MaterialsConstructionRefused("local_normalization_original"),
          )
        }
      None => {
        let (audit, _) = observe_prepare_client_local_normalization(prepared, {
          max_work: limits.preparation.checking.compilation.work,
          max_wire_bytes: limits.max_evidence_bytes,
          max_nodes: limits.max_evidence_nodes,
          max_depth: limits.max_evidence_depth,
        })
        let audit = match audit {
          Err(issue) => return Err(MaterialsNormalization(issue))
          Ok(value) => value
        }
        match admit_prepared_client_local_normalization(audit, wire) {
          Err(issue) => return Err(MaterialsNormalization(issue))
          Ok(_) => ()
        }
      }
    }
  }
  if body.normalization_wire is Some(wire) {
    guard prepared_client_local_normalization_original(prepared)
      is Some(original) else {
      return Err(MaterialsNormalization(ForeignPreparation))
    }
    let evidence = match
      prepared_client_local_normalization_evidence(prepared, original) {
      Err(issue) => return Err(MaterialsNormalization(issue))
      Ok(value) => value
    }
    if @publication.run_evidence_value_json(evidence) != wire {
      return Err(MaterialsNormalization(SubstitutedJournal))
    }
  }

  Ok({
    prepared,
    materials_wire: materials,
    program: body.program,
    environment_wire: body.environment_wire,
    parameters_wire: body.parameters_wire,
    infer_input: body.infer_input,
    infer_native_read_profile: body.infer_native_read_profile,
    infer_inputs_wire: body.infer_inputs_wire,
    source_free_policy,
    prepared_wire: body.prepared_wire,
    authorization_wire: body.authorization_wire,
    scope_id: body.scope_id,
    run_id: body.run_id,
    created_at: body.created_at,
    valid_until: body.valid_until,
  })
}

///|
// Borrow the exact retained journal. Absence stays absent; this projection
// never audits, normalizes or seals a replacement.
fn client_run_materials_normalization_wire(
  prepared : PreparedClientProgram,
) -> Result[String?, ClientValuesRunMaterialsIssue] {
  Ok(
    match prepared_client_local_normalization_original(prepared) {
      None => None
      Some(original) => {
        let evidence = match
          prepared_client_local_normalization_evidence(prepared, original) {
          Err(issue) => return Err(MaterialsNormalization(issue))
          Ok(value) => value
        }
        Some(@publication.run_evidence_value_json(evidence))
      }
    },
  )
}

///|
pub fn[S] client_run_material_compilation_limits(
  limits : ClientRunMaterialsLimits[S],
) -> ClientPureCompilationLimits {
  {
    max_facts: limits.max_sequence_steps,
    max_witnesses: limits.max_sequence_work,
    max_wire_bytes: limits.max_evidence_bytes,
    max_executable_plan_bytes: limits.preparation.checking.compilation.artifacts.bytes,
    max_nodes: limits.max_evidence_nodes,
    max_depth: limits.max_evidence_depth,
  }
}
