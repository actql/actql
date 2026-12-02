"""Installed Host custody with real File/SQLite, scalar Core only."""
from types import SimpleNamespace
import unittest

from actql_sdk._local_check import OriginalLocalCheck
from actql_sdk._local_preparation import LocalPreparation
from actql_sdk._local_product import InstalledLocalHost
from actql_sdk._local_run import LocalRunCustody
import test_local_sdk_read_storage as evidence_fixture


class SDKReadEvidenceHostTests(unittest.TestCase):
    def host(self, root, reader):
        fixture = evidence_fixture.SDKReadEvidenceStoreTests()
        fixture.addCleanup = self.addCleanup
        values = fixture.bridge(root, reader)
        store, core, binding, observation, request, _ = values
        previous = core._call
        def call(family, name, *args):
            if family == 'program' and name == 'install_environment': return 1001
            if family == 'program' and name == 'reserve_preparation': return 1002
            if family == 'run' and name == 'install_sdk_configuration': return 31
            if family == 'run' and name == 'reserve': return 37
            return previous(family, name, *args)
        core._call = call
        preparation = LocalPreparation(core)
        environment = preparation.install_environment(request, profile='source-free')
        prepared = preparation.reserve(environment, request, format='text')
        runs = LocalRunCustody(core, preparation)
        configurations = []
        binding.inspect(lambda _: configurations.append(runs.install_sdk_configuration(binding._current, request)))
        configuration = configurations[0]
        run = runs.reserve(configuration, prepared, request)
        host = InstalledLocalHost.__new__(InstalledLocalHost)
        host._original, host._core, host._closing = host, core, False
        host._installation = SimpleNamespace(binding=binding, _store=store)
        host._configuration, host._runs = configuration, runs
        host._run_loans, host._commit_projections = [run], [observation._projection]
        host._store_observations = {observation._projection._publication.ticket: observation}
        host._sdk_deliveries = {}
        host._physical_work, host._response_streams = [], set()
        host._uncertain_ticket = None
        # Match the original constructor's empty retirement holders. No Check
        # operation or saved Run is issued by this scalar fixture.
        host._state_observing = False
        host._run_state_custody = {}
        host._saved_result_reads = []
        host._client_check = OriginalLocalCheck(host)
        return host, run, values
