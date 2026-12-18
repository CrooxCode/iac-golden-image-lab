#!/bin/bash
# Runs the Ansible Lockdown RHEL10-CIS-Audit pack (branch benchmark_1.0.1) with plain Goss
# and writes a JSON report to /opt/goss_<hostname>.json
#   HEAVY=false  -> skip full-filesystem scans (11 test files) on low-memory VMs
#   CONCURRENCY  -> tests run in parallel (lower = less memory)
set -u
HEAVY="${HEAVY:-true}"
CONCURRENCY="${CONCURRENCY:-4}"
cd /opt/RHEL10-CIS-Audit || exit 2

# Machine facts the pack's report template expects (run_audit.sh normally provides these)
. /etc/os-release
VARS=$(printf '{"benchmark_type":"CIS","benchmark_os":"RHEL10","benchmark_version":"1.0.1","machine_uuid":"%s","epoch":"%s","os_locale":"%s","os_release":"%s","os_distribution":"%s","os_hostname":"%s","auto_group":"","system_type":"Server","run_heavy_tests":%s}' \
  "$(cat /sys/class/dmi/id/product_uuid)" "$(date +%s)" "$(date +%Z)" "$VERSION_ID" "$ID" "$(hostname -s)" "$HEAVY")

/usr/local/bin/goss -g goss.yml --vars vars/CIS.yml --vars-inline "$VARS" \
  validate --max-concurrent "$CONCURRENCY" -f json > "/opt/goss_$(hostname -s).json"
echo "goss rc=$?  heavy=$HEAVY concurrency=$CONCURRENCY  (1 = some tests failed, normal; 78 = config error)"

