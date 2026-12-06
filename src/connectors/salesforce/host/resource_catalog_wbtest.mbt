///|
test "peek read authorization keeps its JSON subject bytes" {
  let subject = salesforce_resource_peek_subject(
    "owner/\"è/😀\n",
    "main",
    "Account",
    ["Name", "Id"],
    50,
  )
  assert_eq(
    subject, "sha256:2b255d0a84cc5b3501d6e9bb9e1a480be3c3cdb4ae54f71f175196442e485694",
  )
}
