///|
/// Original compiler metadata retained with first admission. This projection is
/// not a permission, execution observation or a restored physical compilation.
struct ClientRunObservationOriginals {
  prepared : @publication.RunEvidenceValue
  authorization : @publication.RunEvidenceValue
  plan : ClientRunObservationPlan?
  definition_cid : String
  plan_program : String?
}

///|
pub(all) enum ClientRunObservationOriginalsIssue {
  Compilation(ClientCompiledRunIssue)
  Evidence(@publication.RunEvidenceValueIssue)
  Binding(@publication.RunControlReadIssue)
  Encoding
}

///|
/// Capture exactly the existing compiled Owner's originals, without compiling
/// again. The Native Host saves these with its original acceptance transaction.
pub fn capture_client_run_observation_originals(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[ClientRunObservationOriginals, ClientRunObservationOriginalsIssue] {
  match check_client_compiled_run_definition(compiled, definition) {
    Ok(_) => ()
    Err(issue) => return Err(Compilation(issue))
  }
  checked_client_run_observation_originals(
    definition,
    compiled.prepared,
    compiled.authorization,
  )
}

///|
/// Retain the SAME Effect compiler evidence at first admission. This projection
/// neither creates an Effect-free compilation nor reissues authorization.
pub fn capture_client_effect_run_observation_originals(
  owner : PreparedClientEffectComputation,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
) -> Result[ClientRunObservationOriginals, ClientRunObservationOriginalsIssue] {
  match bind_client_effect_compiled_run(owner, allowed, definition) {
    Ok(_) => ()
    Err(issue) => return Err(Compilation(EffectBinding(issue)))
  }
  checked_client_run_observation_originals(
    definition,
    allowed.prepared,
    allowed.authorization,
  )
}

///|
fn checked_client_run_observation_originals(
  definition : @publication.PublicationContract,
  prepared : @publication.RunEvidenceValue,
  authorization : @publication.RunEvidenceValue,
) -> Result[ClientRunObservationOriginals, ClientRunObservationOriginalsIssue] {
  match
    @publication.validate_original_interactive_run_evidence(
      definition, prepared, authorization,
    ) {
    Ok(_) =>
      Ok({
        prepared,
        authorization,
        plan: None,
        definition_cid: @publication.publication_contract_identity(definition),
        plan_program: None,
      })
    Err(issue) => Err(Binding(issue))
  }
}

///|
/// Read the exact saved metadata after the Host authenticates its same original
/// request/Run row. A copied Allow remains metadata, never current authority.
/// Missing originals must remain unavailable; callers cannot recapture them.
pub fn restore_client_run_observation_originals(
  definition : @publication.PublicationContract,
  prepared_wire : String,
  authorization_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientRunObservationOriginals, ClientRunObservationOriginalsIssue] {
  let prepared = match
    @publication.admit_run_evidence_value(
      "prepared_invocation", prepared_wire, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let authorization = match
    @publication.admit_run_evidence_value(
      "run_authorization", authorization_wire, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  checked_client_run_observation_originals(definition, prepared, authorization)
}

///|
/// Borrow exact original values for the existing read-only Run projection.
pub fn ClientRunObservationOriginals::prepared(
  self : ClientRunObservationOriginals,
) -> @publication.RunEvidenceValue {
  self.prepared
}

///|
pub fn ClientRunObservationOriginals::authorization(
  self : ClientRunObservationOriginals,
) -> @publication.RunEvidenceValue {
  self.authorization
}

///|
pub(all) struct ClientRunObservationPlan {
  plan : @publication.PublicationContract
  view : String
}

///|
pub fn ClientRunObservationOriginals::plan(
  self : ClientRunObservationOriginals,
) -> ClientRunObservationPlan? {
  self.plan
}

///|
/// The actual compiler has already validated its selected view. Bind that
/// retained plan to the checked definition and same original input program.
pub fn bind_client_run_observation_plan(
  original : ClientRunObservationOriginals,
  plan : ClientRunObservationPlan,
  definition : @publication.PublicationContract,
  program : String,
) -> Result[ClientRunObservationOriginals, ClientRunObservationOriginalsIssue] {
  if original.definition_cid !=
    @publication.publication_contract_identity(definition) ||
    !@publication.saved_compiled_plan_matches_definition(
      plan.plan,
      definition,
      Some(program),
    ) {
    return Err(Encoding)
  }
  Ok({ ..original, plan: Some(plan), plan_program: Some(program), })
}

///|
/// Host adapters supply only construction and representation funding. This
/// codec retains ownership of the exact envelope and the plan's Run binding.
pub(all) struct ClientRunObservationPlanViewInput[E] {
  value : @canonical.CanonicalValue
  geometry : (Int32, Int32, Int32)
  reserve_map : () -> Result[Unit, E]
  reserve_binding : (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  ) -> Result[Unit, E]
}

///|
pub(all) struct ClientRunObservationCodec[E] {
  fields : (String) -> Result[@decode.Cursor, E]
  compiled_plan_input : (String) -> Result[
    (@canonical.CanonicalValue, (Int32, Int32, Int32)),
    E,
  ]
  plan_view_input : (String) -> Result[ClientRunObservationPlanViewInput[E], E]
  write_limit : (Int64, Int64) -> Result[Int32, E]
  malformed : E
  foreign : E
  encoding : E
  capacity : E
}

///|
fn[E] write_run_observation_strings(
  first_key : String,
  first : String,
  last_key : String,
  last : String,
  plan : String?,
  write_limit : (Int64, Int64) -> Result[Int32, E],
  encoding : E,
  capacity : E,
) -> Result[String, E] {
  guard @encode.quoted_string_construction_extent(first)
    is Some((a_bytes, a_units)) &&
    @encode.quoted_string_construction_extent(last) is Some((b_bytes, b_units)) else {
    return Err(encoding)
  }
  let structure = first_key.length().to_int64() +
    last_key.length().to_int64() +
    9L
  let (plan_bytes, plan_units) = match plan {
    None => (0L, 0L)
    Some(wire) => {
      guard @encode.quoted_string_construction_extent(wire)
        is Some((bytes, units)) else {
        return Err(encoding)
      }
      (bytes + 8L, units + 8L) // comma, quoted plan key and colon
    }
  }
  let maximum = match
    write_limit(
      structure + a_bytes + b_bytes + plan_bytes,
      structure + a_units + b_units + plan_units,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  try {
    let writer = @encode.writer(maximum, 8, 1)
    @encode.begin_object(writer)
    @encode.key(writer, first_key)
    @encode.string_value(writer, first)
    if plan is Some(wire) {
      @encode.key(writer, "plan")
      @encode.string_value(writer, wire)
    }
    @encode.key(writer, last_key)
    @encode.string_value(writer, last)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(capacity)
    _ => Err(encoding)
  }
}

///|
pub fn[E] write_client_run_observation_plan(
  plan : ClientRunObservationPlan,
  codec : ClientRunObservationCodec[E],
) -> Result[String, E] {
  write_run_observation_plan(
    plan,
    codec.write_limit,
    codec.encoding,
    codec.capacity,
  )
}

///|
fn[E] write_run_observation_plan(
  plan : ClientRunObservationPlan,
  write_limit : (Int64, Int64) -> Result[Int32, E],
  encoding : E,
  capacity : E,
) -> Result[String, E] {
  write_run_observation_strings(
    "compiled_plan",
    @publication.publication_contract_json(plan.plan),
    "plan_view",
    plan.view,
    None,
    write_limit,
    encoding,
    capacity,
  )
}

///|
pub fn[E] write_client_run_observation_originals(
  original : ClientRunObservationOriginals,
  codec : ClientRunObservationCodec[E],
) -> Result[String, E] {
  write_run_observation_originals(
    original,
    codec.write_limit,
    codec.encoding,
    codec.capacity,
  )
}

///|
fn[E] write_run_observation_originals(
  original : ClientRunObservationOriginals,
  write_limit : (Int64, Int64) -> Result[Int32, E],
  encoding : E,
  capacity : E,
) -> Result[String, E] {
  let plan = match original.plan {
    None => None
    Some(original) =>
      match
        write_run_observation_plan(original, write_limit, encoding, capacity) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
  }
  write_run_observation_strings(
    "authorization",
    @publication.run_evidence_value_json(original.authorization),
    "prepared",
    @publication.run_evidence_value_json(original.prepared),
    plan,
    write_limit,
    encoding,
    capacity,
  )
}

///|
fn run_observation_text(fields : @decode.ObjectView, name : String) -> String? {
  @decode.lookup(fields, name).bind(value => @decode.text(value).to_option())
}

///|
fn ClientRunObservationPlan::view_logical_map(
  self : ClientRunObservationPlan,
  view : @canonical.CanonicalValue,
) -> @canonical.CanonicalValue? {
  guard @canonical.object_field(view, "compiled_plan_cid")
    is Some(@canonical.String(selected)) &&
    selected == @publication.publication_contract_identity(self.plan) else {
    return None
  }
  @canonical.object_field(view, "logical_map")
}

///|
pub fn[E] admit_client_run_observation_plan_input(
  wire : String,
  input : (@canonical.CanonicalValue, (Int32, Int32, Int32)),
  malformed : E,
) -> Result[@publication.PublicationContract, E] {
  let (value, (bytes, nodes, depth)) = input
  match
    @publication.admit_saved_compiled_plan_value(
      wire, value, bytes, nodes, depth,
    ) {
    Ok(value) => Ok(value)
    Err(_) => Err(malformed)
  }
}

///|
pub fn[E] validate_client_run_observation_plan_view(
  original : ClientRunObservationPlan,
  input : ClientRunObservationPlanViewInput[E],
  malformed : E,
  foreign : E,
) -> Result[Unit, E] {
  let (bytes, nodes, depth) = input.geometry
  let view = match
    @publication.admit_interactive_run_control_value(
      "plan_view",
      original.view,
      input.value,
      bytes,
      nodes,
      depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(malformed)
  }
  guard original.view_logical_map(view) is Some(map_value) else {
    return Err(foreign)
  }
  match (input.reserve_map)() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let map = match
    @publication.admit_interactive_run_evidence_value(
      "logical_map", map_value, bytes, nodes, depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(malformed)
  }
  match (input.reserve_binding)(map, original.plan) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  @publication.check_interactive_logical_map_binding(
    map,
    original.plan,
    bytes,
    nodes,
    depth,
  ).map_err(_ => foreign)
}

///|
pub fn[E] read_client_run_observation_plan(
  wire : String,
  definition : @publication.PublicationContract,
  program : String?,
  codec : ClientRunObservationCodec[E],
) -> Result[ClientRunObservationPlan, E] {
  let cursor = match (codec.fields)(wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.closed_object(cursor, ["compiled_plan", "plan_view"])
    is Ok(fields) &&
    run_observation_text(fields, "compiled_plan") is Some(plan_wire) &&
    run_observation_text(fields, "plan_view") is Some(view) else {
    return Err(codec.malformed)
  }
  let plan = match
    (codec.compiled_plan_input)(plan_wire).bind(input => {
      admit_client_run_observation_plan_input(plan_wire, input, codec.malformed)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard program is Some(_) &&
    @publication.saved_compiled_plan_matches_definition(
      plan, definition, program,
    ) else {
    return Err(codec.foreign)
  }
  let original = { plan, view, }
  match
    (codec.plan_view_input)(view).bind(input => {
      validate_client_run_observation_plan_view(
        original,
        input,
        codec.malformed,
        codec.foreign,
      )
    }) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match write_client_run_observation_plan(original, codec) {
    Err(issue) => Err(issue)
    Ok(canonical) if canonical == wire => Ok(original)
    Ok(_) => Err(codec.malformed)
  }
}

///|
/// Length of the optional canonical field's source span. An escaped key or a
/// differently ordered envelope cannot select this extra constructor.
pub fn client_run_observation_plan_source_span(wire : String) -> Int32? {
  let marker = ",\"plan\":\""
  guard wire.find(marker) is Some(begin) &&
    wire.find("\",\"prepared\":\"") is Some(end) &&
    end > begin + marker.length() else {
    return None
  }
  Some(end - begin - marker.length())
}

///|
pub fn[E] read_client_run_observation_originals(
  definition : @publication.PublicationContract,
  wire : String,
  program : String?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  codec : ClientRunObservationCodec[E],
  evidence_issue : (ClientRunObservationOriginalsIssue) -> E,
) -> Result[ClientRunObservationOriginals, E] {
  let cursor = match (codec.fields)(wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.closed_object(cursor, ["authorization", "plan", "prepared"])
    is Ok(fields) &&
    run_observation_text(fields, "prepared") is Some(prepared) &&
    run_observation_text(fields, "authorization") is Some(authorization) else {
    return Err(codec.malformed)
  }
  let (plan, plan_wire) = match @decode.lookup(fields, "plan") {
    None => (None, None)
    Some(_) => {
      guard client_run_observation_plan_source_span(wire) is Some(_) &&
        run_observation_text(fields, "plan") is Some(plan_wire) else {
        return Err(codec.malformed)
      }
      match
        read_client_run_observation_plan(plan_wire, definition, program, codec) {
        Ok(value) => (Some(value), Some(plan_wire))
        Err(issue) => return Err(issue)
      }
    }
  }
  let original = match
    restore_client_run_observation_originals(
      definition, prepared, authorization, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) =>
      {
        ..value,
        plan,
        plan_program: if plan is Some(_) {
          program
        } else {
          None
        },
      }
    Err(issue) => return Err(evidence_issue(issue))
  }
  let encoded = write_run_observation_strings(
    "authorization",
    @publication.run_evidence_value_json(original.authorization),
    "prepared",
    @publication.run_evidence_value_json(original.prepared),
    plan_wire,
    codec.write_limit,
    codec.encoding,
    codec.capacity,
  )
  match encoded {
    Err(issue) => Err(issue)
    Ok(canonical) if canonical == wire => Ok(original)
    Ok(_) => Err(codec.malformed)
  }
}

///|
pub fn client_run_observation_cursor(
  wire : String,
  max_bytes : Int32,
) -> Result[@decode.Cursor, ClientRunObservationOriginalsIssue] {
  if wire.length() > max_bytes {
    return Err(Encoding)
  }
  let source = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: max_bytes,
      max_nodes: 8,
      max_depth: 1,
    }) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  @decode.admit(source, {
    max_nodes: 8,
    max_depth: 1,
    max_string_bytes: max_bytes,
    max_total_string_bytes: max_bytes,
  }).map_err(_ => Encoding)
}

///|
pub fn client_run_observation_plan_payload(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@canonical.CanonicalValue, (Int32, Int32, Int32)),
  ClientRunObservationOriginalsIssue,
] {
  let input = @utf8.encode(wire)
  if input.length() == 0 || input.length() > max_bytes {
    return Err(Encoding)
  }
  let limits = (
    input.length(),
    Int32::min(input.length(), max_nodes),
    max_depth,
  )
  let source = match
    @source.parse_json_bytes_preserving(input, {
      max_input_bytes: limits.0,
      max_nodes: limits.1,
      max_depth: limits.2,
    }) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  Ok(
    (
      @canonical.from_source(
        source,
        limits.1,
        limits.2,
        limits.0,
        data_keys=true,
      ),
      limits,
    ),
  ) catch {
    _ => Err(Encoding)
  }
}

///|
pub fn[E] client_run_observation_plan_view_payload(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  malformed : E,
) -> Result[ClientRunObservationPlanViewInput[E], E] {
  match
    client_run_observation_plan_payload(wire, max_bytes, max_nodes, max_depth) {
    Ok((value, geometry)) =>
      Ok({
        value,
        geometry,
        reserve_map: () => Ok(()),
        reserve_binding: (_, _) => Ok(()),
      })
    Err(_) => Err(malformed)
  }
}

///|
fn portable_run_observation_codec(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> ClientRunObservationCodec[ClientRunObservationOriginalsIssue] {
  {
    fields: wire => client_run_observation_cursor(wire, max_bytes),
    compiled_plan_input: wire => {
      client_run_observation_plan_payload(wire, max_bytes, max_nodes, max_depth)
    },
    plan_view_input: wire => {
      client_run_observation_plan_view_payload(
        wire,
        max_bytes,
        max_nodes,
        max_depth,
        Encoding,
      )
    },
    write_limit: (_, _) => Ok(max_bytes),
    malformed: Encoding,
    foreign: Encoding,
    encoding: Encoding,
    capacity: Encoding,
  }
}

///|
const CLIENT_RUN_OBSERVATION_PORTABLE_BYTES = 131072

///|
fn[E] write_portable_client_run_observation_originals(
  original : ClientRunObservationOriginals,
  encoding : E,
  capacity : E,
) -> Result[String, E] {
  write_run_observation_originals(
    original,
    (_, _) => Ok(CLIENT_RUN_OBSERVATION_PORTABLE_BYTES),
    encoding,
    capacity,
  )
}

///|
/// Both the first admission and the retained reader use this exact shape.
pub fn ClientRunObservationOriginals::wire(
  self : ClientRunObservationOriginals,
) -> Result[String, ClientRunObservationOriginalsIssue] {
  write_portable_client_run_observation_originals(self, Encoding, Encoding)
}

///|
pub fn restore_client_run_observation_originals_wire(
  definition : @publication.PublicationContract,
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  program~ : String? = None,
) -> Result[ClientRunObservationOriginals, ClientRunObservationOriginalsIssue] {
  if max_bytes < 1 ||
    max_bytes > CLIENT_RUN_OBSERVATION_PORTABLE_BYTES ||
    max_nodes < 1 ||
    max_depth < 1 {
    return Err(Encoding)
  }
  read_client_run_observation_originals(
    definition,
    wire,
    program,
    max_bytes,
    max_nodes,
    max_depth,
    portable_run_observation_codec(max_bytes, max_nodes, max_depth),
    issue => issue,
  )
}

///|
pub let client_local_run_explanation_facts_limit : Int32 = 1000000

///|
/// The exact compiler Facts stored with the first confirmed Values Run.
pub fn client_local_run_explanation_facts_point(
  run_key : String,
) -> ClientJournalPhysicalKey {
  { namespace_name: "client_run_explanation_originals", key: run_key, }
}
