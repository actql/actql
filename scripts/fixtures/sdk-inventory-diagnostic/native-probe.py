"""Read named decision points in the digest-verified one-off CLI trial."""
import gdb
import json
import os

inferior = gdb.selected_inferior()
executable = os.path.realpath(gdb.current_progspace().filename)
with open(f"/proc/{inferior.pid}/maps") as mappings:
    base, = [int(fields[0].split("-")[0], 16) for line in mappings
             if len(fields := line.split(None, 5)) == 6
             and fields[2] == "00000000" and fields[5].strip() == executable]

def record(event):
    os.write(2, ("ACTQL_TABLE111_NATIVE " + json.dumps(
        {"pid": inferior.pid, **event}) + "\n").encode())

class Observation(gdb.Breakpoint):
    def __init__(self, offset, stage, register=None):
        super().__init__(f"*{base + offset:#x}", internal=True)
        self.offset, self.stage, self.register = offset, stage, register

    def stop(self):
        event = {"stage": self.stage, "offset": hex(self.offset)}
        if self.register:
            error = int(gdb.parse_and_eval(self.register))
            # The next original instruction reads this closed discriminant.
            event["originalTag"] = int.from_bytes(inferior.read_memory(error, 4).tobytes(), "little")
        record(event)
        return False

# Fixed offsets in the verified 1a20 ELF (d3e96a1861e4…).
Observation(0x22ec8d, "stop_mock_file_effect", "$r12")
Observation(0x22f495, "stop_mock_file_effect.fallback")
Observation(0x2305a8, "stop_mock_file_effect.Execution")
Observation(0x22d45f, "proposal_unavailable.projection")
Observation(0x232a70, "proposal_unavailable.other_projection")
record({"stage": "attached"})
