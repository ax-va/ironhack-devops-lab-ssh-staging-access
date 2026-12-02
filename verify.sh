#!/usr/bin/env bash
# Run with: sudo ./verify.sh
set -uo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo:  sudo ./verify.sh" >&2; exit 1; }
[ -f /var/lib/clippy-ssh/student ] || { echo "Run sudo ./setup.sh first"; exit 1; }
S=$(cat /var/lib/clippy-ssh/student)
pass=0; failn=0
check() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then echo "PASS  $d"; pass=$((pass+1)); else echo "FAIL  $d"; failn=$((failn+1)); fi; }
cfg() { sshd -T -f /etc/clippy-ssh/sshd_config 2>/dev/null | grep -i "^$1 " ; }
as_s() { sudo -u "$S" -H "$@"; }

echo "== Key-based login =="
check "you have a key pair (ed25519 or rsa) in ~/.ssh"          bash -c "ls /home/$S/.ssh/id_ed25519 /home/$S/.ssh/id_rsa 2>/dev/null | grep -q ."
check "your private key is mode 600"                            bash -c "for f in /home/$S/.ssh/id_ed25519 /home/$S/.ssh/id_rsa; do [ -f \$f ] && [ \"\$(stat -c %a \$f)\" = 600 ] && exit 0; done; exit 1"
check "~/.ssh/config has the alias clippy-staging"             bash -c "grep -qi '^Host clippy-staging' /home/$S/.ssh/config"
keylogin() {  # works without a password: either right now (no passphrase, or ssh-agent), or proven by the server log
  as_s ssh -o BatchMode=yes -o ConnectTimeout=5 clippy-staging true && return 0
  local pub; for pub in /home/$S/.ssh/id_ed25519.pub /home/$S/.ssh/id_rsa.pub; do
    [ -f "$pub" ] && grep -qF "$(cut -d' ' -f2 "$pub")" /home/deploy/.ssh/authorized_keys 2>/dev/null && grep -q 'Accepted publickey for deploy' /var/log/clippy-sshd.log && return 0
  done; return 1; }
check "you logged in to clippy-staging with your key, not a password" keylogin
check "the server's .ssh directory is 700 and authorized_keys 600" bash -c "[ \"\$(stat -c %a /home/deploy/.ssh)\" = 700 ] && [ \"\$(stat -c %a /home/deploy/.ssh/authorized_keys)\" = 600 ]"

echo "== Hardening =="
check "password login is disabled in the config"                bash -c "$(declare -f cfg); cfg passwordauthentication | grep -qi ' no'"
check "keyboard-interactive login is disabled too (PAM can bring passwords back)" bash -c "$(declare -f cfg); cfg kbdinteractiveauthentication | grep -qi ' no'"
check "root login is disabled in the config"                    bash -c "$(declare -f cfg); cfg permitrootlogin | grep -qi ' no'"
check "only deploy may log in (AllowUsers)"                     bash -c "$(declare -f cfg); cfg allowusers | grep -qi 'deploy'"
check "X11 forwarding is off"                                   bash -c "$(declare -f cfg); cfg x11forwarding | grep -qi ' no'"
sleep 1
check "the RUNNING daemon refuses passwords (you reloaded it)"  bash -c "for i in 1 2 3; do ssh -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=password -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p 2222 deploy@127.0.0.1 true 2>&1 | grep -q 'Permission denied (publickey)' && exit 0; sleep 1; done; exit 1"
check "the config is valid (sshd -t)"                           sshd -t -f /etc/clippy-ssh/sshd_config

echo "== Transfer and tunnel (the tunnel is optional, Part 5: INFO only) =="
info() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then echo "INFO  yes: $d"; else echo "INFO  not yet: $d"; fi; }
check "clippy-1.4.0.tar.gz arrived in ~deploy/uploads intact"  bash -c "[ \"\$(sha256sum /home/deploy/uploads/clippy-1.4.0.tar.gz | cut -d' ' -f1)\" = \"\$(cat /var/lib/clippy-ssh/release.sha)\" ]"
info "tunnel.txt contains the dashboard secret"                bash -c "grep -q \"\$(cat /var/lib/clippy-ssh/token)\" tunnel.txt"

echo "== Hygiene =="
snippet_missing() {  # prints what ssh_config_snippet lacks (nothing = fine); spaces, tabs, = and indents are all accepted
  local f=ssh_config_snippet m=""
  [ -s "$f" ] || { echo "the file ssh_config_snippet is missing or empty in $(pwd) (run: cp ~/.ssh/config ssh_config_snippet from the repo folder)"; return; }
  grep -Eqi '^[[:space:]]*Host[[:space:]=]+clippy-staging([[:space:]]|$)' "$f" || m="$m 'Host clippy-staging'"
  grep -Eqi '^[[:space:]]*HostName[[:space:]=]+[^[:space:]]' "$f"            || m="$m HostName"
  grep -Eqi '^[[:space:]]*Port[[:space:]=]+2222([[:space:]]|$)' "$f"         || m="$m 'Port 2222'"
  grep -Eqi '^[[:space:]]*User[[:space:]=]+deploy([[:space:]]|$)' "$f"       || m="$m 'User deploy'"
  grep -Eqi '^[[:space:]]*IdentityFile[[:space:]=]+[^[:space:]]' "$f"        || m="$m IdentityFile"
  [ -z "$m" ] || echo "ssh_config_snippet lacks:$m (copy again after editing: cp ~/.ssh/config ssh_config_snippet)"
}
check "ssh_config_snippet has Host, HostName, Port 2222, User and IdentityFile" bash -c "[ -z \"\$($(declare -f snippet_missing); snippet_missing)\" ]"
_sm="$(snippet_missing)"; [ -z "$_sm" ] || echo "      -> $_sm"
check "no private key was committed to this repository"         bash -c "! grep -rlE '^-----BEGIN [A-Z ]*PRIVATE KEY-----' . --exclude-dir=.git"

echo
if [ "$failn" -eq 0 ]; then echo "ALL CHECKS PASSED ($pass/$pass)"; else echo "$failn check(s) failed, $pass passed"; fi
exit "$failn"
