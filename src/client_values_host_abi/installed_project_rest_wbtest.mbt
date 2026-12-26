///|
extern "js" fn test_sdk_rest_decoder_selection(
  connection : String,
  receive : (InstalledRestPageDecoder) -> Unit,
) -> Unit =
  #|(connection, receive) => {
  #|  if (connection === "dock") receive((rows, returnRows) => {
  #|    if (rows === "[]") returnRows('[{"id":"transformed"}]');
  #|  });
  #|}

///|
test "SDK REST ABI admits only a selected decoder and its returned rows" {
  assert_true(
    select_installed_rest_decoder(test_sdk_rest_decoder_selection, "other")
    is None,
  )
  let decoder = select_installed_rest_decoder(
    test_sdk_rest_decoder_selection, "dock",
  ).unwrap()
  assert_eq(decoder("[]"), Some("[{\"id\":\"transformed\"}]"))
  assert_true(decoder("[{}]") is None)
}
