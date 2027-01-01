///|
/// The encrypted Source holding owns these bytes. Keep the ordered receipt and
/// key originals, never a live reader, an activation grant or another Raw body.
pub fn emit_client_model_lookup_capture(
  lookup : ClientKeyedLookupInput,
  binding : String,
  model_completed : String,
  writer : @encode.Writer,
) -> Bool raise {
  guard client_keyed_lookup_native_completion(lookup) is Some(done) &&
    lookup.native_sources is Some(native) &&
    native.relation is Some(left) &&
    lookup.publication_identity is Some(identity) &&
    lookup.native_batch_plan is Some(batch) &&
    lookup.planned_order is Some(order) &&
    @publication.model_lookup_receipt_interval(done.receipt)
    is Some((started, recorded)) &&
    lookup.native_started_at == Some(started) &&
    @publication.trusted_clock_not_before(Some(recorded), model_completed) &&
    lookup.identity_bodies is Some((rows, schema)) &&
    client_keyed_acquisition_coordinates(lookup.left.acquisition)
    is Some((stage, task, step)) else {
    return false
  }
  @encode.begin_object(writer)
  for
    (name, text) in [
      ("binding", binding),
      ("stage", stage.to_string()),
      ("task", task.to_string()),
      (
        "source_input",
        @acquisition.keyed_join_input(lookup.left.acquisition.binding.join).to_string(),
      ),
      ("step", step.to_string()),
      ("model_completed_at", model_completed),
      ("input", @publication.run_evidence_value_json(done.input)),
      ("source", @publication.run_evidence_value_json(done.source)),
      ("rows", rows),
      ("schema", schema),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, text)
  }
  for
    (name, value) in [
      ("left", left.artifact),
      ("keys", identity.keys),
      ("batch", batch),
      ("receipt", done.receipt),
      ("accounting", done.accounting),
      ("right", done.relation),
      ("lookup", done.evidence),
      (
        "derivation",
        @publication.result_ordering_derivation_contract(done.ordering),
      ),
      (
        "ordering",
        @publication.result_ordering_evidence_contract(done.ordering),
      ),
      ("retention", done.retention),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, @publication.publication_contract_json(value))
  }
  @encode.key(writer, "journal")
  @encode.begin_array(writer)
  for index, slot in order {
    guard lookup.known.get(slot) is Some((_, Some(_), Some(history))) &&
      history._retained_activation is Some(activation) &&
      history._retained_native_page is Some(partial) &&
      partial.result is Some(page) &&
      activation.batch_index == index &&
      page.batch_index == index else {
      return false
    }
    let scope = client_request_scope_cid(activation.client_request)
    let run = @publication.publication_contract_identity(activation.definition)
    let before = @encode.hashing_writer(2147483647, 15, 2)
    emit_lookup_activation_original(
      activation,
      scope,
      run,
      before,
      NativeJournal,
    )
    let after = @encode.hashing_writer(2147483647, 9, 2)
    emit_lookup_page_original(page, scope, run, after, NativeJournal)
    @encode.string_value(writer, @encode.finish_hash(before))
    @encode.string_value(writer, @encode.finish_hash(after))
    @encode.string_value(
      writer,
      @publication.publication_contract_json(page.raw_retention),
    )
  }
  @encode.end_array(writer)
  @encode.end_object(writer)
  true
}

///|
/// Admit only the immutable observation. The checked left prefix and request
/// plan belong to this Read. The caller still owes current Source access and
/// the physical page originals before the supplied rows can be consumed.
pub fn admit_client_model_lookup_capture(
  lookup : ClientKeyedLookupInput,
  binding : String,
  wire : String,
  request : ClientRequestIdentity,
  direct_completed : String,
  now : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (
  String,
  ClientKeyedNativeCompletion,
  @publication.CapturedEffectDependencyBody,
  @publication.CapturedEffectDependencyBody,
  Array[ClientLookupOriginalBinding],
)? {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    client_composed_keyed_original_component(original) is Some(component) &&
    lookup.native_sources is Some(native) &&
    native.request is Some(same) &&
    client_request_identity_relation(same, request) is SameRequest &&
    native.relation is Some(left) &&
    lookup.publication_identity is Some(identity) &&
    lookup.native_batch_plan is Some(batch) &&
    client_keyed_acquisition_coordinates(original.keyed)
    is Some((stage, task, step)) &&
    client_keyed_acquisition_source_evidence_facts(original.keyed)
    is Some(facts) &&
    @source.parse_json(wire, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "binding", "stage", "task", "source_input", "step", "model_completed_at", "input",
      "source", "rows", "schema", "left", "keys", "batch", "receipt", "accounting",
      "right", "lookup", "derivation", "ordering", "retention", "journal",
    ])
    is Ok(fields) else {
    return None
  }
  let text = name => @decode.nonempty_text_field(fields, name)
  fn contract(
    name : String,
    kind : String,
  ) -> @publication.PublicationContract? {
    guard text(name) is Some(encoded) &&
      @publication.admit_publication_contract(
        kind, encoded, max_bytes, max_nodes, max_depth,
      )
      is Ok(value) else {
      return None
    }
    Some(value)
  }
  let authority = client_request_authority_scope_cid(request)
  guard text("binding") == Some(binding) &&
    text("stage") == Some(stage.to_string()) &&
    text("task") == Some(task.to_string()) &&
    text("source_input") ==
    Some(@acquisition.keyed_join_input(original.keyed.binding.join).to_string()) &&
    text("step") == Some(step.to_string()) &&
    text("left") == Some(@publication.publication_contract_json(left.artifact)) &&
    text("keys") == Some(@publication.publication_contract_json(identity.keys)) &&
    text("batch") == Some(@publication.publication_contract_json(batch)) &&
    text("model_completed_at") is Some(model_completed) &&
    @publication.trusted_clock_not_before(Some(model_completed), now) &&
    contract("retention", "result_retention_policy") is Some(retention) &&
    @publication.result_retention_available_until(retention) is Ok(until) &&
    now < until &&
    contract("receipt", "acquisition_attempt_receipt") is Some(receipt) &&
    @publication.model_lookup_receipt_interval(receipt)
    is Some((started, completed)) &&
    @publication.trusted_clock_not_before(Some(direct_completed), started) &&
    @publication.trusted_clock_not_before(Some(completed), model_completed) &&
    contract("accounting", "lookup_accounting") is Some(accounting) &&
    contract("right", "acquisition_relation") is Some(relation) &&
    contract("lookup", "lookup_evidence") is Some(evidence) &&
    contract("derivation", "derivation_evidence") is Some(derivation) &&
    contract("ordering", "ordering_evidence") is Some(order) &&
    text("input") is Some(input_body) &&
    text("source") is Some(source_body) &&
    @publication.admit_run_evidence_value(
      "source_input_logical", input_body, max_bytes, max_nodes, max_depth,
    )
    is Ok(input) &&
    @publication.admit_run_evidence_value(
      "source_evidence", source_body, max_bytes, max_nodes, max_depth,
    )
    is Ok(source) &&
    @publication.admit_model_source_observation(
      source,
      input,
      facts.source_ref,
      facts.source_contract_cid,
      authority,
      facts.source_data_policy_cid,
      started,
      completed,
    )
    is Ok(_) &&
    @publication.admit_completed_model_lookup(
      evidence,
      left.artifact,
      relation,
      identity.keys,
      batch,
      receipt,
      accounting,
      derivation,
      order,
      source,
      left.retention,
      retention,
      component.barrier.logical_cid,
      authority,
      started,
      completed,
    )
    is Some(ordering) &&
    text("rows") is Some(rows) &&
    text("schema") is Some(schema) &&
    @publication.admit_model_lookup_rows(
      relation, rows, schema, max_bytes, max_nodes, max_depth,
    )
    is Some((values, shape)) else {
    return None
  }
  guard lookup.planned_order is Some(slots) &&
    @decode.lookup_original_field(cursor, "journal") is Some(journal) &&
    @decode.array_length(journal) == Some(slots.length() * 3) else {
    return None
  }
  let saved : Array[ClientLookupOriginalBinding] = []
  for index in 0..<slots.length() {
    guard @publication.model_lookup_attempt_original(receipt, index)
      is Some((slot, _, _)) &&
      @decode.element_at(journal, index * 3) is Some(a) &&
      @decode.text(a) is Ok(activation) &&
      @decode.element_at(journal, index * 3 + 1) is Some(p) &&
      @decode.text(p) is Ok(page) &&
      @decode.element_at(journal, index * 3 + 2) is Some(r) &&
      @decode.text(r) is Ok(raw) &&
      @publication.admit_publication_contract(
        "result_retention_policy", raw, max_bytes, max_nodes, max_depth,
      )
      is Ok(raw_retention) &&
      @publication.result_retention_available_until(raw_retention)
      is Ok(raw_until) &&
      now < raw_until else {
      return None
    }
    saved.push({ slot, activation, page, raw_retention, })
  }
  Some(
    (
      model_completed,
      {
        accounting,
        receipt,
        relation,
        ordering,
        retention,
        evidence,
        input,
        source,
        authority_scope_cid: authority,
      },
      values,
      shape,
      saved,
    ),
  )
}

///|
/// These are signed bindings to existing journal records, not dispatch grants.
pub struct ClientLookupOriginalBinding {
  slot : String
  priv activation : String
  priv page : String
  raw_retention : @publication.PublicationContract
}

///|
pub fn ClientLookupOriginalBinding::matches(
  self : Self,
  activation : Bytes,
  page : Bytes,
) -> Bool {
  @sha.hex(activation) == self.activation && @sha.hex(page) == self.page
}

///|
/// No grant, request handle, source reader or mutable usage counter escapes
/// the original Read. These are the existing dependency bodies only.
pub struct ClientLookupOriginalPage {
  priv request : @publication.PublicationContract
  priv slot : @publication.PublicationContract
  priv activation : @publication.PublicationContract
  priv raw : @publication.PublicationContract
  priv retention : @publication.PublicationContract
  priv event : @publication.PublicationContract
  priv adoption : @publication.PublicationContract
  priv logical : String
  priv body : String
}

///|
pub fn ClientLookupOriginalBinding::read_page(
  self : Self,
  activation_body : Bytes,
  page_body : Bytes,
  receipt : @publication.PublicationContract,
  index : Int32,
  run : String,
  scope : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> ClientLookupOriginalPage? {
  fn fields(body : Bytes, nodes : Int32, version : String) -> @decode.Cursor? {
    guard body.length() <= max_bytes &&
      (Some(@utf8.decode(body)) catch { _ => None }) is Some(wire) &&
      @source.parse_json(wire, {
        max_input_bytes: max_bytes,
        max_nodes: nodes,
        max_depth: 2,
      })
      is Ok(node) &&
      @decode.admit(node, {
        max_nodes: nodes,
        max_depth: 2,
        max_string_bytes: max_bytes,
        max_total_string_bytes: max_bytes,
      })
      is Ok(cursor) &&
      @decode.lookup_original_field(cursor, "version") is Some(v) &&
      @decode.text(v) is Ok(same) &&
      same == version &&
      @decode.lookup_original_field(cursor, "run_definition_cid") is Some(d) &&
      @decode.text(d) is Ok(definition) &&
      definition == run &&
      @decode.lookup_original_field(cursor, "request_scope_cid") is Some(s) &&
      @decode.text(s) is Ok(subject) &&
      subject == scope else {
      return None
    }
    Some(cursor)
  }
  fn original(
    cursor : @decode.Cursor,
    key : String,
    kind : String,
  ) -> @publication.PublicationContract? {
    guard @decode.lookup_original_field(cursor, key) is Some(item) &&
      @decode.text(item) is Ok(wire) &&
      @publication.admit_publication_contract(
        kind, wire, max_bytes, max_nodes, max_depth,
      )
      is Ok(value) else {
      return None
    }
    Some(value)
  }
  guard self.matches(activation_body, page_body) &&
    fields(activation_body, 15, "actql-native-lookup-activation-original/0.1")
    is Some(a) &&
    fields(page_body, 9, "actql-native-lookup-page-original/0.1") is Some(p) &&
    original(a, "request", "native_file_lookup_request") is Some(request) &&
    original(a, "call_slot", "native_file_lookup_call_slot") is Some(slot) &&
    @publication.publication_contract_identity(slot) == self.slot &&
    original(a, "activation", "native_file_lookup_activation")
    is Some(activation) &&
    original(p, "raw", "native_file_lookup_raw_response") is Some(raw) &&
    original(p, "event", "native_file_lookup_attempt_event") is Some(event) &&
    original(p, "adoption", "native_file_lookup_adoption") is Some(adoption) &&
    @publication.model_lookup_page_original(
      receipt,
      index,
      request,
      slot,
      activation,
      raw,
      self.raw_retention,
      event,
      adoption,
    )
    is Some(logical) &&
    @decode.lookup_original_field(p, "page_value_wire") is Some(value) &&
    @decode.text(value) is Ok(body) else {
    return None
  }
  Some({
    request,
    slot,
    activation,
    raw,
    retention: self.raw_retention,
    event,
    adoption,
    logical,
    body,
  })
}

///|
/// Restore the one planned response under the current prefix. This consumes
/// no request or activation. No partially admitted input can escape on error.
pub struct ClientLookupReconstruction {
  priv lookup : ClientKeyedLookupInput
  priv completed : String
  done : ClientKeyedNativeCompletion
  priv values : @publication.CapturedEffectDependencyBody
  priv shape : @publication.CapturedEffectDependencyBody
  bindings : Array[ClientLookupOriginalBinding]
}

///|
pub fn prepare_client_model_lookup_reconstruction(
  lookup : ClientKeyedLookupInput,
  binding : String,
  wire : String,
  request : ClientRequestIdentity,
  direct_completed : String,
  now : String,
  limits : @execution.RetainedRowDecodeLimits,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientLookupReconstruction, ClientKeyedRequestIssue] {
  guard !lookup.closed &&
    lookup.input is Some(_) &&
    lookup.replayed is None &&
    lookup.planned_order is Some(order) &&
    lookup.native_started_at is None &&
    lookup.accepted == 0 &&
    lookup.completed is None &&
    lookup.native_completion is None &&
    lookup.left.attempts == 0L &&
    lookup.left.requests == 0L &&
    current() &&
    client_keyed_left_available(lookup.left) else {
    return Err(ForeignLeft)
  }
  let max_bytes = limits.max_bytes
  let max_nodes = limits.max_nodes
  let max_depth = limits.max_depth
  guard client_journal_nested_json_preflight(
      wire,
      max_input_bytes=max_bytes,
      max_nodes~,
      max_depth~,
    )
    is Some((bytes, _, nodes, depth)) &&
    fund(bytes, nodes, depth) else {
    return Err(Assembly("lookup_snapshot_capacity"))
  }
  guard admit_client_model_lookup_capture(
      lookup, binding, wire, request, direct_completed, now, max_bytes, max_nodes,
      max_depth,
    )
    is Some((completed, done, values, shape, bindings)) &&
    order.length() == bindings.length() &&
    current() else {
    return Err(ForeignLeft)
  }
  Ok({ lookup, completed, done, values, shape, bindings, })
}

///|
pub fn restore_client_model_lookup_capture(
  prepared : ClientLookupReconstruction,
  pages : Array[ClientLookupOriginalPage],
  limits : @execution.RetainedRowDecodeLimits,
  issuer : @values.ReferenceIssuer,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let { lookup, completed, done, values, shape, .. } = prepared
  guard !lookup.closed &&
    lookup.replayed is None &&
    lookup.native_completion is None &&
    lookup.completed is None &&
    lookup.input is Some(input) &&
    lookup.planned_order is Some(order) &&
    lookup.accepted == 0 &&
    lookup.left.attempts == 0L &&
    lookup.left.requests == 0L &&
    pages.length() == order.length() &&
    @publication.model_lookup_receipt_interval(done.receipt)
    is Some((_, recorded)) &&
    current() else {
    return Err(ForeignLeft)
  }
  for index, page in pages {
    guard @publication.model_lookup_page_original(
        done.receipt,
        index,
        page.request,
        page.slot,
        page.activation,
        page.raw,
        page.retention,
        page.event,
        page.adoption,
      ) ==
      Some(page.logical) else {
      return Err(ForeignLeft)
    }
  }
  let body = @publication.captured_effect_dependency_body_json(values)
  let schema = @publication.captured_effect_dependency_body_json(shape)
  match
    restore_keyed_lookup_rows(
      lookup,
      input,
      body,
      limits,
      WholeLookupIssuer(issuer),
      current,
      fund,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  lookup.replayed = Some((NativePages(pages), current, completed))
  match finish_keyed_lookup_identity_bodies(lookup) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard lookup.identity_bodies == Some((body, schema)) &&
    issue_client_keyed_lookup_observation(
      lookup,
      done.authority_scope_cid,
      recorded,
    )
    is Ok(actual) &&
    @publication.run_evidence_value_json(actual.source) ==
    @publication.run_evidence_value_json(done.source) &&
    @publication.run_evidence_value_json(actual.input) ==
    @publication.run_evidence_value_json(done.input) &&
    current() else {
    return Err(ForeignLeft)
  }
  lookup.native_completion = Some(done)
  Ok(())
}

///|
pub fn client_model_lookup_replayed_at(
  lookup : ClientKeyedLookupInput,
) -> String? {
  guard !lookup.closed &&
    lookup.native_completion is Some(_) &&
    lookup.replayed is Some((_, _, at)) else {
    return None
  }
  Some(at)
}

///|
priv enum SavedLookupReferences {
  WholeLookupIssuer(@values.ReferenceIssuer)
  CheckedRequestIssuers(@values.ReferenceIssuer)
}

///|
/// The two Lookup protocols restore their typed rows through the same
/// admission, original left fence and Content-reference issuer.
fn restore_keyed_lookup_rows(
  lookup : ClientKeyedLookupInput,
  input : @execution.AdmittedInput,
  body : String,
  limits : @execution.RetainedRowDecodeLimits,
  references : SavedLookupReferences,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let { max_bytes, max_nodes, max_depth, .. } = limits
  guard lookup.planned_order is Some(keys) else { return Err(ForeignLeft) }
  // The body has one row per distinct request. Repeated left occurrences
  // borrow that row and still count separately toward accepted left inputs.
  let response_count = keys.length()
  guard client_journal_nested_json_preflight(
      body,
      max_input_bytes=max_bytes,
      max_nodes~,
      max_depth~,
      data_keys=true,
    )
    is Some((size, _, count, height)) &&
    fund(size, count, height) else {
    return Err(Assembly("lookup_response_capacity"))
  }
  guard @source.parse_json(body, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(doc) &&
    @decode.admit(doc, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) &&
    @decode.lookup_original_field(cursor, "value") is Some(rows) &&
    @decode.array_length(rows) == Some(response_count) else {
    return Err(ForeignLeft)
  }
  for index in 0..<response_count {
    guard @decode.element_at(rows, index) is Some(row) else {
      return Err(ForeignLeft)
    }
    let issuer = match references {
      WholeLookupIssuer(issuer) => issuer
      CheckedRequestIssuers(content) => {
        guard keys.get(index).bind(rank => lookup.known.get(rank))
          is Some((_, _, Some(history))) &&
          @acquisition.keyed_row_request_field(
            history.request.request,
            "resource",
          )
          is Some({ value: @values.Reference(original), .. }) &&
          @values.reference_available(original) else {
          return Err(ForeignLeft)
        }
        let resource = @values.bind_reference_reissuer((contract, wire) => {
          if @values.reference_wire(original) == wire &&
            @values.reference_compatible(original, contract) &&
            @values.reference_available(original) &&
            current() {
            Some(original)
          } else {
            None
          }
        })
        @values.bind_reference_domains(resource, content)
      }
    }
    match @execution.append_retained_input_row(input, row, limits, issuer) {
      Ok(_) => ()
      Err(Admission(issue)) => return Err(InputCapture(issue))
      Err(Wire(_)) => return Err(ForeignLeft)
    }
  }
  guard current() && client_keyed_left_available(lookup.left) else {
    return Err(ForeignLeft)
  }
  match @execution.finish_admitted_input(input) {
    Ok(result) => lookup.completed = Some(result)
    Err(issue) => return Err(InputCapture(issue))
  }
  lookup.accepted = lookup.rows
  Ok(())
}

///|
/// The installed Row protocol retains its existing complete relation,
/// Source evidence and checked request identities in the Run Source body.
pub fn emit_client_effect_keyed_source_capture(
  lookup : ClientKeyedLookupInput,
  binding : String,
  writer : @encode.Writer,
) -> Bool raise @encode.EncodeFailure {
  guard lookup.left.composed is Some(original) &&
    original.origin is SourceEffectOrigin(parent) &&
    parent.generic is Some(state) &&
    client_effect_keyed_generic_completed(parent, lookup, state) &&
    state.completed is Some(completed) &&
    state.observed_at is Some(at) &&
    lookup.replayed is None &&
    lookup.identity_bodies is Some((rows, schema)) &&
    lookup.publication_identity is Some(requests) else {
    return false
  }
  @encode.begin_object(writer)
  for
    (name, text) in [
      ("binding", binding),
      ("barrier", parent.plan.component.barrier.logical_cid),
      ("keys", @publication.publication_contract_identity(requests.keys)),
      ("scope", @publication.publication_contract_identity(requests.scope)),
      ("observed_at", at),
      (
        "input",
        @publication.run_evidence_value_json(completed.observation.input),
      ),
      (
        "source",
        @publication.run_evidence_value_json(completed.observation.source),
      ),
      ("rows", rows),
      ("schema", schema),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, text)
  }
  @encode.end_object(writer)
  true
}

///|
/// The original Store Read authenticates the body before lending it here.
/// Rebuild the checked requests and typed right input without entering a
/// transport, then compare the recomputed schema, rows and observations.
pub fn restore_client_effect_keyed_source_capture(
  lookup : ClientKeyedLookupInput,
  binding : String,
  wire : String,
  request : ClientRequestIdentity,
  direct_completed : String,
  now : String,
  limits : @execution.RetainedRowDecodeLimits,
  content : @values.ReferenceIssuer,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard !lookup.closed &&
    lookup.replayed is None &&
    lookup.completed is None &&
    lookup.input is Some(input) &&
    lookup.accepted == 0 &&
    lookup.left.attempts == 0L &&
    lookup.left.requests == 0L &&
    lookup.native_read_profile is None &&
    lookup.left.composed is Some(original) &&
    original.origin is SourceEffectOrigin(parent) &&
    client_request_identity_relation(parent.request, request) is SameRequest &&
    client_keyed_left_available(lookup.left) &&
    current() else {
    return Err(ForeignLeft)
  }
  let { max_bytes, max_nodes, max_depth, .. } = limits
  guard client_journal_nested_json_preflight(
      wire,
      max_input_bytes=max_bytes,
      max_nodes~,
      max_depth~,
    )
    is Some((bytes, _, nodes, depth)) &&
    fund(bytes, nodes, depth) else {
    return Err(Assembly("lookup_snapshot_capacity"))
  }
  guard @source.parse_json(wire, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(document) &&
    @decode.admit(document, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "binding", "barrier", "keys", "scope", "observed_at", "input", "source", "rows",
      "schema",
    ])
    is Ok(fields) else {
    return Err(ForeignLeft)
  }
  let field = name => @decode.nonempty_text_field(fields, name)
  guard field("binding") == Some(binding) &&
    field("barrier") == Some(parent.plan.component.barrier.logical_cid) &&
    field("observed_at") is Some(at) &&
    @publication.trusted_clock_not_before(Some(direct_completed), at) &&
    @publication.trusted_clock_not_before(Some(at), now) &&
    field("rows") is Some(body) &&
    field("schema") is Some(schema) &&
    field("input") is Some(saved_input) &&
    field("source") is Some(saved_source) else {
    return Err(ForeignLeft)
  }
  match start_client_keyed_lookup_request_plan(lookup) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  for row in 0..<lookup.rows {
    guard current() else { return keyed_lookup_fail(lookup.left, ForeignLeft) }
    match prepare_client_keyed_lookup_planned_request(lookup, row) {
      Ok(_) => ()
      Err(issue) => return keyed_lookup_fail(lookup.left, issue)
    }
  }
  let effects = client_standard_effect_computation_limits().effects
  let requests = match
    finish_client_keyed_lookup_request_plan(
      lookup,
      effects.max_admission_text_bytes,
      effects.max_admission_nodes,
      effects.max_admission_depth,
    ) {
    Ok(value) => value
    Err(issue) => return keyed_lookup_fail(lookup.left, issue)
  }
  guard lookup.planned_order is Some(order) &&
    field("keys") ==
    Some(@publication.publication_contract_identity(requests.keys)) &&
    field("scope") ==
    Some(@publication.publication_contract_identity(requests.scope)) &&
    current() else {
    return keyed_lookup_fail(lookup.left, ForeignLeft)
  }
  // These two short-lived issuer wrappers coexist for one row. Their
  // reference Values are borrowed from the checked request and Store.
  guard @execution.preparation_representation_cost({
      record_headers: 7L,
      reference_slots: 10L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    controls <= 2147483647L &&
    fund(controls.to_int(), 1, 1) else {
    return Err(Assembly("lookup_response_capacity"))
  }
  match
    restore_keyed_lookup_rows(
      lookup,
      input,
      body,
      limits,
      CheckedRequestIssuers(content),
      current,
      fund,
    ) {
    Ok(_) => ()
    Err(issue) => return keyed_lookup_fail(lookup.left, issue)
  }
  lookup.replayed = Some((CapturedRows(order.length()), current, at))
  match
    finish_client_effect_keyed_generic_publication_input(
      parent,
      lookup,
      at,
      effects.max_admission_text_bytes,
      effects.max_admission_nodes,
      effects.max_admission_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return keyed_lookup_fail(lookup.left, issue)
  }
  guard lookup.identity_bodies == Some((body, schema)) &&
    parent.generic is Some(state) &&
    state.completed is Some(completed) &&
    @publication.run_evidence_value_json(completed.observation.input) ==
    saved_input &&
    @publication.run_evidence_value_json(completed.observation.source) ==
    saved_source &&
    current() else {
    return keyed_lookup_fail(lookup.left, ForeignLeft)
  }
  Ok(())
}
