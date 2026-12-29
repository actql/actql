#!/usr/bin/env bash
set -euo pipefail

fixed_selection=${1:?fixed fixture selection}
[[ ${GITHUB_REPOSITORY:?} == actql/actql ]]
jq -e '
  type == "object" and (keys == ["attempt", "run", "sourceSha"]) and
  (.run | type == "number" and . > 0 and . == floor) and
  (.attempt | type == "number" and . > 0 and . == floor) and
  (.sourceSha | type == "string" and test("^[0-9a-f]{40}$"))
' <<<"${INVENTORY_OBSERVATION_COHORT:?}" >/dev/null
run=$(jq -r .run <<<"$INVENTORY_OBSERVATION_COHORT")
attempt=$(jq -r .attempt <<<"$INVENTORY_OBSERVATION_COHORT")
revision=$(jq -r .sourceSha <<<"$INVENTORY_OBSERVATION_COHORT")
actions="repos/$GITHUB_REPOSITORY/actions"

gh api "$actions/runs/$run/attempts/$attempt" |
  jq -e --arg revision "$revision" --argjson run "$run" --argjson attempt "$attempt" '
    .id == $run and .run_attempt == $attempt and .head_sha == $revision and .status == "completed"
  ' >/dev/null
gh api "$actions/runs/$run/attempts/$attempt/jobs?per_page=100" --paginate --slurp |
  jq -e '
    [.[].jobs[] | select((.name == "native-cli-linux-local" or .name == "client-packages")
      and .conclusion == "success")] | length == 2
  ' >/dev/null

mkdir "$ACTQL_TABLE111_ARCHIVES" "$ACTQL_TABLE111_OUTPUT"
lookup() {
  local name=$1 path=$2
  gh api "$actions/runs/$run/artifacts?per_page=100" --paginate --slurp |
    jq -e --arg name "$name" --arg revision "$revision" --argjson run "$run" '
      [.[].artifacts[] | select(.name == $name and .expired == false and
        .workflow_run.id == $run and .workflow_run.head_sha == $revision and
        (.digest | test("^sha256:[0-9a-f]{64}$")))] |
      if length == 1 then .[0] else error("Missing or ambiguous fixed producer archive") end
    ' > "$path"
}
lookup "native-cli-linux-local-$run-$attempt" "$ACTQL_TABLE111_OUTPUT/native-producer.json"
lookup "actql-client-packages-$run-$attempt-$revision" "$ACTQL_TABLE111_OUTPUT/node-producer.json"
for product in native node; do
  metadata="$ACTQL_TABLE111_OUTPUT/$product-producer.json"
  identifier=$(jq -er .id "$metadata")
  cp "$metadata" "$ACTQL_TABLE111_ARCHIVES/$identifier.json"
  gh api "$actions/artifacts/$identifier/zip" > "$ACTQL_TABLE111_ARCHIVES/$identifier.zip"
done

jq   --argjson cohort "$INVENTORY_OBSERVATION_COHORT"   --slurpfile native "$ACTQL_TABLE111_OUTPUT/native-producer.json"   --slurpfile node "$ACTQL_TABLE111_OUTPUT/node-producer.json" '
    . * $cohort + {
      nativeArtifact: $native[0].id, nativeZipSha256: ($native[0].digest | sub("^sha256:"; "")),
      nodeArtifact: $node[0].id, nodeZipSha256: ($node[0].digest | sub("^sha256:"; ""))
    }
  ' "$fixed_selection" > "$ACTQL_TABLE111_SELECTION"
