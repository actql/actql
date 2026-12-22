// Open the pinned previous checkout's Host and let it resume approved Runs.
import {openPreviousHost} from './update-state.previous-host.mjs';
import type {HostInput} from './update-state.mjs';

await openPreviousHost(JSON.parse(process.env.ACTQL_CROSS_VERSION_HOST!) as HostInput);
console.log('host-open');
setInterval(() => {}, 1 << 30);
