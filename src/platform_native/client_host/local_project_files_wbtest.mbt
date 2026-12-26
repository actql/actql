///|
test "Project file Media Type uses the last path suffix" {
  let cases = [
    ("a.txt", "text/plain"),
    ("docs/readme.MD", "text/markdown"),
    ("a.csv", "text/csv"),
    ("a.json", "application/json"),
    ("rows.JSONL", "application/x-ndjson"),
    ("a.pdf", "application/pdf"),
    ("a.PNG", "image/png"),
    ("a.jpg", "image/jpeg"),
    ("photo.jpeg", "image/jpeg"),
    ("a.xml", "application/xml"),
    ("txt", "application/octet-stream"),
    ("directory.json/file", "application/octet-stream"),
    ("file.constructor", "application/octet-stream"),
    ("__proto__", "application/octet-stream"),
    ("file.", "application/octet-stream"),
    ("a.unknown", "application/octet-stream"),
  ]
  for case in cases {
    assert_eq(project_file_media_type(case.0), case.1)
  }
}
