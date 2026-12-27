///|
test "the original Catalog loan retains the wire and downstream limits" {
  let wire = keyed_sourceview_environment()
  let enable = wire => {
    checking_environment(wire, { text_time: false, veca: false, }, {
      rela: true,
      sga: false,
      tea: false,
      calendar: false,
      text_rank: false,
    })
  }
  let environment = enable(wire)
  let ordinary : SourceCatalogLimits = {
    max_work: 10000000,
    max_bytes: 1048576,
    max_nodes: 65536,
    max_depth: 64,
  }
  let bounds : @environment.Limits = {
    max_bytes: 1048576,
    max_nodes: 16384,
    max_depth: 32,
    max_members: 32768,
  }
  let registry = @environment.check_contract_registry(wire, bounds).unwrap()
  let contents = @environment.check_catalog_contents(registry, bounds).unwrap()
  let retained = prepare_source_catalog_with_original_contents(
    environment, ordinary, contents,
  )
  assert_true(physical_equal(source_catalog_owner(retained), environment))
  assert_true(
    physical_equal(
      @environment.reference_contents(retained.references),
      contents,
    ),
  )
  let foreign = enable(keyed_sourceview_environment())
  assert_eq(
    checking_environment_cid(foreign),
    checking_environment_cid(environment),
  )
  assert_true(
    (Ok(
      prepare_source_catalog_with_original_contents(foreign, ordinary, contents),
    ) catch {
      issue => Err(issue)
    })
    is Err(ForeignPreparedCatalog),
  )
  for
    short in [
      { ..ordinary, max_work: 1, },
      { ..ordinary, max_bytes: 0, max_nodes: 0, },
    ] {
    let refused = try {
      ignore(
        prepare_source_catalog_with_original_contents(
          environment, short, contents,
        ),
      )
      false
    } catch {
      _ => true
    }
    assert_true(refused)
  }
}
