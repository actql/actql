import {asynchronousCloseCase} from '../../host-node/finalizer-fixture.mjs';

export default {
  async fetch(request: Request) {
    return Response.json(await asynchronousCloseCase(await request.text()));
  },
};
