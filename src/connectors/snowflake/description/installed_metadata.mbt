///|
pub fn read_declaration_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
) -> @rows.RowDeclarationLimits {
  { max_bytes, max_nodes, max_depth, max_views: 1, max_fields, }
}

///|
pub fn project_table_description_bodies(
  target : TableTarget,
  bodies : Array[Bytes],
  response : @response.ResponseLimits,
  limits : DescriptionLimits,
) -> Result[TableDescription, DescriptionIssue] {
  guard bodies.get(0) is Some(first) &&
    @response.project_result_set(first, response) is Ok(original) else {
    return Err(WrongDescriptionShape)
  }
  let partitions = []
  for index in 1..<bodies.length() {
    guard @response.project_partition(bodies[index], original, index, response)
      is Ok(page) else {
      return Err(ForeignPartition)
    }
    partitions.push(page)
  }
  project_table_description(target, original, partitions, limits)
}
