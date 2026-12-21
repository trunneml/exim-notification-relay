#!/usr/bin/env bash
# Mail test: sends through the relay image to Mailpit and checks the rewrite.
# Usage: IMAGE=<image> test/run.sh   (default image: exim-notification-relay:test)
set -euo pipefail

cd "$(dirname "$0")"
export IMAGE="${IMAGE:-exim-notification-relay:test}"
export CERT_DIR
CERT_DIR="$(mktemp -d)"
compose=(docker compose -f compose.yaml)

cleanup() {
  "${compose[@]}" down -v >/dev/null 2>&1 || true
  rm -rf "$CERT_DIR"
}
fail() {
  echo "FAIL: $*" >&2
  "${compose[@]}" logs relay relay-folder >&2 || true
  exit 1
}
# The clients line of user test, for another user with its own destination.
folder_client() { sed -n "s/^test:\\(.*\\):.*/$1:\\1:$1@example.test/p" clients; }
trap cleanup EXIT

# Throwaway CA; Mailpit's certificate must match the SMARTHOST name.
mkdir -p "$CERT_DIR/mailpit" "$CERT_DIR/relay"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=test-ca \
  -keyout "$CERT_DIR/ca.key" -out "$CERT_DIR/ca.crt" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj /CN=mailpit \
  -keyout "$CERT_DIR/mailpit/mailpit.key" -out "$CERT_DIR/mailpit.csr" 2>/dev/null
openssl x509 -req -in "$CERT_DIR/mailpit.csr" -days 1 \
  -CA "$CERT_DIR/ca.crt" -CAkey "$CERT_DIR/ca.key" -CAcreateserial \
  -extfile <(printf 'subjectAltName=DNS:mailpit') \
  -out "$CERT_DIR/mailpit/mailpit.crt" 2>/dev/null
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=notify.test \
  -keyout "$CERT_DIR/relay/exim.key" -out "$CERT_DIR/relay/exim.crt" 2>/dev/null
printf p > "$CERT_DIR/smarthost_password"
mkdir "$CERT_DIR/clients.d"
folder_client removed > "$CERT_DIR/clients.d/clients"
chmod -R a+rX "$CERT_DIR"

"${compose[@]}" up -d --quiet-pull

check() { python3 checks.py "$@" || fail "$*"; }
# Retries a command once a second; fails the test after 30 tries with the
# output of the last try, which names the reason.
wait_for() {
  local what=$1 out; shift
  for _ in $(seq 30); do
    out=$("$@" 2>&1) && return 0
    sleep 1
  done
  fail "timeout: $what: $out"
}

# The output goes into a variable first: with pipefail, grep -q ending the pipe
# early would fail the check on a match.
logged() {
  local logs
  logs=$("${compose[@]}" logs --no-log-prefix relay 2>&1)
  grep -q -E "$1" <<<"$logs"
}

wait_for "relay port" python3 checks.py smtp-up
wait_for "mailpit API" python3 checks.py count --at-least 0

send() {
  python3 send_mail.py --host 127.0.0.1 --port 587 --user test \
    --sender any@sender.test --to someone@foreign.test "$@"
}

check no-auth-without-tls

check login-codes
check rcpt-without-login

# A failed login is logged as "<name> authenticator failed for …" with the name
# plain or login; the hub parser crowdsecurity/exim-logs matches only these.
wait_for "failed PLAIN login in the log" logged '^[0-9-]+ [0-9:]+ plain authenticator failed for .*: 535 Incorrect authentication data'
wait_for "failed LOGIN login in the log" logged '^[0-9-]+ [0-9:]+ login authenticator failed for .*: 535 Incorrect authentication data'

send --password password || fail "sending failed"

wait_for "first mail" python3 checks.py count --at-least 1

check rewrite
# The daemon logs in to the smarthost with the password from the secret.
log=$("${compose[@]}" logs relay)
grep -q '=> dest@example.test .* A=smarthost_' <<<"$log" || fail "delivery without smarthost login"
check envelope-sender
check per-host-limit

# Send limit 2/1h: the second mail passes, the third is deferred with 451.
# The second mail logs in as TEST: user names are not case-sensitive and the
# identity is the lower-case name.
python3 send_mail.py --host 127.0.0.1 --port 587 --user TEST --password password \
  --sender any@sender.test --to someone@foreign.test || fail "second mail under the limit failed"
check rate-limit --user test
# The limit holds per client, whatever case the user name is written in.
check rate-limit --user TEST
# Grace period: a third mail, wrongly accepted, must have time to arrive.
sleep 2
check count --exactly 2
check lowercase-identity

# CLIENTS_FILE in a mounted folder: the file is replaced by rename while the
# client "removed" is connected; the client "added" can send without a restart.
wait_for "relay-folder port" python3 checks.py smtp-up --port 588
folder_client added > "$CERT_DIR/clients.d/new"
chmod a+r "$CERT_DIR/clients.d/new"
check removed-client --port 588 --folder "$CERT_DIR/clients.d"
wait_for "mail of the removed client" python3 checks.py newest-to removed@example.test
python3 send_mail.py --host 127.0.0.1 --port 588 --user added --password password \
  --sender any@sender.test --to someone@foreign.test || fail "client added by rename cannot send"
wait_for "mail of the added client" python3 checks.py newest-to added@example.test

# The smarthost gets its host name as SNI, the name its certificate is verified
# against. The output goes into a variable first: with pipefail, grep -q ending
# the pipe early would fail the check on a match.
debug=$(printf 'Subject: sni\n\nsni check\n' |
  "${compose[@]}" exec -T relay exim -d+tls -odf -f any@sender.test dest@example.test 2>&1) || true
grep -q '^Setting TLS SNI "mailpit"$' <<<"$debug" || fail "SNI check failed"
# An exim started with docker exec also gets the password from the secret.
grep -q '=> dest@example.test .* A=smarthost_' <<<"$debug" ||
  fail "delivery started with docker exec without smarthost login"

# An IP address is no valid SNI name: with an IP smarthost the relay sends none.
# The delivery defers on the certificate name check; the mail stays queued.
# The SSL_connect check keeps it from passing when the delivery never reaches TLS.
ip=$("${compose[@]}" exec -T relay getent hosts mailpit | cut -d' ' -f1)
debug=$(printf 'Subject: sni ip\n\nsni ip check\n' |
  "${compose[@]}" exec -T -e "SMARTHOST=$ip::1025" relay \
    exim -d+tls -odf -f any@sender.test dest@example.test 2>&1) || true
grep -q 'Calling SSL_connect' <<<"$debug" || fail "SNI with IP check: no TLS handshake"
! grep -q '^Setting TLS SNI' <<<"$debug" || fail "SNI with IP check failed"

echo "PASS"
