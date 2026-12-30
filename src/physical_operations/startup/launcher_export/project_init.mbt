///|
extern "js" fn observed_bool(value : JsValue) -> Bool =
  #|(value) => typeof value === "boolean"

///|
extern "js" fn true_value(value : JsValue) -> Bool =
  #|(value) => value === true

///|
#export_name("nativeProjectInitNamedTemplate")
pub fn native_project_init_named_template(value : JsValue) -> Bool {
  @startup.project_init_named_template(observed_text(value))
}

///|
#export_name("nativeProjectInitSupportWire")
pub fn native_project_init_support_wire(
  explicit_host_default : JsValue,
  default_template : JsValue,
  source_free : JsValue,
  churn_risk : JsValue,
  deal_review : JsValue,
) -> String {
  if !observed_bool(default_template) ||
    !observed_bool(source_free) ||
    !observed_bool(churn_risk) ||
    !observed_bool(deal_review) {
    return ""
  }
  @startup.project_init_support_wire({
    explicit_host_default: observed_text(explicit_host_default),
    default_template: true_value(default_template),
    source_free: true_value(source_free),
    churn_risk: true_value(churn_risk),
    deal_review: true_value(deal_review),
  }).unwrap_or("")
}

///|
#export_name("nativeSelectProjectInitTemplate")
pub fn native_select_project_init_template(
  requested : String,
  explicit_host : Bool,
  explicit_host_default : String,
  default_template : Bool,
  source_free : Bool,
  churn_risk : Bool,
  deal_review : Bool,
) -> String? {
  @startup.select_project_init_template(
    {
      explicit_host_default,
      default_template,
      source_free,
      churn_risk,
      deal_review,
    },
    requested,
    explicit_host,
  )
}
