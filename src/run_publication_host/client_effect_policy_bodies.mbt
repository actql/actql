///|
/// Exact checked policy closure for the combined Result publication. Body
/// custody does not replace current Source or Effect authorization.
pub fn prepared_client_effect_publication_policy_bodies(
  value : PreparedClientEffectComputation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((Int32, Int32, Int32, Int32, Int32) -> Bool)? = None,
  retained_body_keys~ : Map[String, String]? = None,
  retain_catalog~ : Bool = true,
  before_measure~ : ((Int32, Int32) -> Bool)? = None,
) -> Result[Array[(String, String, String)], @checked.LocalDependencyBodyIssue] {
  guard prepared_client_effect_publication_data_policy_cid(value) is Some(cid) else {
    return Err(MissingDependency)
  }
  let program = @checked.effect_program_static_checked_computation(
    prepared_client_effect_computation_candidate(value),
  )
  checked_client_publication_policy_bodies(
    program,
    cid,
    max_bytes,
    max_nodes,
    max_depth,
    retain_catalog~,
    before_body~,
    before_measure~,
    retained_body_keys~,
  )
}

///|
/// Original checked Effect-free Result policy bodies, including their exact
/// Catalog references. This does not acquire data, reprepare a restored Run,
/// authorize read/egress or replace unknown provenance with public.
pub fn prepared_client_publication_policy_bodies(
  value : PreparedClientProgram,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((Int32, Int32, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[Array[(String, String, String)], @checked.LocalDependencyBodyIssue] {
  guard prepared_client_publication_data_policy_cid(value) is Some(cid) else {
    return Err(MissingDependency)
  }
  checked_client_publication_policy_bodies(
    @strategy.graph_program(value.graph),
    cid,
    max_bytes,
    max_nodes,
    max_depth,
    retain_catalog=true,
    before_body~,
  )
}

///|
fn checked_client_publication_policy_bodies(
  program : @checked.CheckedProgram,
  cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain_catalog~ : Bool = false,
  before_body~ : ((Int32, Int32, Int32, Int32, Int32) -> Bool)? = None,
  retained_body_keys~ : Map[String, String]? = None,
  admitted_body~ : ((@publication.CapturedEffectDependencyBody, Int32) -> Result[
    Unit,
    @checked.LocalDependencyBodyIssue,
  ])? = None,
  before_emit~ : ((Int32, Int32, Int32) -> Bool)? = None,
  before_catalog_emit~ : ((Int32, Int32, Int32) -> Bool)? = None,
  before_measure~ : ((Int32, Int32) -> Bool)? = None,
  current~ : (() -> Bool)? = None,
) -> Result[Array[(String, String, String)], @checked.LocalDependencyBodyIssue] {
  let mut work = Int32::min(max_nodes, 4096)
  let count = @checked.unit_count(program)
  if count > work {
    return Err(BudgetExceeded)
  }
  work -= count
  let mut selected : @checked.PublicationSourcePolicy? = None
  for unit in 0..<count {
    let publications = @checked.unit_publication_count(program, unit).unwrap_or(
      0,
    )
    if publications > work {
      return Err(BudgetExceeded)
    }
    work -= publications
    for index in 0..<publications {
      let publication = @checked.unit_publication_at(program, unit, index).unwrap()
      if @checked.publication_source_policy(publication) is Some(policy) &&
        policy.cid == cid {
        selected = Some(policy)
      }
    }
  }
  guard selected is Some(policy) else { return Err(MissingDependency) }
  checked_client_source_policy_bodies(
    program,
    policy,
    max_bytes,
    max_nodes,
    max_depth,
    work,
    retain_catalog~,
    before_body~,
    retained_body_keys~,
    admitted_body~,
    before_emit~,
    before_catalog_emit~,
    before_measure~,
    current~,
  )
}

///|
/// Preserve the exact selected policy and its response-policy originals for
/// both Result publication and an intermediate Content barrier. This neither
/// selects the final Result's policy for bytes nor grants external I/O.
fn checked_client_source_policy_bodies(
  program : @checked.CheckedProgram,
  policy : @checked.PublicationSourcePolicy,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  work : Int32,
  retain_catalog~ : Bool = false,
  retained_body_keys~ : Map[String, String]? = None,
  before_body~ : ((Int32, Int32, Int32, Int32, Int32) -> Bool)? = None,
  admitted_body~ : ((@publication.CapturedEffectDependencyBody, Int32) -> Result[
    Unit,
    @checked.LocalDependencyBodyIssue,
  ])? = None,
  before_emit~ : ((Int32, Int32, Int32) -> Bool)? = None,
  before_catalog_emit~ : ((Int32, Int32, Int32) -> Bool)? = None,
  before_measure~ : ((Int32, Int32) -> Bool)? = None,
  current~ : (() -> Bool)? = None,
) -> Result[Array[(String, String, String)], @checked.LocalDependencyBodyIssue] {
  let mut remaining_work = work
  let cid = policy.cid
  let max_bytes = @publication.captured_effect_dependency_byte_limit(max_bytes)
  let mut remaining = max_bytes
  let bodies : Array[(String, String, String)] = []
  let seen : Map[String, Bool] = Map([])
  fn retain(
    identity : String,
    live_keys : Int32,
    emitter_depth : Int32,
    emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
    receive : ((@publication.CapturedEffectDependencyBody, Int32) -> Result[
      Unit,
      @checked.LocalDependencyBodyIssue,
    ])?,
  ) -> Result[Unit, @checked.LocalDependencyBodyIssue] {
    if retained_body_keys
      .map(keys => keys.contains("data_policy\u0000" + identity))
      .unwrap_or(false) {
      return Ok(())
    }
    if seen.contains(identity) {
      return Ok(())
    }
    let (keys, largest) = if before_emit is Some(_) || before_body is Some(_) {
      if before_measure is Some(fund) {
        if !fund(live_keys, Int32::min(max_depth, emitter_depth)) {
          return Err(BudgetExceeded)
        }
        if current is Some(available) && !available() {
          return Err(ForeignBody)
        }
      }
      // Traverse this SAME checked policy emitter without allocating output.
      // Existing callers fund the measuring Writer at entry. Scoped callers
      // fund it above, then fund the exact owned body after measurement.
      let measure = @encode.construction_key_measuring_writer(
        remaining, max_nodes, max_depth,
      ) catch {
        _ => return Err(BudgetExceeded)
      }
      emit(measure) catch {
        issue => return Err(Encoding(issue))
      }
      let (shape, keys, largest) = @encode.finish_construction_key_measurement(
        measure,
      ) catch {
        issue => return Err(Encoding(issue))
      }
      let { bytes, nodes, depth, .. } = shape
      let funded = match before_emit {
        Some(prepare) => prepare(bytes, nodes, depth)
        None =>
          before_body.map_or(true, prepare => {
            prepare(bytes, nodes, depth, keys, largest)
          })
      }
      if !funded {
        return Err(BudgetExceeded)
      }
      if current is Some(available) && !available() {
        return Err(ForeignBody)
      }
      (keys, largest)
    } else {
      (0, 0)
    }
    // Only immutable wire and usage cross to the hash, parser and receiver.
    // The policy collector's own seen/selection backing stays live outside.
    let (wire, bytes, nodes, depth) = {
      let writer = @encode.writer(remaining, max_nodes, max_depth) catch {
        _ => return Err(BudgetExceeded)
      }
      emit(writer) catch {
        issue => return Err(Encoding(issue))
      }
      @encode.finish_text_usage(writer) catch {
        issue => return Err(Encoding(issue))
      }
    }
    if receive is Some(receive) {
      // Preserve the checked policy's original whole-body identity check.
      if "sha256:" + @sha.hex(@utf8.encode(wire)) != identity {
        return Err(ForeignBody)
      }
      if before_body is Some(prepare) &&
        !prepare(bytes, nodes, depth, keys, largest) {
        return Err(BudgetExceeded)
      }
      if current is Some(available) && !available() {
        return Err(ForeignBody)
      }
      let body = match
        @publication.admit_captured_effect_dependency_body(
          "data_policy",
          Some(identity),
          wire,
          remaining,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(_) => return Err(ForeignBody)
      }
      match receive(body, bytes) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      remaining -= bytes
      seen[identity] = true
      return Ok(())
    }
    let bytes = @utf8.encode(wire)
    if "sha256:" + @sha.hex(bytes) != identity {
      return Err(ForeignBody)
    }
    remaining -= bytes.length()
    bodies.push(("data_policy", identity, wire))
    seen[identity] = true
    Ok(())
  }
  match
    retain(
      cid,
      5,
      2,
      writer => @checked.emit_publication_source_policy(policy, writer),
      admitted_body,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let sources = @checked.publication_policy_source_count(policy)
  if sources > remaining_work {
    return Err(BudgetExceeded)
  }
  if retain_catalog {
    remaining_work -= sources
  }
  for index in 0..<sources {
    let source = @checked.source_execution_subject(
      @checked.publication_policy_source_at(policy, index).unwrap(),
    )
    match
      retain(
        source.response_policy_cid,
        6,
        1,
        writer => {
          @checked.emit_source_response_policy(source.response_policy, writer)
        },
        admitted_body,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    if retain_catalog {
      // The existing policy codec distinguishes whole-body checked identities
      // from self-excluding Catalog identities. Never rehash a Catalog body as
      // a checked policy or resolve these references from current Host input.
      let source_policy = @environment.source_view_data_policy(
        source.response_policy.authoritative,
      )
      let references = [
        (
          "data_policy",
          @environment.contract_identity(
            @environment.data_policy_envelope(source_policy),
          ).2,
        ),
        (
          "source_view_contract",
          @acquisition.selected_cid(source.response_policy.source),
        ),
      ]
      if references.length() > remaining_work {
        return Err(BudgetExceeded)
      }
      remaining_work -= references.length()
      for (kind, identity) in references {
        if retained_body_keys
          .map(keys => keys.contains(kind + "\u0000" + identity))
          .unwrap_or(false) {
          continue
        }
        if seen.contains(identity) {
          guard bodies.iter().find_first(body => body.1 == identity)
            is Some(body) &&
            body.0 == kind else {
            return Err(ForeignBody)
          }
          continue
        }
        if admitted_body is Some(receive) {
          let (body, bytes) = match
            capture_checked_client_catalog_dependency(
              program,
              source.stage,
              kind,
              identity,
              remaining,
              max_nodes,
              max_depth,
              before_body,
              before_emit=before_catalog_emit,
              current~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          match receive(body, bytes) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          remaining -= bytes
          seen[identity] = true
          continue
        }
        let original = match
          @checked.checked_local_catalog_dependency_body(
            program,
            source.stage,
            kind,
            identity,
            remaining,
            max_nodes,
            max_depth,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let body = @checked.checked_local_dependency_body_json(original)
        match
          @publication.admit_captured_effect_dependency_body(
            kind,
            Some(identity),
            body,
            remaining,
            max_nodes,
            max_depth,
          ) {
          Ok(_) => ()
          Err(_) => return Err(ForeignBody)
        }
        remaining -= @utf8.encode(body).length()
        bodies.push((kind, identity, body))
        seen[identity] = true
      }
    }
  }
  // Filtered contributions and admitted-body handoffs reuse originals on the
  // enclosing collector. They are not standalone closures; that caller
  // validates the complete graph.
  // Complete legacy projections retain their original self-contained check.
  if retain_catalog && retained_body_keys is None && admitted_body is None {
    let admitted : Array[@publication.CapturedEffectDependencyBody] = []
    for (kind, identity, wire) in bodies {
      match
        @publication.admit_captured_effect_dependency_body(
          kind,
          Some(identity),
          wire,
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(body) => admitted.push(body)
        Err(_) => return Err(ForeignBody)
      }
    }
    match
      @publication.validate_captured_effect_dependency_bodies(
        admitted,
        [admitted[0]],
        0,
        {
          max_entries: Int32::min(max_nodes, 4096),
          max_total_bytes: max_bytes,
          // The dependency graph keeps its own existing depth ceiling.
          max_depth: Int32::min(max_depth, 64),
          max_references: Int32::min(max_nodes, 4096),
        },
      ) {
      Ok(_) => ()
      Err(@publication.MissingDependency) => return Err(MissingDependency)
      Err(
        @publication.InvalidLimits
        | @publication.EntryLimit
        | @publication.ByteLimit
        | @publication.ReferenceLimit
        | @publication.DepthLimit,
      ) => return Err(BudgetExceeded)
      Err(_) => return Err(ForeignBody)
    }
  }
  Ok(bodies)
}

///|
/// Source-free outputs require the installed Host's admitted original. Source
/// outputs keep their exact checked closure. Missing originals are refused,
/// never synthesized from a CID or copied from unrelated installations.
pub fn client_compiled_run_publication_policy_bodies(
  value : ClientCompiledRun,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Array[(String, String, String)], @checked.LocalDependencyBodyIssue] {
  if value.compilation is Effects(_) {
    return Err(ForeignBody)
  }
  if prepared_client_has_checked_sources(value.owner) {
    return prepared_client_publication_policy_bodies(
      value.owner,
      max_bytes,
      max_nodes,
      max_depth,
    )
  }
  guard value.source_free_result_policy is Some(body) else {
    return Err(MissingDependency)
  }
  let cid = @publication.captured_effect_dependency_body_cid(body)
  let wire = @publication.captured_effect_dependency_body_json(body)
  match
    admit_source_free_result_policy_body(
      cid, wire, max_bytes, max_nodes, max_depth,
    ) {
    Ok(_) => Ok([("data_policy", cid, wire)])
    Err(_) => Err(BudgetExceeded)
  }
}

///|
/// One existing checked Catalog constructor followed by one strict dependency
/// admission. The caller has funded fixed/depth controls; its SAME callback
/// covers constructor and parser peaks before either operation. Nothing here
/// issues execution, access, Store custody or a physical cleanup receipt.
fn capture_checked_client_catalog_dependency(
  program : @checked.CheckedProgram,
  stage : Int32,
  kind : String,
  identity : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((Int32, Int32, Int32, Int32, Int32) -> Bool)?,
  before_emit~ : ((Int32, Int32, Int32) -> Bool)? = None,
  current~ : (() -> Bool)? = None,
) -> Result[
  (@publication.CapturedEffectDependencyBody, Int32),
  @checked.LocalDependencyBodyIssue,
] {
  let mut bytes = 0
  let mut nodes = 0
  let mut depth = 0
  let mut keys = 0
  let mut largest = 0
  let mut lost_current = false
  let original = match
    @checked.checked_local_catalog_dependency_body(
      program,
      stage,
      kind,
      identity,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=Some((b, n, d, k, m) => {
        bytes = b
        nodes = n
        depth = d
        keys = k
        largest = m
        let funded = match before_emit {
          Some(prepare) => prepare(b, n, d)
          None => before_body.map_or(true, prepare => prepare(b, n, d, k, m))
        }
        if !funded {
          return false
        }
        if current is Some(available) && !available() {
          lost_current = true
          return false
        }
        true
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(if lost_current { ForeignBody } else { issue })
  }
  if before_body is Some(prepare) &&
    !prepare(bytes, nodes, depth, keys, largest) {
    return Err(BudgetExceeded)
  }
  if current is Some(available) && !available() {
    return Err(ForeignBody)
  }
  let wire = @checked.checked_local_dependency_body_json(original)
  match
    @publication.admit_captured_effect_dependency_body(
      kind,
      Some(identity),
      wire,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(body) => Ok((body, bytes))
    Err(_) => Err(ForeignBody)
  }
}
