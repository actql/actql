///|
extern "js" fn throw_legacy_submit_error(code : String) -> Unit = "code => {throw Object.assign(new Error(code), {code});}"

///|
extern "js" fn legacy_preparation_present(prepared : JsonData) -> Bool = "prepared => prepared !== undefined"

///|
fn enforce_legacy_submit_boundary(
  boundary : @client.LegacySubmitBoundary,
) -> Unit {
  if @client.check_legacy_submit_boundary(boundary) is Some(issue) {
    throw_legacy_submit_error(issue.code())
  }
}

///|
#export_name("checkLegacySubmitProfile")
pub fn check_legacy_submit_profile(profile : String?) -> Unit {
  enforce_legacy_submit_boundary(BeforePreparation(profile))
}

///|
#export_name("checkLegacySubmitPreparation")
pub fn check_legacy_submit_preparation(
  required : Bool,
  prepared : JsonData,
) -> Unit {
  enforce_legacy_submit_boundary(
    BeforeAdmission(required, legacy_preparation_present(prepared)),
  )
}

///|
#export_name("acceptLegacySubmitReply")
pub fn accept_legacy_submit_reply(
  reply : JsonData,
  validate : (JsonData) -> Bool,
) -> JsonData {
  enforce_legacy_submit_boundary(AfterAdmission(validate(reply)))
  reply
}
