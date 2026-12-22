///|
test "Project file Media Type uses the last path suffix" {
  assert_eq(project_file_media_type("docs/readme.MD"), "text/markdown")
  assert_eq(project_file_media_type("rows.JSONL"), "application/x-ndjson")
  assert_eq(project_file_media_type("photo.jpeg"), "image/jpeg")
  assert_eq(
    project_file_media_type("directory.json/file"),
    "application/octet-stream",
  )
  assert_eq(
    project_file_media_type("file.constructor"),
    "application/octet-stream",
  )
  assert_eq(project_file_media_type("file."), "application/octet-stream")
}
