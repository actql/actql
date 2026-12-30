import json
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
log = (root / 'private-result.log').read_text()
phases = []
for line in log.splitlines():
    match = re.fullmatch(r'packed child (start|close) (\{.*\})', line)
    if match:
        name, wire = match.groups()
        boundary = json.loads(wire)
        if boundary.get('script') == 'effect-run.mjs' and boundary.get('phase') in (
                'rce-submit', 'model-answer', 'model-observe-unknown'):
            phases.append({'event': name, **{key: boundary.get(key) for key in (
                'protocol', 'phase', 'code', 'signal', 'timerFired') if key in boundary}})
failures = [name for name in (
    'RunStateObservationUnavailable', 'ClientCleanupPending', 'ClientHostFailure',
    'ResultAccessDenied', 'ResolutionUnknown', 'RunStateAccessDenied')
    if name in log]
summary = {'exit': int(sys.argv[2]), 'phases': phases, 'publicClosedNames': failures,
           'statusAwaitTerminalReported': 'status-await-terminal' in log}
(root / 'evidence' / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
print(json.dumps(summary))
if summary['exit'] == 0:
    assert sum(phase['event'] == 'start' and phase['phase'] == 'model-answer' for phase in phases) == 1
    assert all(phase['protocol'] == 'local' for phase in phases)
