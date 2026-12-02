///|
/// The exact original compiler and map already used for the static Plan view.
/// The Request owner must admit the read, Plan construction and retained map
/// before borrowing it. This value supplies no disclosure or execution grant.
struct ClientStaticEffectExplanationOriginal {
  prepared : PreparedClientEffectComputation
  compiled : ClientEffectCompilation
  map : @publication.RunEvidenceValue
  declarations : ClientEffectStaticDeclarationSet
}

///|
#derive(Debug)
pub(all) enum ClientStaticExplanationSourceIssue {
  Plan(ClientEffectfulStaticPlanIssue)
  ComputationPlan(ClientInteractivePlanIssue)
  ForeignOriginal
  WorkLimit
  Encoding(@encode.EncodeFailure)
}

///|
/// Borrow the logical map emitted by the existing static Plan issuer. The
/// companion and Plan therefore share the same compiler and map issuance.
pub fn capture_client_static_effect_explanation_original(
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  computation_wire~ : Ref[String?]? = None,
  debug_entry~ : Bool = false,
) -> Result[
  (ClientStaticEffectExplanationOriginal, String),
  ClientStaticExplanationSourceIssue,
] {
  let retained = Ref(None)
  let wire = match
    issue_client_effectful_static_plan_view(
      prepared,
      compiled,
      max_bytes,
      max_nodes,
      max_depth,
      64,
      10000,
      retained_explanation=Some(retained),
      debug_entry~,
    ) {
    Ok(wire) => wire
    Err(issue) => return Err(issue)
  }
  guard retained.val is Some((map, declarations, component)) else {
    return Err(ForeignOriginal)
  }
  if computation_wire is Some(selected) {
    selected.val = Some(component)
  }
  Ok(({ prepared, compiled, map, declarations, }, wire))
}

///|
/// Measure both Facts forms on the retained map under the Request's existing
/// measuring-writer reservation. The geometry grants no disclosure.
pub fn measure_client_static_effect_explanation_facts(
  original : ClientStaticEffectExplanationOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientExplanationFactsConstruction, ClientExplanationFactsIssue] {
  guard client_static_effect_explanation_matches(original, prepared, compiled) &&
    @publication.interactive_logical_map_original(original.map) is Some(map) else {
    return Err(ForeignOriginal)
  }
  measure_client_explanation_facts_from_map(
    compiled.compiled.owner,
    compiled.compiled.compiled_plan,
    map,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Seal the existing Facts family over the same computation and map as the
/// static Effect Plan and Context. The Request must fund the writer and
/// canonical codec before this call, and authorize the entire disclosure.
pub fn seal_client_static_effect_explanation_facts(
  original : ClientStaticEffectExplanationOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, ClientExplanationFactsIssue] {
  guard client_static_effect_explanation_matches(original, prepared, compiled) &&
    @publication.interactive_logical_map_original(original.map) is Some(map) else {
    return Err(ForeignOriginal)
  }
  seal_client_explanation_facts_from_map(
    compiled.compiled.owner,
    compiled.compiled.compiled_plan,
    map,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn client_static_effect_explanation_matches(
  original : ClientStaticEffectExplanationOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
) -> Bool {
  physical_equal(original.prepared, prepared) &&
  physical_equal(original.compiled, compiled) &&
  physical_equal(compiled.owner, prepared)
}

///|
/// The funded Request can select this sealed Map for transfer to its Run.
pub fn client_static_effect_explanation_logical_map(
  original : ClientStaticEffectExplanationOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
) -> @publication.RunEvidenceValue? {
  if client_static_effect_explanation_matches(original, prepared, compiled) {
    Some(original.map)
  } else {
    None
  }
}

///|
priv suberror ClientStaticExplanationAbort {
  StaticExplanationWorkLimited
  StaticExplanationForeignSubject
}

///|
fn spend_static_explanation_work(
  remaining : Ref[Int32],
  count~ : Int32 = 1,
) -> Unit raise {
  if count < 0 || count > remaining.val {
    raise StaticExplanationWorkLimited
  }
  remaining.val -= count
}

///|
// A source is one checked stage input. Many logical input ports may consume
// that same locator. Retain every occurrence link without copying the source.
fn write_static_explanation_consumers(
  writer : @encode.Writer,
  steps : @canonical.FrozenArray[@canonical.CanonicalValue],
  stage : Int32,
  input : Int32,
  remaining : Ref[Int32],
) -> Bool raise {
  let mut found = false
  @encode.begin_array(writer)
  for step_index in 0..<@canonical.array_count(steps) {
    spend_static_explanation_work(remaining)
    let step = @canonical.array_at(steps, step_index).unwrap()
    let step_id = explanation_original_text(step, "step_id")
    guard @canonical.object_field(step, "ports")
      is Some(@canonical.Array(ports)) else {
      raise @encode.InvalidStructure
    }
    for port_index in 0..<@canonical.array_count(ports) {
      spend_static_explanation_work(remaining)
      let port = @canonical.array_at(ports, port_index).unwrap()
      guard explanation_original_text(port, "role") == "input" &&
        @canonical.object_field(port, "source") is Some(source) &&
        @canonical.object_field(source, "kind")
        is Some(@canonical.String("stage_input")) &&
        explanation_original_ordinal(source, "stage_ordinal") == stage &&
        explanation_original_ordinal(source, "input_port_ordinal") == input else {
        continue
      }
      @encode.begin_object(writer)
      explanation_text(
        writer,
        "port_id",
        explanation_original_text(port, "port_id"),
      )
      explanation_text(writer, "step_id", step_id)
      @encode.end_object(writer)
      found = true
    }
  }
  @encode.end_array(writer)
  found
}

///|
/// Measure the same structural Context without producing an output string.
/// Use the measured geometry for the Request's separate output/codec quote.
/// The Request must already cover this measuring writer and traversal.
pub fn measure_client_static_effect_explanation_context(
  original : ClientStaticEffectExplanationOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Result[
  @encode.EncodingConstructionGeometry,
  ClientStaticExplanationSourceIssue,
] {
  if !client_static_effect_explanation_matches(original, prepared, compiled) {
    return Err(ForeignOriginal)
  }
  if max_work <= 0 {
    return Err(WorkLimit)
  }
  try {
    let writer = @encode.construction_measuring_writer(
      max_bytes, max_nodes, max_depth,
    )
    match
      write_client_static_effect_explanation_context(
        original, prepared, compiled, writer, max_work,
      ) {
      Err(issue) => Err(issue)
      Ok(_) => Ok(@encode.finish_construction_measurement(writer))
    }
  } catch {
    issue => Err(Encoding(issue))
  }
}

///|
/// Write the structural Context from the same opaque static Plan original.
/// The original Request read and egress admission must cover every item,
/// full writer and simultaneous Plan, map and declaration custody.
/// The caller discards the writer on any error and rechecks current and
/// egress before handing out any bytes.
pub fn write_client_static_effect_explanation_context(
  original : ClientStaticEffectExplanationOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
  writer : @encode.Writer,
  max_work : Int32,
) -> Result[Unit, ClientStaticExplanationSourceIssue] {
  guard client_static_effect_explanation_matches(original, prepared, compiled) &&
    @publication.interactive_logical_map_original(original.map) is Some(map) else {
    return Err(ForeignOriginal)
  }
  write_client_static_explanation_context(
    map,
    compiled.compiled.owner,
    compiled.compiled.compiled_plan,
    Some(compiled.compiled.infers),
    Some(original),
    writer,
    max_work,
  )
}

///|
fn write_client_static_explanation_context(
  map : @canonical.CanonicalValue,
  prepared : PreparedClientProgram,
  compiled_plan : @publication.PublicationContract,
  infers : Array[ClientInferPlanGraph]?,
  effect : ClientStaticEffectExplanationOriginal?,
  writer : @encode.Writer,
  max_work : Int32,
) -> Result[Unit, ClientStaticExplanationSourceIssue] {
  if max_work <= 0 {
    return Err(WorkLimit)
  }
  guard @canonical.object_field(map, "steps") is Some(@canonical.Array(steps)) else {
    return Err(ForeignOriginal)
  }
  let graph = prepared.graph
  let checked = @strategy.graph_program(graph)
  let identity = @checked.source_identity(checked)
  let remaining = Ref(max_work)
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "binding")
    match effect {
      Some(original) => {
        let declarations = original.declarations
        write_static_explanation_binding(
          writer,
          map,
          declarations.program,
          declarations.check_environment_cid,
          declarations.compiled_plan_cid,
        )
      }
      None =>
        write_static_explanation_binding(
          writer,
          map,
          prepared_client_identity(prepared),
          prepared_client_check_environment_cid(prepared),
          @publication.publication_contract_identity(compiled_plan),
        )
    }
    explanation_text(writer, "disclosure", "structural")
    @encode.key(writer, "items")
    @encode.begin_array(writer)
    for i in 0..<@checked.source_execution_count(checked) {
      spend_static_explanation_work(remaining)
      let check = @checked.source_execution_at(checked, i).unwrap()
      if @checked.source_execution_kind(check) is @checked.CarrierResponse {
        let subject = @checked.source_execution_subject(check)
        if !physical_equal(subject.owner, identity) {
          return Err(ForeignOriginal)
        }
        write_static_explanation_source(
          writer, checked, steps, subject, remaining,
        )
      }
    }
    if infers is Some(graphs) {
      write_static_explanation_models(
        writer, steps, prepared, graphs, effect, remaining,
      )
    }
    write_static_explanation_results(writer, steps, graph, remaining)
    if effect is Some(original) {
      write_static_explanation_effect(writer, original, remaining)
    }
    @encode.end_array(writer)
    @encode.key(writer, "stage_result_links")
    write_static_explanation_transfers(checked, steps, writer, remaining)
    explanation_text(writer, "version", "actql-explanation-context/0.1")
    @encode.end_object(writer)
    Ok(())
  } catch {
    StaticExplanationWorkLimited => Err(WorkLimit)
    @encode.InvalidStructure => Err(Encoding(@encode.InvalidStructure))
    @encode.InvalidUnicode => Err(Encoding(@encode.InvalidUnicode))
    @encode.InvalidNumber => Err(Encoding(@encode.InvalidNumber))
    @encode.OutputLimit => Err(Encoding(@encode.OutputLimit))
    @encode.ClosedWriter => Err(Encoding(@encode.ClosedWriter))
    _ => Err(ForeignOriginal)
  }
}

///|
fn write_static_explanation_source(
  writer : @encode.Writer,
  checked : @checked.CheckedProgram,
  steps : @canonical.FrozenArray[@canonical.CanonicalValue],
  subject : @checked.SourceExecutionSubject,
  remaining : Ref[Int32],
) -> Unit raise {
  let source = subject.source
  let (mode, input) = match subject.request {
    @acquisition.Direct(mode, _) => ("direct", @acquisition.mode_input(mode))
    @acquisition.Keyed(mode, _) =>
      ("keyed", @acquisition.keyed_mode_input(mode))
  }
  let declaration = @acquisition.declaration(source)
  if !physical_equal(input, source) || declaration.stage_index != subject.stage {
    raise StaticExplanationForeignSubject
  }
  // The request ordinal is local to the acquisition inventory. The
  // checked stage also contains imports and supplied inputs.
  spend_static_explanation_work(
    remaining,
    count=declaration.input_name.length() + 2,
  )
  guard @checked.unit_pipeline(checked, subject.stage) is Some(pipeline) &&
    @pipeline.lookup(pipeline, declaration.input_name)
    is Some(@pipeline.Input(input_port)) &&
    @checked.unit_input_completeness(checked, subject.stage, input_port)
    is Some(original) &&
    original.binding is @checked.Source(response) &&
    physical_equal(@checked.source_execution_subject(response), subject) else {
    raise StaticExplanationForeignSubject
  }
  let contract = @acquisition.selected_contract(source)
  let catalog = @environment.reference_catalog(
    @environment.source_request_reference(contract),
  )
  let (_, _, catalog_cid) = @environment.catalog_identity(catalog)
  @encode.begin_object(writer)
  @encode.key(writer, "consuming_ports")
  let linked = write_static_explanation_consumers(
    writer,
    steps,
    subject.stage,
    input_port,
    remaining,
  )
  explanation_text(writer, "kind", "source")
  explanation_text(
    writer,
    "link_state",
    if linked {
      "linked"
    } else {
      "not_projected"
    },
  )
  explanation_text(writer, "request_kind", mode)
  @encode.key(writer, "source_view")
  @encode.begin_object(writer)
  explanation_text(writer, "catalog_cid", catalog_cid)
  explanation_text(writer, "connector", declaration.connector)
  explanation_text(writer, "contract_cid", @acquisition.selected_cid(source))
  explanation_text(writer, "resource", declaration.resource)
  explanation_text(
    writer,
    "selection",
    match @acquisition.selection(source) {
      Explicit => "explicit"
      SoleView => "sole_view"
    },
  )
  explanation_text(writer, "view", @acquisition.selected_name(source))
  @encode.end_object(writer)
  @encode.key(writer, "stage_input")
  @encode.begin_object(writer)
  @encode.key(writer, "input_port_ordinal")
  @encode.number_value(writer, input_port.to_double())
  explanation_text(writer, "kind", "stage_input")
  @encode.key(writer, "stage_ordinal")
  @encode.number_value(writer, subject.stage.to_double())
  @encode.end_object(writer)
  @encode.end_object(writer)
}
