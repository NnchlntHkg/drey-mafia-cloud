#!/usr/bin/env bash
set -euo pipefail
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image --scanners vuln --severity HIGH,CRITICAL \
  --format json --quiet --timeout 10m "$IMAGE" > report.json
jq -e '.Results | length > 0' report.json >/dev/null
for level in HIGH CRITICAL; do
  count=$(jq --arg level "$level" '[.Results[].Vulnerabilities[]? | select(.Severity == $level)] | length' report.json)
  echo "$level = $count" | tee -a "$GITHUB_STEP_SUMMARY"
done
jq -r '.Results[].Vulnerabilities[]? | select(.Severity == "HIGH" or .Severity == "CRITICAL") | [.Severity,.VulnerabilityID,.PkgName,.InstalledVersion,.FixedVersion] | @tsv' report.json
if (( count > 0 )); then
  echo "::error::CRITICAL vulnerabilities found"
  exit 1
fi
