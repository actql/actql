///|
extern "js" fn read_effective_account_ffi(
  destination : Bytes,
  capacity : Int32,
) -> Int32 =
  #|(destination, capacity) => {
  #|  try {
  #|    const name = process.getBuiltinModule('node:os').userInfo({encoding: 'buffer'}).username;
  #|    if (name.length <= capacity) destination.set(name);
  #|    return name.length;
  #|  } catch {
  #|    return -1;
  #|  }
  #|}
