///|
fn verify_node_values_execution_owner(
  dispatch : ClientLocalNodeValuesStartStep,
  claim : ClientLocalNodeValuesStartStep,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Unit raise {
  let owner : ClientLocalExecutionOwnerOriginal = {
    token: "00000000-0000-0000-0000-000000000001",
    anchor_identity: "00000000-0000-0000-0000-000000000002",
    anchor_device: "12345678901234567890123456789012",
    anchor_inode: "18446744073709551615",
  }
  assert_true(
    prepare_client_local_node_values_execution_owner_receipt(dispatch, owner)
    is Err(InvalidOriginal),
  )
  let retained = prepare_client_local_node_values_execution_owner_receipt(
    claim, owner,
  ).unwrap()
  let (key, body) = client_local_node_values_execution_owner_row(retained)
  let (_, run, _) = client_local_node_values_start_step_rows(claim)
  assert_eq(key.namespace_name, "client_local_execution_owners")
  assert_eq(key.key, run.key)
  let row : ClientJournalPhysicalRow = { key: key.key, revision: 0L, body, }
  let reopened = admit_client_local_node_values_execution_owner_receipt(
    request, definition, row,
  ).unwrap()
  assert_eq(client_local_node_values_execution_owner_row(reopened).1, body)
  assert_true(
    admit_client_local_node_values_execution_owner_receipt(
      request,
      definition,
      { ..row, revision: 1L, },
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    admit_client_local_node_values_execution_owner_receipt(
      request,
      definition,
      { ..row, key: row.key + "-other", },
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    admit_client_local_node_values_execution_owner_receipt(
      request,
      definition,
      { ..row, body: Bytes::makei(body.length(), _ => 65), },
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    prepare_client_local_node_values_execution_owner_receipt(claim, {
      ..owner,
      token: "00000000-0000-0000-0000-00000000000A",
    })
    is Err(InvalidOriginal),
  )
  assert_true(
    prepare_client_local_node_values_execution_owner_receipt(claim, {
      ..owner,
      anchor_device: owner.anchor_device + "1",
    })
    is Err(InvalidOriginal),
  )
  let original = client_local_node_values_execution_owner_original(reopened)
  assert_eq(original.token, owner.token)
  assert_eq(original.anchor_identity, owner.anchor_identity)
  assert_eq(original.anchor_device, owner.anchor_device)
  assert_eq(original.anchor_inode, owner.anchor_inode)
}
