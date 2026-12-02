#!/usr/bin/env bash
rc=0
[ -s ssh_config_snippet ] && grep -Eqi '^[[:space:]]*Host[[:space:]=]+clippy-staging' ssh_config_snippet && echo "- ✅ ssh_config_snippet has the clippy-staging block" || { echo "- ❌ ssh_config_snippet is missing or lacks 'Host clippy-staging'"; rc=1; }
if grep -rlE '^-----BEGIN [A-Z ]*PRIVATE KEY-----' . --exclude-dir=.git 2>/dev/null | grep -q .; then echo "- ❌ a PRIVATE KEY is committed in this repo. Remove it and rotate the key"; rc=1; else echo "- ✅ no private key found in the repository"; fi
exit $rc
