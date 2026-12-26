import {instantiate} from '../../_build/workers/modules/fixture.mjs';

export default {
  async fetch(request: Request) {
    const path = new URL(request.url).pathname;
    if (path === '/core/resource-aliases') {
      const {environment, environmentCid, sourceRef, viewCid, catalogCid} = await request.json() as {
        environment: string; environmentCid: string; sourceRef: string; viewCid: string; catalogCid: string;
      };
      return Response.json(instantiate({hashSeed: 0}).workersCheckResourceAliases(
        environment, environmentCid, sourceRef, viewCid, catalogCid));
    }
    if (path === '/core/control-history') {
      const {reference, history, receipt, maxNodes} = await request.json() as {
        reference: string; history: string; receipt: string; maxNodes: number;
      };
      const wire = instantiate({hashSeed: 0}).workersControlOperationLookup(reference, history, receipt, maxNodes);
      return new Response(wire, {headers: {'content-type': 'application/json'}});
    }
    if (path === '/core/status' || path === '/core/read') {
      let turns = 0;
      const fixture = instantiate({
        hashSeed: 0,
        scheduleNextTurn(callback) {
          setTimeout(() => {
            turns++;
            callback();
          }, 0);
        },
      });
      const mode = await request.text();
      const body = await (path === '/core/status' ? fixture.workersSavedRunStatus(mode) : fixture.workersSavedResult(mode));
      return new Response(body, {headers: {'content-type': 'application/json', 'x-test-scheduler-turns': String(turns)}});
    }
    return new Response(null, {status: 404});
  },
};
