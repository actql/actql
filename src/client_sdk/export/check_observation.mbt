///|
#export_name("checkObservationInputsMatch")
pub fn check_observation_inputs_match(
  expected_scope : String,
  report : JsonData,
  prepare_submitted : () -> Int32,
  submitted : (String) -> JsonData,
) -> Bool {
  let documents = report.field("inputs")
  @client.check_observation_inputs_match(
    expected_scope,
    report.field("scope").field("kind").as_text(),
    documents.length().to_int(),
    prepare_submitted,
    index => {
      let document = documents.element(index)
      (
        document.field("document_id").as_text(),
        document.field("kind").as_text(),
        document.field("byte_length").as_number(),
      )
    },
    name => {
      let original = submitted(name)
      if original.absent() {
        None
      } else {
        Some(
          (
            original.field("kind").as_text(),
            original.field("bytes").as_number(),
          ),
        )
      }
    },
  )
}
