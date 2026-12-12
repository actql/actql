///|
test "Target resume rejects changed bytes in an otherwise readable continuation" {
  let original = b"{\"pending_target\":0}"
  let cid = "sha256:" + @sha.hex(original)
  assert_true(
    decode_node_target_continuation(original, cid)
    is Ok("{\"pending_target\":0}"),
  )
  assert_true(
    decode_node_target_continuation(b"{\"pending_target\":1}", cid)
    is Err(Changed),
  )
}

///|
test "only an admitted Table continuation selects physical Effect capture" {
  let table =
    #|{"version":"actql-installed-effect-continuation/0.1","provider":{"version":"actql-installed-table-continuation/0.1"}}
  assert_true(node_effect_has_physical_capture(table))
  assert_false(
    node_effect_has_physical_capture(
      table.replace(
        old="actql-installed-table-continuation/0.1",
        new="actql-installed-row-continuation/0.1",
      ),
    ),
  )
  assert_false(
    node_effect_has_physical_capture(
      table.replace(
        old="actql-installed-effect-continuation/0.1",
        new="actql-other-continuation/0.1",
      ),
    ),
  )
  assert_false(
    node_effect_has_physical_capture(
      (
        #|{"version":"actql-installed-effect-continuation/0.1","provider":{"version":"actql-installed-table-continuation/0.1","version":"actql-installed-row-continuation/0.1"}}
      ),
    ),
  )
}
