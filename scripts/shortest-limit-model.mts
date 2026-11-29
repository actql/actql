// Independent canonical preimages, not a shortest-path evaluator or compiler.
import {cid, type GraphLimits} from './components-limit-model.mjs';
export function shortestLimitModel(policy: GraphLimits, unit: string, guard: number | null = null, repeated = false) {
  const policyCid = cid(policy);
  const hostSpecifications = [['max_graph_paths','graph-paths','paths'], ['max_graph_output_rows','graph-output','rows']] as const;
  const hosts = hostSpecifications.map(([field, law, quantity]) => {
    const body = {version:'actql-bound-witness/0.1', unit:quantity, value:policy[field],
      role:'host_ceiling', law_id:`actql.host.${law}`, dependencies:[policyCid], derivation:{op:'source'},
      source:{kind:'host_policy', policy_cid:policyCid, field}};
    return {...body, witness_cid:cid(body)};
  });
  type Candidate = {witness_cid: string; value: number; [field: string]: unknown};
  const limits = hosts.map((host, i) => {
    const candidates: Candidate[] = repeated ? [host,host] : [host];
    return {version:'actql-resolved-limit/0.1', author_guard_binding:'absent',
    breach:'fail', enforcement:'engine_atomic', subject_ref:`unit:${unit}#/steps/3/shortest_path/${i===0?'paths':'output'}`,
    unit:host.unit, effective_max:host.value, candidates};
  });
  if (guard !== null) {
    const body = {version:'actql-bound-witness/0.1', unit:'rows', value:guard,
      role:'author_guard', law_id:'actql.guard.shortest-output', dependencies:[unit], derivation:{op:'source'},
      source:{kind:'author_guard',program_definition_cid:unit,source_path:'$.steps[3].shortest_path.max_output_rows'}};
    limits[1].candidates.push({...body,witness_cid:cid(body)});
    limits[1].candidates.sort((a,b)=>a.witness_cid < b.witness_cid ? -1 : a.witness_cid > b.witness_cid ? 1 : 0);
    limits[1].author_guard_binding=guard<hosts[1].value?'binding':'currently_non_binding';
    limits[1].effective_max=Math.min(guard,hosts[1].value);
  }
  return {policy_cid:policyCid,host_cids:hosts.map(w=>w.witness_cid),limit_cids:limits.map(cid),limits};
}
