///|
pub struct ClientResultPlanIdentity {
  wire : String
  cid : String
  result_name : String
  unit_definition_cid : String
  unit_result_name : String
  unit_result_ordinal : Int32
  row_contract_cid : String
  priv owner : PreparedClientProgram
  priv result : Int32
  priv codec_limits : (Int32, Int32, Int32)
}

///|
priv struct ClientResultProjectionField[C] {
  name : String
  value_contract_cid : C
}

///|
pub(all) enum ClientResultPlanIssue {
  InvalidLimits
  MissingResult
  MissingPublication
  MismatchedPublication
  MissingProjection
  RowContract(ClientResultRowContractIssue)
  Encoding
}

///|
pub(all) enum ClientResultPlanAdmissionIssue {
  Issue(ClientResultPlanIssue)
  MismatchedPlan
}

///|
pub fn client_result_plan_wire(value : ClientResultPlanIdentity) -> String {
  value.wire
}

///|
pub fn client_result_plan_cid(value : ClientResultPlanIdentity) -> String {
  value.cid
}

///|
pub fn client_result_plan_name(value : ClientResultPlanIdentity) -> String {
  value.result_name
}

///|
pub fn client_result_plan_row_contract_cid(
  value : ClientResultPlanIdentity,
) -> String {
  value.row_contract_cid
}

///|
fn[C] emit_client_result_plan(
  writer : @encode.Writer,
  result_name : String,
  unit_definition_cid : C,
  unit_result_name : String,
  unit_result_ordinal : Int32,
  projection : Array[ClientResultProjectionField[C]],
  order : @results.PublicationOrder,
  row_contract_cid : C,
  cid : C?,
  emit_cid : (C, @encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "order")
  @encode.begin_object(writer)
  @encode.key(writer, "strategy")
  let strategy = match @results.publication_strategy(order) {
    @results.Authored => "authored"
    @results.Inherited => "inherited"
    @results.CandidateKey => "candidate_key"
    @results.ProjectedFields => "projected_fields"
  }
  @encode.string_value(writer, strategy)
  @encode.key(writer, "terms")
  @encode.begin_array(writer)
  for index in 0..<@results.publication_term_count(order) {
    let term = @results.publication_term_at(order, index).unwrap()
    @encode.begin_object(writer)
    @encode.key(writer, "authored")
    @encode.bool_value(writer, @results.publication_term_authored(term))
    @encode.key(writer, "direction")
    @encode.string_value(
      writer,
      match @results.publication_term_direction(term) {
        @order.Asc => "asc"
        @order.Desc => "desc"
      },
    )
    @encode.key(writer, "field")
    @encode.string_value(
      writer,
      @schema.reference_name(@results.publication_term_field(term)),
    )
    @encode.key(writer, "nulls")
    @encode.string_value(
      writer,
      match @results.publication_term_nulls(term) {
        @order.First => "first"
        @order.Last => "last"
      },
    )
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.end_object(writer)
  @encode.key(writer, "projection")
  @encode.begin_array(writer)
  for field in projection {
    @encode.begin_object(writer)
    @encode.key(writer, "input")
    @encode.string_value(writer, field.name)
    @encode.key(writer, "output")
    @encode.string_value(writer, field.name)
    @encode.key(writer, "value_contract_cid")
    emit_cid(field.value_contract_cid, writer)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "result_name")
  @encode.string_value(writer, result_name)
  if cid is Some(cid) {
    @encode.key(writer, "result_plan_logical_cid")
    emit_cid(cid, writer)
  }
  @encode.key(writer, "typed_output_port")
  @encode.begin_object(writer)
  @encode.key(writer, "carrier")
  @encode.string_value(writer, "relation")
  @encode.key(writer, "name")
  @encode.string_value(writer, unit_result_name)
  @encode.key(writer, "row_contract_cid")
  emit_cid(row_contract_cid, writer)
  @encode.end_object(writer)
  @encode.key(writer, "unit_definition_cid")
  emit_cid(unit_definition_cid, writer)
  @encode.key(writer, "unit_result_name")
  @encode.string_value(writer, unit_result_name)
  @encode.key(writer, "unit_result_ordinal")
  @encode.number_value(writer, unit_result_ordinal.to_double())
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-result-plan/0.1")
  @encode.end_object(writer)
}

///|
/// Issue the public Result Plan identity from the exact checked export
/// occurrence. A graph root and physical placement remain Plan-level bindings.
pub fn issue_prepared_client_result_plan(
  value : PreparedClientProgram,
  result : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientResultPlanIdentity, ClientResultPlanIssue] {
  if max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let (
    unit,
    port,
    result_name,
    unit_definition_cid,
    unit_result_ordinal,
    unit_result_name,
  ) = match client_result_plan_originals(value, result) {
    Err(issue) => return Err(issue)
    Ok(originals) => originals
  }
  let order = @results.port_order(port)
  let row = match
    issue_prepared_client_result_row_contract(
      value, unit, unit_result_ordinal, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(row) => row
    Err(issue) => return Err(RowContract(issue))
  }
  if client_result_row_contract_unit_cid(row) != unit_definition_cid ||
    client_result_row_contract_name(row) != unit_result_name {
    return Err(MismatchedPublication)
  }
  let projection = match
    client_result_plan_projection(port, contract => {
      let hash = @encode.hashing_writer(max_wire_bytes, max_nodes, max_depth) catch {
        _ => return Err(Encoding)
      }
      @contract.emit_checked(contract, hash) catch {
        _ => return Err(Encoding)
      }
      let identity = @encode.finish_hash(hash) catch {
        _ => return Err(Encoding)
      }
      Ok("sha256:" + identity)
    }) {
    Err(issue) => return Err(issue)
    Ok(projection) => projection
  }
  let row_contract_cid = client_result_row_contract_cid(row)
  let hash = @encode.hashing_writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  emit_client_result_plan(
    hash,
    result_name,
    unit_definition_cid,
    unit_result_name,
    unit_result_ordinal,
    projection,
    order,
    row_contract_cid,
    None,
    (value, writer) => @encode.string_value(writer, value),
  ) catch {
    _ => return Err(Encoding)
  }
  let cid = "sha256:" +
    (@encode.finish_hash(hash) catch { _ => return Err(Encoding) })
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  emit_client_result_plan(
    writer,
    result_name,
    unit_definition_cid,
    unit_result_name,
    unit_result_ordinal,
    projection,
    order,
    row_contract_cid,
    Some(cid),
    (value, writer) => @encode.string_value(writer, value),
  ) catch {
    _ => return Err(Encoding)
  }
  let wire = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok({
    wire,
    cid,
    result_name,
    unit_definition_cid,
    unit_result_name,
    unit_result_ordinal,
    row_contract_cid,
    owner: value,
    result,
    codec_limits: (max_wire_bytes, max_nodes, max_depth),
  })
}

///|
/// Recheck a saved Result Plan against the checked export occurrence.
/// Lookup never reopens a physical Compute or delivery attempt.
pub fn admit_prepared_client_result_plan(
  value : PreparedClientProgram,
  result : Int32,
  saved_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientResultPlanIdentity, ClientResultPlanAdmissionIssue] {
  let issued = match
    issue_prepared_client_result_plan(
      value, result, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(plan) => plan
    Err(issue) => return Err(Issue(issue))
  }
  if saved_wire != issued.wire {
    return Err(MismatchedPlan)
  }
  Ok(issued)
}

///|
// Read only the original checked Result/publication correspondence. This
// helper issues no Plan, schema, CID, Resource or execution authority.
fn client_result_plan_originals(
  value : PreparedClientProgram,
  result : Int32,
) -> Result[
  (Int32, @results.ResultPort, String, String, Int32, String),
  ClientResultPlanIssue,
] {
  let graph = value.graph
  guard @strategy.graph_result_task(graph, result) is Some(task) &&
    @strategy.graph_task_unit_index(graph, task) is Some(unit) &&
    @strategy.graph_result_name(graph, result) is Some(result_name) &&
    @strategy.graph_result_occurrence(graph, result) is Some(occurrence) else {
    return Err(MissingResult)
  }
  let port = @execution.managed_result_occurrence_port(occurrence)
  let order = @results.port_order(port)
  let unit_result_ordinal = @results.publication_result_index(order)
  let unit_result_name = @results.name(@results.port_result(port))
  let program = @strategy.graph_program(graph)
  guard @checked.unit_publication_at(program, unit, unit_result_ordinal)
    is Some(publication) &&
    @checked.unit_definition_cid(program, unit) is Some(unit_definition_cid) else {
    return Err(MissingPublication)
  }
  if @checked.publication_result_name(publication) != unit_result_name {
    return Err(MismatchedPublication)
  }
  Ok(
    (
      unit, port, result_name, unit_definition_cid, unit_result_ordinal, unit_result_name,
    ),
  )
}

///|
fn[C] client_result_plan_projection(
  port : @results.ResultPort,
  issue_contract : (@contract.Contract) -> Result[C, ClientResultPlanIssue],
) -> Result[Array[ClientResultProjectionField[C]], ClientResultPlanIssue] {
  let projection_names = @results.fields(@results.port_result(port))
  if projection_names.length() != @results.port_projection_count(port) {
    return Err(MissingProjection)
  }
  let projection : Array[ClientResultProjectionField[C]] = []
  let schema = @results.port_schema(port)
  for index in 0..<projection_names.length() {
    let name = projection_names[index]
    // The Result owner retains this checked, authored-order no-alias entry.
    // Do not search every canonical-schema position and reconstruct it again.
    guard @results.port_projection_field_at(port, index) is Some(field) &&
      @schema.reference_name(field.output) == name &&
      @schema.reference_name(field.input) == name &&
      @schema.lookup(schema, field.input) is Some(contract) else {
      return Err(MissingProjection)
    }
    let value_contract_cid = match issue_contract(contract) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    projection.push({ name, value_contract_cid, })
  }
  Ok(projection)
}

///|
/// Measure the original Result Plan body without constructing projection
/// contract hashes, a row contract, wire, tree or a claimed Result identity.
/// The same checked port/order/field association feeds the actual issuer.
pub fn measure_prepared_client_result_plan(
  value : PreparedClientProgram,
  result : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, Int32, Int32), ClientResultPlanIssue] {
  if max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let (_, port, result_name, _, ordinal, unit_name) = match
    client_result_plan_originals(value, result) {
    Err(issue) => return Err(issue)
    Ok(originals) => originals
  }
  let projection = match client_result_plan_projection(port, _ => Ok(())) {
    Err(issue) => return Err(issue)
    Ok(projection) => projection
  }
  try {
    let writer = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth)
    emit_client_result_plan(
      writer,
      result_name,
      (),
      unit_name,
      ordinal,
      projection,
      @results.port_order(port),
      (),
      Some(()),
      measure_client_fragment_cid,
    )
    Ok(@encode.finish_measurement_usage(writer))
  } catch {
    _ => Err(Encoding)
  }
}
