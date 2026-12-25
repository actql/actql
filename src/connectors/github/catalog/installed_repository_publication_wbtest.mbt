///|
test "publication retains canonical bytes and restores the same Catalog" {
  let catalog_cid = "sha256:" + "a".repeat(64)
  let origin = "https://github.example"
  let repository : GraphqlRepository = {
    database_id: 1296269L,
    node_id: "R_e\u0301",
    name_with_owner: "octocat/hello",
  }
  let bytes = installed_repository_publication_bytes(
    origin, "octocat", "hello", "github-original", catalog_cid, repository,
  )
  let expected = "{\"apiOrigin\":\"" +
    origin +
    "\",\"catalogCid\":\"" +
    catalog_cid +
    "\",\"connectorId\":\"github-original\",\"owner\":\"octocat\",\"repo\":\"hello\",\"repository\":{\"id\":1296269,\"node_id\":\"R_é\"},\"version\":\"actql-github-publication/0.1\"}"
  let wire = @utf8.decode(bytes[:])
  assert_eq(wire, expected)
  let retained = retained_publication(wire)
  let read = read_installed_repository_publication(
    retained, origin, "octocat", "hello", "github-original",
  ).unwrap()
  assert_eq(read.catalog_cid, catalog_cid)
  assert_eq(read.database_id, repository.database_id)
  assert_eq(read.node_id, "R_é")
  assert_true(
    read_installed_repository_publication(
      retained, origin, "octocat", "other", "github-original",
    )
    is Err(BindingChanged),
  )
}

///|
fn retained_publication(wire : String) -> @decode.Cursor {
  let original = @source.parse_json(wire, {
    max_input_bytes: 4096,
    max_nodes: 64,
    max_depth: 8,
  }).unwrap()
  @decode.admit(original, {
    max_nodes: 64,
    max_depth: 8,
    max_string_bytes: 4096,
    max_total_string_bytes: 4096,
  }).unwrap()
}

///|
test "saved publications refuse incomplete and mistyped repository identities" {
  let origin = "https://github.example"
  let field_sets = [
    (
      "{\"id\":1,\"node_id\":\"R_original\"}", " \"catalogCid\":\"sha256:catalog\",",
    ),
    ("{\"node_id\":\"R_original\"}", " \"catalogCid\":\"sha256:catalog\","),
    (
      "{\"id\":\"1\",\"node_id\":\"R_original\"}", " \"catalogCid\":\"sha256:catalog\",",
    ),
    ("{\"id\":1}", " \"catalogCid\":\"sha256:catalog\","),
    ("{\"id\":1,\"node_id\":1}", " \"catalogCid\":\"sha256:catalog\","),
    ("{\"id\":1,\"node_id\":\"R_original\"}", ""),
    ("{\"id\":1,\"node_id\":\"R_original\"}", " \"catalogCid\":1,"),
  ]
  for index, (repository, catalog_field) in field_sets {
    let wire =
      $|{\{catalog_field}"version":"actql-github-publication/0.1","apiOrigin":"\{origin}","owner":"octocat","repo":"hello","connectorId":"github-original","repository":\{repository},"ignored":"extra"}
    let publication = read_installed_repository_publication(
      retained_publication(wire),
      origin,
      "octocat",
      "hello",
      "github-original",
    )
    if index == 0 {
      assert_true(publication is Ok(_))
    } else {
      assert_true(publication is Err(InvalidPublication))
    }
  }
}
