///|
pub suberror ApplicationJoinCapacityFailure {
  JoinCapacityPolicy(@environment.CapacityIssue)
  MissingJoinOutputCeiling(String)
}

///|
/// Host capacity material for the example's join at step zero. The selected
/// Environment policy supplies the ceiling. Main validates the witness, resolved
/// minimum, application and owner; constructing this input is not success proof.
fn join_capacity_material(
  environment : @environment.WireEnvironment,
  stage : String,
) -> @context.StageCapacityInput raise {
  let policy = @environment.capacity_policy(
    match
      @environment.read_capacity(environment, {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 30,
      }) {
      Ok(value) => value
      Err(issue) => raise JoinCapacityPolicy(issue)
    },
  )
  guard @capacity_policy.ceiling(policy, "max_relation_output_rows")
    is Some(ceiling) else {
    raise MissingJoinOutputCeiling(stage)
  }
  let host = @host.create(ceiling, {
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 30,
  }).unwrap()
  let writer = @encode.writer(10000, 1000, 30)
  @host.emit(host, writer)
  let host_text = @encode.finish(writer)
  let witness = @wire.admit(@utf8.encode(host_text), @host.cid(host), {
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 30,
  }).unwrap()
  let body = "{\"author_guard_binding\":\"absent\",\"breach\":\"fail\",\"candidates\":[" +
    host_text +
    "],\"effective_max\":" +
    @capacity_policy.ceiling_value(@host.ceiling(host)).to_string() +
    ",\"enforcement\":\"engine_atomic\",\"subject_ref\":\"join:checked-step:0:output\",\"unit\":\"rows\",\"version\":\"actql-resolved-limit/0.1\"}"
  let cid = "sha256:" + @sha.hex(@utf8.encode(body))
  let resolved = body.replace(
    old="\"subject_ref\":",
    new="\"resolved_limit_cid\":\"" + cid + "\",\"subject_ref\":",
  )
  let mixed = @wire.check_mixed_claims(
    [witness],
    [(@utf8.encode(resolved), cid)],
    {
      max_entities: 10,
      max_references: 20,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 30,
    },
  ).unwrap()
  let claims = @wire.check_mixed_program_claims(mixed, [], {
    max_witnesses: 10,
    max_references: 20,
  }).unwrap()
  let sources = @host.bind_claim_sources(claims, [policy], {
    max_entries: 10,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 30,
  }).unwrap()
  {
    stage,
    sources,
    uses: [
      @context.CapacityUse::Join(
        step=0,
        output=@wire.mixed_limit_at(mixed, 0).unwrap(),
      ),
    ],
  }
}
