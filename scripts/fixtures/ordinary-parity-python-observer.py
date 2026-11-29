"""Structural observation of the original installed CPython workload."""

from collections import Counter, defaultdict
from contextlib import contextmanager
from hashlib import sha256
import os
from pathlib import Path
import sqlite3
import sys
import sysconfig
from types import CodeType


OWNERS = {
    "_local_core": {
        "LocalCore._call": "guest_export",
        "LocalCore._observation_import.<locals>.invoke": "host_import",
    },
    "_local_storage_physical": {"_TrackedSQLiteConnection.execute": "sqlite_owner_execute"},
    "_local_host_binding": {
        "OriginalHostBinding.inspect_reader": "reader_current",
        "OriginalHostBinding._physical_current": "physical_host_current",
        "OriginalHostBinding._adoption_inventory": "adoption_inventory",
        "OriginalHostBinding._settings_inventory": "settings_inventory",
    },
    "_local_host_files": {"LocalHostFiles._observe_current_files": "current_file_group"},
    "_local_files": {
        "LocalFileRoot._observe_originals": "original_file_group",
        "LocalFileRoot.observe_completed_reader": "completed_file_reader",
        "LocalFileRoot._validate_original_member": "original_file_member",
    },
}
DISK_METHODS = frozenset(("open", "close", "stat", "lstat", "fstat", "pread", "pwrite",
                          "read", "write", "fsync", "fdatasync", "replace", "rename", "unlink", "mkdir", "scandir"))
SQLITE_METHODS = frozenset(("execute", "executemany", "executescript", "commit", "rollback",
                            "fetchone", "fetchmany", "fetchall", "close"))


def code_objects(code):
    yield code
    for child in code.co_consts:
        if isinstance(child, CodeType):
            yield from code_objects(child)


def sql_kind(value):
    if not isinstance(value, str) or not value.strip():
        return "unclassified"
    keyword = value.split(None, 1)[0].upper()
    if keyword == "SELECT":
        return "read"
    if keyword in ("INSERT", "UPDATE", "DELETE", "REPLACE"):
        return "write"
    if keyword == "PRAGMA":
        return "pragma"
    if keyword in ("BEGIN", "COMMIT", "ROLLBACK", "SAVEPOINT", "RELEASE"):
        return "transaction_control"
    if keyword in ("CREATE", "DROP", "ALTER"):
        return "schema"
    return "unclassified"


class InstalledPythonObservation:
    def __init__(self):
        self.root = Path(sysconfig.get_path("purelib")).resolve() / "actql_sdk"
        self.phase = None
        self.counters = defaultdict(Counter)
        self.sites = {}
        self.members = {}
        self.failure = False
        self.code = {}
        self.member_code = {}
        self.admitted_code = {}
        self.method_watch = {}
        self.monitor = getattr(sys, "monitoring", None)
        for module, selected in OWNERS.items():
            path = self.root / f"{module}.py"
            if not path.is_file():
                continue
            assert path.resolve() == path
            owned = self.member(path)
            for name, role in selected.items():
                if name not in owned:
                    continue
                original = owned[name]
                key = (str(path), name)
                self.code[key] = (original, role)
                self.sites[role] = {"member": path.name, "qualname": name, "line": original.co_firstlineno}
        self.owner_members = dict(self.members)
    def member(self, path):
        if path not in self.member_code:
            assert path.resolve() == path
            source = path.read_bytes()
            compiled = compile(source, str(path), "exec", dont_inherit=True, optimize=sys.flags.optimize)
            self.member_code[path] = {item.co_qualname: item for item in code_objects(compiled)}
            self.members[path.relative_to(self.root).as_posix()] = sha256(source).hexdigest()
        return self.member_code[path]

    def started(self, code, _offset):
        filename = code.co_filename
        if not filename.startswith(str(self.root) + os.sep):
            return self.monitor.DISABLE
        role = self.code.get((filename, code.co_qualname))
        watch = id(code) in self.method_watch
        new_watch = not watch and any(name in SQLITE_METHODS or name in DISK_METHODS for name in code.co_names)
        if not role and not new_watch:
            return self.monitor.DISABLE
        # Check the actual running code object against the installed source
        # selected by the outer wheel and package audit.
        if self.admitted_code.get(id(code)) is not code:
            original = role[0] if role else self.member(Path(filename)).get(code.co_qualname)
            if code != original:
                self.failure = True
                return self.monitor.DISABLE
            self.admitted_code[id(code)] = code
        if new_watch:
            self.monitor.set_local_events(self.monitor.PROFILER_ID, code, self.monitor.events.CALL)
            self.method_watch[id(code)] = code
        if role:
            self.counters[self.phase][role[1]] += 1
            return None
        return self.monitor.DISABLE

    def invoked(self, code, _offset, callee, first):
        method = getattr(callee, "__name__", None)
        sqlite_owner = (sqlite3.Connection, sqlite3.Cursor)
        if method in SQLITE_METHODS and (isinstance(getattr(callee, "__self__", None), sqlite_owner)
                                         or getattr(callee, "__objclass__", None) in sqlite_owner
                                         and isinstance(first, sqlite_owner)):
            counts = self.counters[self.phase]
            counts[f"sqlite_method_{method}"] += 1
            if method == "execute" and code.co_qualname == "_TrackedSQLiteConnection.execute":
                frame = sys._getframe(1)
                assert frame.f_code is code
                counts[f"sqlite_statement_{sql_kind(frame.f_locals.get('sql'))}"] += 1
            elif method in ("execute", "executemany", "executescript"):
                counts["sqlite_statement_unclassified"] += 1
        elif method in DISK_METHODS and getattr(callee, "__module__", None) in ("posix", "nt"):
            self.counters[self.phase][f"python_fs_{method}"] += 1

    def start(self):
        if self.monitor is None:
            return
        assert sys.getprofile() is None and sys.gettrace() is None
        tool = self.monitor.PROFILER_ID
        self.monitor.use_tool_id(tool, "ActQL ordinary operation observation")
        self.monitor.register_callback(tool, self.monitor.events.PY_START, self.started)
        self.monitor.register_callback(tool, self.monitor.events.CALL, self.invoked)
        self.monitor.set_events(tool, self.monitor.events.PY_START)

    def stop(self):
        if self.monitor is None:
            return
        tool = self.monitor.PROFILER_ID
        self.failure |= self.monitor.get_events(tool) != self.monitor.events.PY_START
        self.monitor.set_events(tool, 0)
        for code in self.method_watch.values():
            self.monitor.set_local_events(tool, code, 0)
        self.monitor.register_callback(tool, self.monitor.events.PY_START, None)
        self.monitor.register_callback(tool, self.monitor.events.CALL, None)
        self.monitor.free_tool_id(tool)

    @contextmanager
    def operation(self, label):
        assert self.phase is None
        self.phase = label
        self.counters[label]
        try:
            yield
        finally:
            self.phase = None

    def report(self):
        expected = {role for selected in OWNERS.values() for role in selected.values()}
        return {
            "kind": "cpython-installed-operation-observation",
            "pid": os.getpid(),
            "members": self.owner_members,
            "methodMembers": self.members,
            "boundSites": self.sites,
            "unavailableSites": sorted(expected - self.sites.keys()),
            "codeMismatchOrProfileChanged": self.failure,
            "instrumented": self.monitor is not None,
            "unavailableReason": None if self.monitor is not None else "requires_cpython_monitoring",
            "methodScope": "Direct calls from selected installed SDK Python code; engine/OS helpers can add work.",
            "operations": {label: dict(counts) for label, counts in self.counters.items() if label is not None},
            "unassigned": dict(self.counters[None]),
            "completeHostRoundTrips": None,
            "completeCurrentnessChecks": None,
            "completeDiskOperations": None,
        }
