///|
#export_name("startup_files_platform")
pub fn startup_files_platform(os : String, arch : String) -> String {
  @startup.node_files_platform_name(os, arch).unwrap_or("")
}
