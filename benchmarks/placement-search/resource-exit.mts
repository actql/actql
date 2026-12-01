import {performance} from 'node:perf_hooks';

export type SearchResourceSample = {
  elapsedMs: number;
  maxRssKiB: number;
  userCpuMicroseconds: number;
  systemCpuMicroseconds: number;
};

const started = performance.now();
process.on('exit', () => {
  const usage = process.resourceUsage();
  process.stderr.write(`ACTQL_SEARCH_RESOURCE ${JSON.stringify({
    elapsedMs: performance.now() - started,
    maxRssKiB: usage.maxRSS,
    userCpuMicroseconds: usage.userCPUTime,
    systemCpuMicroseconds: usage.systemCPUTime,
  } satisfies SearchResourceSample)}\n`);
});
