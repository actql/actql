///|
/// Model-only Node projection. The RelA bundle intentionally has no Model
/// dependency; its ordinary public Task reader and original bytes are intact.
#export_name("clientProgramReadMockAnswers")
pub fn client_program_read_mock_answers(
  task : @check_environment.PublicModelTaskDeclaration,
  wire : String,
  format : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_members : Int32,
  value_nodes : Int32,
  value_depth : Int32,
  value_text_bytes : Int32,
  max_entries : Int32,
  max_work : Int32,
) -> Result[@mock_model.ModelMockAnswers, @mock_model.ModelMockAnswerIssue] {
  @mock_model.read_model_mock_answer_document(task, wire, format, {
    document: { max_bytes, max_nodes, max_depth, max_members, },
    values: {
      max_nodes: value_nodes,
      max_depth: value_depth,
      max_text_bytes: value_text_bytes,
    },
    max_entries,
    max_work,
  })
}

///|
#export_name("clientProgramMockAnswerCount")
pub fn client_program_mock_answer_count(
  original : @mock_model.ModelMockAnswers,
  task : @check_environment.PublicModelTaskDeclaration,
) -> Result[Int32, @mock_model.ModelMockAnswerIssue] {
  @mock_model.model_mock_answer_count(original, task)
}

///|
#export_name("clientProgramMockAnswerDefault")
pub fn client_program_mock_answer_default(
  original : @mock_model.ModelMockAnswers,
  task : @check_environment.PublicModelTaskDeclaration,
) -> Result[@admitted.CheckedValue?, @mock_model.ModelMockAnswerIssue] {
  @mock_model.model_mock_answer_default(original, task)
}

///|
#export_name("clientProgramMockAnswerAt")
pub fn client_program_mock_answer_at(
  original : @mock_model.ModelMockAnswers,
  task : @check_environment.PublicModelTaskDeclaration,
  index : Int32,
) -> Result[(String, @admitted.CheckedValue)?, @mock_model.ModelMockAnswerIssue] {
  @mock_model.model_mock_answer_at(original, task, index)
}

///|
#export_name("clientProgramRetireMockAnswers")
pub fn client_program_retire_mock_answers(
  original : @mock_model.ModelMockAnswers,
  task : @check_environment.PublicModelTaskDeclaration,
) -> Result[Unit, @mock_model.ModelMockAnswerIssue] {
  @mock_model.retire_model_mock_answers(original, task)
}
