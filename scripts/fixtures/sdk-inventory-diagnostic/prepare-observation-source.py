"""Stage scalar-only inventory probes in a disposable checkout of E's projection."""
import re
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
projection = "1ed7c5b67187f12eb19cbf2f42e334390ceead48"
assert subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip() == projection
assert not subprocess.check_output(["git", "status", "--porcelain"], cwd=root)
local = root / "src/client_local_host"
host = root / "src/platform_native/client_host"

def replace_once(text, original, changed):
    assert text.count(original) == 1, original
    return text.replace(original, changed, 1)

path = host / "local_effect_preview_dependencies.mbt"
text = path.read_text()
start = text.index("pub fn NativeLocalEffectPreview::prepare_direct_effect_dependencies(")
end = text.index("\n///|", start)
body = text[start:end]
guard = "raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable"
assert body.count(guard) == 12
lines = body.splitlines(keepends=True)
line_offset = text[:start].count("\n") + 1
for index, line in enumerate(lines):
    if guard in line:
        indent = line[:len(line) - len(line.lstrip())]
        lines[index] = indent + (
            '@local.inventory_decision_probe({"stage": "guard-L' + str(line_offset + index) +
            '", "closedType": "DependencyInventoryUnavailable"})\n'
        ) + line
body = "".join(lines)

original = "      report(Managed(issue))\n      raise NativeLocalEffectPreviewIssue::"
def probe_before_report(tail, probe):
    global body
    expected = original + tail
    body = replace_once(body, expected, probe + expected)

probe_before_report("DependencyReservationUnavailable", """      @local.inventory_decision_probe({
        "stage": "initial_reservation",
        "closedType": "DependencyReservationUnavailable",
        "managed": native_local_effect_dependency_inventory_detail(issue),
      })
""")
probe_before_report("DependencyInventoryPreparation(issue)", """      let (retained, execution) = @local.inventory_probe_ledger_remaining(run)
      @local.inventory_decision_probe({
        "stage": "final_prepare",
        "closedType": "DependencyInventoryPreparation",
        "managed": native_local_effect_dependency_inventory_detail(issue),
        "entries": Json::number(entries.to_double()),
        "wires": Json::number(wires.length().to_double()),
        "roots": Json::number(roots.length().to_double()),
        "retainedRemaining": Json::number(retained.to_double()),
        "executionRemaining": Json::number(execution.to_double()),
      })
""")
path.write_text(text[:start] + body + text[end:])

path = local / "installed_effect_dependency_group.mbt"
text = path.read_text()
a = text.index("@publication.prepare_captured_effect_dependency_inventory(")
b = text.index("    }) {", a)
segment = replace_once(text[a:b], "        Err(_) => Err(Unsupported)", """        Err(issue) => {
          let name = match issue {
            InvalidLimits => "InvalidLimits"
            EntryLimit => "EntryLimit"
            ByteLimit => "ByteLimit"
            ReferenceLimit => "ReferenceLimit"
            DepthLimit => "DepthLimit"
            DuplicateIdentity => "DuplicateIdentity"
            MissingDependency => "MissingDependency"
            WrongDependencyKind => "WrongDependencyKind"
            DependencyCycle => "DependencyCycle"
            UnusedDependency => "UnusedDependency"
            InvalidBody => "InvalidBody"
          }
          inventory_decision_probe({"stage": "dependency_graph", "closedType": name})
          Err(Unsupported)
        }""")
path.write_text(text[:a] + segment + text[b:])

path = local / "moon.pkg"
path.write_text(replace_once(path.read_text(), "options(\n", 'options(\n  "native-stub": ["inventory_diagnostic_only.c"],\n'))
(local / "inventory_diagnostic_only.c").write_text('''#include <stdint.h>
#include <unistd.h>
#include "moonbit.h"

MOONBIT_FFI_EXPORT void actql_inventory_diagnostic_only(
    moonbit_bytes_t wire, int32_t length) {
  (void)write(STDERR_FILENO, wire, (size_t)length);
}
''')
(local / "inventory_diagnostic_only.mbt").write_text('''///|
pub fn inventory_probe_ledger_remaining(owner : ClientInstalledManagedRun) -> (Int64, Int64) {
  guard owner.ledger is Some(ledger) else { return (-1L, -1L) }
  let limits = @resources.ledger_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  (
    limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes,
    limits.execution_bytes - usage.reserved_execution_bytes,
  )
}

///|
#cfg(target="native")
#borrow(bytes)
extern "C" fn inventory_decision_native(
  bytes : Bytes, length : Int32,
) -> Unit = "actql_inventory_diagnostic_only"

///|
#cfg(target="native")
pub fn inventory_decision_probe(event : Json) -> Unit {
  let bytes = @utf8.encode("ACTQL_EFFECT_INVENTORY_DIAGNOSTIC " + event.stringify() + "\\n")
  inventory_decision_native(bytes, bytes.length())
}

///|
#cfg(target="js")
extern "js" fn inventory_decision_js(wire : String) -> Unit =
  #|(wire) => { Object.freeze({actqlInventoryDiagnostic:wire}); }

///|
#cfg(target="js")
pub fn inventory_decision_probe(event : Json) -> Unit {
  inventory_decision_js(event.stringify())
}

///|
#cfg(not(any(target="native", target="js")))
pub fn inventory_decision_probe(_event : Json) -> Unit {
  ()
}
''')
print("Staged only the inventory decision recorder on the fixed projection base.")
