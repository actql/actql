///|
test "single Relation constructor quote follows original geometry not output ceilings" {
  let view = saved_relation_view()
  let quote = fn(limits) {
    single_relation_declaration_construction_inventory(
      view.schema_wire.length(),
      12,
      2,
      2,
      1,
      4,
      15,
      11,
      limits,
    ).unwrap()
  }
  let first = quote(declaration_limits)
  let larger = quote({
    ..declaration_limits,
    max_bytes: declaration_limits.max_bytes + 1,
  })
  assert_true(first == larger)
  assert_true(first.record_headers > 0L)
  let original = generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [{ ..view, resource_kind: "relation", }],
    declaration_limits,
  ).unwrap()
  assert_eq(original.views.length(), 1)
}

///|
test "single Relation construction refuses invalid and overflowing geometry" {
  assert_true(
    single_relation_declaration_construction_inventory(
      -1, 1, 1, 2, 1, 4, 7, 11, declaration_limits,
    )
    is None,
  )
  assert_true(
    single_relation_declaration_construction_inventory(
      100, 10, 1, 2, 1, 2147483647, 2147483647, 2147483647, declaration_limits,
    )
    is None,
  )
  assert_true(
    single_relation_declaration_construction_inventory(
      100,
      10,
      1,
      2,
      1,
      4,
      7,
      11,
      { ..declaration_limits, max_nodes: 0, },
    )
    is None,
  )
}

///|
test "single Relation quote funds fixed nonempty facts and writer refusal prefix" {
  let absent = single_relation_declaration_construction_inventory(
    100, 10, 1, 2, 1, 4, 7, 11, declaration_limits,
  ).unwrap()
  let facts = single_relation_declaration_construction_inventory(
    100, 10, 1, 47, 5, 4, 7, 11, declaration_limits,
  ).unwrap()
  assert_true(facts.owned_utf16_units > absent.owned_utf16_units)
  let refused = single_relation_declaration_construction_inventory(
    100,
    10,
    1,
    47,
    5,
    4,
    7,
    11,
    { ..declaration_limits, max_bytes: 1, max_nodes: 1, },
  ).unwrap()
  assert_true(refused.record_headers > 0L)
}

///|
test "funded typed views reuse the catalog bounds and require the original construction funding" {
  let first = saved_relation_view()
  let views = [first, { ..first, resource: "another", }]
  let expected = generate_relation_row_declaration(
    "content-fixture", "fixture", "fixture/0.1", views, relation_restore_limits,
  ).unwrap()
  let quotes : Array[@execution.PreparationRepresentationUnits] = []
  let prepare = (quote : @execution.PreparationRepresentationUnits) => {
    quotes.push(quote)
    Ok(())
  }
  let actual = generate_funded_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    views,
    prepare,
    _ => "invalid",
  ).unwrap()
  assert_eq(actual.catalog_cid, expected.catalog_cid)
  assert_eq(actual.view_bodies, expected.view_bodies)
  assert_eq(quotes.length(), 2)
  assert_true(quotes[1].owned_wire_bytes > 0L)
  let rejected = generate_funded_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    views,
    quote => {
      if quote == quotes[0] {
        Ok(())
      } else {
        Err("original Read exhausted")
      }
    },
    _ => "invalid",
  )
  assert_true(rejected is Err("original Read exhausted"))
}
