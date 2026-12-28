///|
// Adapt the closed Catalog file-write forms. Common checks the
// complete original Relation and every sibling write specification.
pub fn local_project_mock_write_declarations(
  entry : Json,
  declaration : @rows.RowDeclaration,
) -> Result[Array[LocalProjectMockWriteDeclaration], @rows.RowMappingIssue] {
  @rows.prepare_project_file_mock_write_declarations(entry, declaration)
}
