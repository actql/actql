///|
#derive(Eq, Debug)
pub(all) enum ClientPublicationLimitSetIssue {
  InvalidLimit
  BudgetExceeded
  CheckedLimit(ClientPublicationLimitIssue)
  DuplicateCheckedLimit
  UnexpectedLimit
  DuplicateLimit
  MissingLimit
}

///|
/// Check every Result publication limit against its canonical checked body.
/// A saved Plan limit is an identity artifact, so reserialized or altered
/// bytes do not replace the body's canonical encoding and self CID.
pub fn admit_prepared_client_publication_limit_set(
  value : PreparedClientProgram,
  bodies : Array[String],
  max_limits : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientPublicationLimitSetIssue] {
  if max_limits <= 0 || max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimit)
  }
  if bodies.length() > max_limits {
    return Err(BudgetExceeded)
  }
  let program = @strategy.graph_program(value.graph)
  let expected : Array[String] = []
  for unit in 0..<@checked.unit_count(program) {
    guard @checked.unit_publication_count(program, unit) is Some(count) else {
      return Err(CheckedLimit(MissingPublication))
    }
    for index in 0..<count {
      guard @checked.unit_publication_at(program, unit, index)
        is Some(publication) else {
        return Err(CheckedLimit(MissingPublication))
      }
      for scope in [Rows, Bytes] {
        if client_publication_limit_claim(publication, scope) is None {
          continue
        }
        if expected.length() >= max_limits {
          return Err(BudgetExceeded)
        }
        let body = match
          emit_prepared_client_publication_limit(
            value, unit, index, scope, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(body) => body
          Err(issue) => return Err(CheckedLimit(issue))
        }
        if expected.contains(body) {
          return Err(DuplicateCheckedLimit)
        }
        expected.push(body)
      }
    }
  }
  let seen : Array[String] = []
  for body in bodies {
    if !expected.contains(body) {
      return Err(UnexpectedLimit)
    }
    if seen.contains(body) {
      return Err(DuplicateLimit)
    }
    seen.push(body)
  }
  if seen.length() != expected.length() {
    return Err(MissingLimit)
  }
  Ok(())
}

///|
#derive(Eq, Debug)
pub(all) enum ClientPublicationPlanFactIssue {
  Limits(ClientPublicationLimitSetIssue)
  Bindings(ClientPublicationBindingSetIssue)
}

///|
/// Owner-issued Result publication material for a private Executable Plan.
/// The arrays are complete for checked Result ports, not the complete Plan.
pub struct ClientPublicationPlanFacts {
  limits : Array[String]
  bindings : Array[String]
  entries : Array[String]
}

///|
pub fn client_publication_plan_fact_limits(
  value : ClientPublicationPlanFacts,
) -> Array[String] {
  value.limits.copy()
}

///|
pub fn client_publication_plan_fact_bindings(
  value : ClientPublicationPlanFacts,
) -> Array[String] {
  value.bindings.copy()
}

///|
/// Canonical resolved-limit entries for the Executable Plan fact union.
/// Fixed laws and Contract facts must still be issued by their own owners.
pub fn client_publication_plan_fact_entries(
  value : ClientPublicationPlanFacts,
) -> Array[String] {
  value.entries.copy()
}

///|
/// Issue the complete checked Result-publication portion of private Plan
/// material from one prepared Program. Other Plan facts and Host authority
/// remain independent requirements before a Run may be accepted.
pub fn issue_prepared_client_publication_plan_facts(
  value : PreparedClientProgram,
  max_facts : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientPublicationPlanFacts, ClientPublicationPlanFactIssue] {
  if max_facts <= 0 || max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(Limits(InvalidLimit))
  }
  let program = @strategy.graph_program(value.graph)
  let limits : Array[String] = []
  let bindings : Array[String] = []
  let entries : Array[String] = []
  let binding_fields : Array[ClientPublicationBindingFields?] = []
  for unit in 0..<@checked.unit_count(program) {
    guard @checked.unit_publication_count(program, unit) is Some(count) else {
      return Err(Limits(CheckedLimit(MissingPublication)))
    }
    for index in 0..<count {
      guard @checked.unit_publication_at(program, unit, index)
        is Some(publication) else {
        return Err(Limits(CheckedLimit(MissingPublication)))
      }
      for scope in [Rows, Bytes] {
        if client_publication_limit_claim(publication, scope) is None {
          continue
        }
        if limits.length() >= max_facts {
          return Err(Limits(BudgetExceeded))
        }
        let limit = match
          emit_prepared_client_publication_limit(
            value, unit, index, scope, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(body) => body
          Err(issue) => return Err(Limits(CheckedLimit(issue)))
        }
        let (binding, fields) = match
          emit_client_publication_binding_material(
            value, unit, index, scope, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(body) => body
          Err(issue) => return Err(Bindings(CheckedBinding(issue)))
        }
        let entry = "{\"kind\":\"" +
          client_publication_limit_fact_kind() +
          "\",\"value\":" +
          limit +
          "}"
        if @utf8.encode(entry).length() > max_wire_bytes {
          return Err(Limits(BudgetExceeded))
        }
        limits.push(limit)
        bindings.push(binding)
        binding_fields.push(fields)
        entries.push(entry)
      }
    }
  }
  // The complete inventory was just emitted from these same checked ports.
  // Preserve limit-before-binding refusal order without regenerating expected
  // wires or parsing the issuer's own field copies through the saved reader.
  let seen_limits : Map[String, Unit] = Map([])
  for limit in limits {
    if seen_limits.contains(limit) {
      return Err(Limits(DuplicateCheckedLimit))
    }
    seen_limits[limit] = ()
  }
  let seen_bindings : Map[String, Unit] = Map([])
  for fields in binding_fields {
    guard fields is Some(fields) else {
      return Err(Bindings(CheckedBinding(Encoding)))
    }
    if seen_bindings.contains(fields.binding_cid) {
      return Err(Bindings(CheckedBinding(MismatchedCheckedLimit)))
    }
    seen_bindings[fields.binding_cid] = ()
  }
  Ok({ limits, bindings, entries, })
}

///|
#derive(Eq, Debug)
pub(all) enum ClientPublicationFactEntryIssue {
  BudgetExceeded
  CheckedFacts(ClientPublicationPlanFactIssue)
  UnexpectedEntry
  DuplicateEntry
  MissingEntry
}

///|
/// Validate the saved Executable Plan's Result-publication fact entries
/// against the checked owner. This covers only this subset of Plan facts.
pub fn admit_prepared_client_publication_fact_entries(
  value : PreparedClientProgram,
  bodies : Array[String],
  max_facts : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientPublicationFactEntryIssue] {
  if bodies.length() > max_facts {
    return Err(BudgetExceeded)
  }
  let expected = match
    issue_prepared_client_publication_plan_facts(
      value, max_facts, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(facts) => facts.entries
    Err(issue) => return Err(CheckedFacts(issue))
  }
  let seen : Array[String] = []
  for body in bodies {
    if @utf8.encode(body).length() > max_wire_bytes {
      return Err(BudgetExceeded)
    }
    if !expected.contains(body) {
      return Err(UnexpectedEntry)
    }
    if seen.contains(body) {
      return Err(DuplicateEntry)
    }
    seen.push(body)
  }
  if seen.length() != expected.length() {
    return Err(MissingEntry)
  }
  Ok(())
}

///|
/// Admit the complete checked Result-publication portion of private Plan
/// facts. This does not admit unrelated executable limits or the Plan itself.
pub fn admit_prepared_client_publication_plan_facts(
  value : PreparedClientProgram,
  limits : Array[String],
  bindings : Array[String],
  max_facts : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientPublicationPlanFactIssue] {
  match
    admit_prepared_client_publication_limit_set(
      value, limits, max_facts, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Limits(issue))
  }
  admit_prepared_client_publication_binding_set(
    value, bindings, max_facts, max_wire_bytes, max_nodes, max_depth,
  ).map_err(issue => Bindings(issue))
}
