#!/usr/bin/env bash
# Mail test: sends through the relay image to Mailpit and checks the rewrite.
# Usage: IMAGE=<image> test/run.sh   (default image: exim-notification-relay:test)
set -euo pipefail

cd "$(dirname "$0")"
export IMAGE="${IMAGE:-exim-notification-relay:test}"
export CERT_DIR
CERT_DIR="$(mktemp -d)"
compose=(docker compose -f compose.yaml)
api=http://127.0.0.1:8025/api/v1

cleanup() {
  "${compose[@]}" down -v >/dev/null 2>&1 || true
  rm -rf "$CERT_DIR"
}
fail() {
  echo "FAIL: $*" >&2
  "${compose[@]}" logs relay >&2 || true
  exit 1
}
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
chmod -R a+rX "$CERT_DIR"

"${compose[@]}" up -d --quiet-pull

for _ in $(seq 30); do
  python3 -c 'import smtplib; smtplib.SMTP("127.0.0.1", 587, timeout=2).quit()' 2>/dev/null && break
  sleep 1
done

message_count() {
  curl -fsS "$api/messages" | python3 -c 'import json,sys; print(json.load(sys.stdin)["total"])'
}
send() {
  python3 send_mail.py --host 127.0.0.1 --port 587 --user test \
    --sender any@sender.test --to someone@foreign.test "$@"
}

# Without STARTTLS, AUTH must be neither offered nor accepted.
python3 -c '
import base64, smtplib
s = smtplib.SMTP("127.0.0.1", 587, timeout=5)
s.ehlo("testsystem.example.com")
assert not s.has_extn("auth"), "AUTH advertised without TLS"
plain = base64.b64encode(b"\0test\0password").decode()
code, _ = s.docmd("AUTH", "PLAIN " + plain)
assert code >= 500, f"AUTH PLAIN without TLS: {code}"
code, _ = s.docmd("AUTH", "LOGIN")
assert code >= 500, f"AUTH LOGIN without TLS: {code}"
s.quit()
' || fail "AUTH without TLS check failed"

# Wrong password: AUTH must fail and nothing may be relayed.
if send --password wrong 2>/dev/null; then fail "login with wrong password succeeded"; fi

# A client line without a usable destination must not log in (PLAIN and LOGIN);
# a valid client logs in with both. An unknown user must cost the same bcrypt
# work as a known one, so the answer time does not show which users exist.
python3 -c '
import smtplib, time
def login(user, mech):
    s = smtplib.SMTP("127.0.0.1", 587, timeout=10)
    s.ehlo("testsystem.example.com"); s.starttls(); s.ehlo("testsystem.example.com")
    s.user, s.password = user, "password"
    start = time.monotonic()
    try:
        code, _ = s.auth(mech, getattr(s, "auth_" + mech.lower()), initial_response_ok=True)
    except smtplib.SMTPAuthenticationError as e:
        code = e.smtp_code
    secs = time.monotonic() - start
    s.close()
    return code, secs
for user in ("nodest", "unqual", "multi"):
    for mech in ("PLAIN", "LOGIN"):
        code, _ = login(user, mech)
        assert code == 535, f"{user} {mech}: {code}"
for mech in ("PLAIN", "LOGIN"):
    code, _ = login("test", mech)
    assert code == 235, f"test {mech}: {code}"
for mech in ("PLAIN", "LOGIN"):
    code, secs = login("nobody", mech)
    assert code == 535, f"nobody {mech}: {code}"
    assert secs >= 0.1, f"nobody {mech}: answered in {secs:.3f} s, no bcrypt work"
' || fail "destination check at login failed"

send --password password || fail "sending failed"

for _ in $(seq 30); do
  [ "$(message_count)" -ge 1 ] && break
  sleep 1
done

curl -fsS "$api/messages" | python3 -c '
import json, sys
data = json.load(sys.stdin)
total = data["total"]
assert total == 1, f"expected 1 message, got {total}"
msg = data["messages"][0]
to = [a["Address"] for a in msg["To"]]
sender = msg["From"]["Address"]
assert to == ["dest@example.test"], f"To: {to}"
assert sender == "test@notify.test", f"From: {sender}"
# Delivery follows the envelope; Mailpit lists envelope recipients that are
# not in the headers as Bcc.
bcc = [a["Address"] for a in msg["Bcc"] or []]
assert bcc == [], f"envelope recipients outside To: {bcc}"
' || fail "rewrite check failed"

msg_id=$(curl -fsS "$api/messages" | python3 -c 'import json,sys; print(json.load(sys.stdin)["messages"][0]["ID"])')
curl -fsS "$api/message/$msg_id" | python3 -c '
import json, sys
return_path = json.load(sys.stdin)["ReturnPath"]
assert return_path == "test@notify.test", f"envelope sender: {return_path}"
' || fail "envelope sender check failed"

# Per-IP limit: the third parallel connection from one host is refused.
python3 -c '
import smtplib
held = [smtplib.SMTP("127.0.0.1", 587, timeout=5) for _ in range(2)]
try:
    s = smtplib.SMTP("127.0.0.1", 587, timeout=5)
    code, _ = s.ehlo()
    raise SystemExit(f"third connection accepted: {code}")
except smtplib.SMTPConnectError as e:
    assert e.smtp_code == 421, f"third connection: {e.smtp_code}"
except smtplib.SMTPServerDisconnected:
    pass
finally:
    for h in held: h.quit()
' || fail "per-host connection limit check failed"

# Send limit 2/1h: the second mail passes, the third is deferred with 451.
# The second mail logs in as TEST: user names are not case-sensitive and the
# identity is the lower-case name.
python3 send_mail.py --host 127.0.0.1 --port 587 --user TEST --password password \
  --sender any@sender.test --to someone@foreign.test || fail "second mail under the limit failed"
python3 -c '
import smtplib
s = smtplib.SMTP("127.0.0.1", 587, timeout=10)
s.ehlo("testsystem.example.com"); s.starttls(); s.ehlo("testsystem.example.com")
s.login("test", "password")
s.mail("any@sender.test")
code, _ = s.rcpt("someone@foreign.test")
assert code == 451, f"third mail RCPT: {code}"
s.quit()
' || fail "send limit check failed"
# The limit holds per client, whatever case the user name is written in.
python3 -c '
import smtplib
s = smtplib.SMTP("127.0.0.1", 587, timeout=10)
s.ehlo("testsystem.example.com"); s.starttls(); s.ehlo("testsystem.example.com")
s.login("TEST", "password")
s.mail("any@sender.test")
code, _ = s.rcpt("someone@foreign.test")
assert code == 451, f"mail as TEST after the limit, RCPT: {code}"
s.quit()
' || fail "send limit by user name case check failed"
sleep 2
[ "$(message_count)" -eq 2 ] || fail "expected 2 messages after the limit, got $(message_count)"
curl -fsS "$api/messages" | python3 -c '
import json, sys
sender = json.load(sys.stdin)["messages"][0]["From"]["Address"]
assert sender == "test@notify.test", f"From for login TEST: {sender}"
' || fail "lower-case identity check failed"

# The smarthost gets its host name as SNI, the name its certificate is verified
# against. The output goes into a variable first: with pipefail, grep -q ending
# the pipe early would fail the check on a match.
debug=$(printf 'Subject: sni\n\nsni check\n' |
  "${compose[@]}" exec -T relay exim -d+tls -odf -f any@sender.test dest@example.test 2>&1) || true
grep -q '^Setting TLS SNI "mailpit"$' <<<"$debug" || fail "SNI check failed"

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
