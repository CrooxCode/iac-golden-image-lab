#!/bin/bash
# Runs the Ansible Lockdown RHEL10-CIS-Audit pack with plain Goss (not syver)
# and writes a JSON report to /opt/goss_<hostname>.json
set -u
cd /opt/RHEL10-CIS-Audit || exit 2

# Machine facts the pack's report template expects (run_audit.sh normally provides these)
. /etc/os-release
VARS=$(printf '{"benchmark_type":"CIS","benchmark_os":"RHEL10","benchmark_version":"1.0.1","machine_uuid":"%s","epoch":"%s","os_locale":"%s","os_release":"%s","os_distribution":"%s","os_hostname":"%s","auto_group":"","system_type":"Server"}' \
  "$(cat /sys/class/dmi/id/product_uuid)" "$(date +%s)" "$(date +%Z)" "$VERSION_ID" "$ID" "$(hostname -s)")

/usr/local/bin/goss -g goss.yml --vars vars/CIS.yml --vars-inline "$VARS" \
  validate --max-concurrent 4 -f json > "/opt/goss_$(hostname -s).json"
echo "goss rc=$?   (1 = some tests failed, normal; 78 = config error)"
