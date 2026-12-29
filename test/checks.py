"""Checks of the mail test; test/run.sh starts the stack and calls them in order.

Usage: python3 checks.py [--port N] <check> [args]; --port is the relay's port. Exit 0: the check passed. Non-zero:
it failed; the reason is on stderr. The checks share state (send limit,
Mailpit messages), so they only hold in the order run.sh calls them.
"""
import argparse
import base64
import json
import smtplib
import subprocess
import sys
import time
import urllib.request

HOST = "127.0.0.1"
PORT = 587
MAILPIT_API = "http://127.0.0.1:8025/api/v1"
EHLO_NAME = "testsystem.example.com"


def mailpit(path):
    with urllib.request.urlopen(MAILPIT_API + path, timeout=5) as resp:
        return json.load(resp)


def starttls_session():
    s = smtplib.SMTP(HOST, PORT, timeout=10)
    s.ehlo(EHLO_NAME)
    s.starttls()
    s.ehlo(EHLO_NAME)
    return s


def login_code(user, mech, password="password"):
    """AUTH answer code and the time the answer took."""
    s = starttls_session()
    s.user, s.password = user, password
    start = time.monotonic()
    try:
        code, _ = s.auth(mech, getattr(s, "auth_" + mech.lower()), initial_response_ok=True)
    except smtplib.SMTPAuthenticationError as e:
        code = e.smtp_code
    secs = time.monotonic() - start
    s.close()
    return code, secs


def smtp_up(args):
    smtplib.SMTP(HOST, PORT, timeout=2).quit()


def count(args):
    total = mailpit("/messages")["total"]
    if args.at_least is not None:
        assert total >= args.at_least, f"expected at least {args.at_least} messages, got {total}"
    if args.exactly is not None:
        assert total == args.exactly, f"expected {args.exactly} messages, got {total}"


def no_auth_without_tls(args):
    """Without STARTTLS, AUTH must be neither offered nor accepted."""
    s = smtplib.SMTP(HOST, PORT, timeout=5)
    s.ehlo(EHLO_NAME)
    assert not s.has_extn("auth"), "AUTH advertised without TLS"
    plain = base64.b64encode(b"\0test\0password").decode()
    code, _ = s.docmd("AUTH", "PLAIN " + plain)
    assert code >= 500, f"AUTH PLAIN without TLS: {code}"
    code, _ = s.docmd("AUTH", "LOGIN")
    assert code >= 500, f"AUTH LOGIN without TLS: {code}"
    s.quit()


def login_codes(args):
    """A client line without a usable destination must not log in (PLAIN and
    LOGIN); a valid client logs in with both. An unknown user must cost the
    same bcrypt work as a known one, so the answer time does not show which
    users exist. A wrong password must be rejected by AUTH itself; a failed
    send would also pass on a refused connection or a TLS error."""
    for user in ("nodest", "unqual", "multi"):
        for mech in ("PLAIN", "LOGIN"):
            code, _ = login_code(user, mech)
            assert code == 535, f"{user} {mech}: {code}"
    for mech in ("PLAIN", "LOGIN"):
        code, _ = login_code("test", mech)
        assert code == 235, f"test {mech}: {code}"
    for mech in ("PLAIN", "LOGIN"):
        code, _ = login_code("test", mech, "wrong")
        assert code == 535, f"test wrong password {mech}: {code}"
    for mech in ("PLAIN", "LOGIN"):
        code, secs = login_code("nobody", mech)
        assert code == 535, f"nobody {mech}: {code}"
        assert secs >= 0.1, f"nobody {mech}: answered in {secs:.3f} s, no bcrypt work"


def rcpt_without_login(args):
    """An unauthenticated RCPT is refused with the text the CrowdSec parser
    crowdsecurity/exim-logs matches (exim.conf, acl_check_rcpt); the port is
    the one the client connected to."""
    s = smtplib.SMTP(HOST, PORT, timeout=5)
    s.ehlo(EHLO_NAME)
    s.mail("any@sender.test")
    code, reply = s.rcpt("someone@foreign.test")
    expected = f"SMTP AUTH is required for message submission on port {PORT}"
    assert code == 550, f"RCPT without login: {code}"
    assert reply.decode() == expected, f"reply: {reply!r}"
    s.close()


def rewrite(args):
    data = mailpit("/messages")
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


def envelope_sender(args):
    msg_id = mailpit("/messages")["messages"][0]["ID"]
    return_path = mailpit(f"/message/{msg_id}")["ReturnPath"]
    assert return_path == "test@notify.test", f"envelope sender: {return_path}"


def per_host_limit(args):
    """Per-IP limit: the third parallel connection from one host is refused."""
    held = [smtplib.SMTP(HOST, PORT, timeout=5) for _ in range(2)]
    try:
        s = smtplib.SMTP(HOST, PORT, timeout=5)
        code, _ = s.ehlo()
        raise AssertionError(f"third connection accepted: {code}")
    except smtplib.SMTPConnectError as e:
        assert e.smtp_code == 421, f"third connection: {e.smtp_code}"
    except smtplib.SMTPServerDisconnected:
        pass
    finally:
        for h in held:
            h.quit()


def rate_limit(args):
    """After the send limit, RCPT is deferred with 451."""
    s = starttls_session()
    s.login(args.user, "password")
    s.mail("any@sender.test")
    code, _ = s.rcpt("someone@foreign.test")
    assert code == 451, f"RCPT as {args.user} after the limit: {code}"
    s.quit()


def lowercase_identity(args):
    """The newest mail was sent with login TEST; the sender uses the lower-case name."""
    sender = mailpit("/messages")["messages"][0]["From"]["Address"]
    assert sender == "test@notify.test", f"From for login TEST: {sender}"


def login_code_check(args):
    for mech in ("PLAIN", "LOGIN"):
        code, _ = login_code(args.user, mech)
        assert code == args.expect, f"{args.user} {mech}: {code}"


def removed_client(args):
    """Removing the client "removed" while it is connected must not let a mail
    through to the original recipient: the mail in progress goes to the
    client's destination (run.sh checks it), the next one is refused."""
    s = starttls_session()
    s.login("removed", "password")
    s.mail("any@sender.test")
    s.rcpt("someone@foreign.test")
    subprocess.run(args.remove, shell=True, check=True)
    code, _ = s.data("To: someone@foreign.test\nSubject: removed\n\ntest\n")
    assert code == 250, f"mail in progress: {code}"
    code, _ = s.mail("any@sender.test")
    assert code == 451, f"MAIL after the client was removed: {code}"
    s.quit()


def newest_to(args):
    to = [a["Address"] for a in mailpit("/messages")["messages"][0]["To"]]
    assert to == [args.address], f"To of the newest mail: {to}"


def newest_recipients(args):
    """The newest mail goes to exactly these addresses (case ignored). Mailpit
    lists envelope recipients that are not in the headers as Bcc."""
    msg = mailpit("/messages")["messages"][0]
    got = {a["Address"].lower() for k in ("To", "Cc", "Bcc") for a in msg[k] or []}
    want = {a.lower() for a in args.address}
    assert got == want, f"recipients of the newest mail: {sorted(got)}, expected {sorted(want)}"


def newest_sender(args):
    """The newest mail has this envelope sender and From address."""
    msg = mailpit("/messages")["messages"][0]
    return_path = mailpit(f"/message/{msg['ID']}")["ReturnPath"]
    sender = msg["From"]["Address"]
    assert return_path == args.address, f"envelope sender: {return_path}"
    assert sender == args.address, f"From: {sender}"


def main():
    global PORT
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--port", type=int, default=PORT)
    sub = p.add_subparsers(dest="check", required=True)
    sub.add_parser("smtp-up").set_defaults(func=smtp_up)
    c = sub.add_parser("count")
    c.add_argument("--at-least", type=int)
    c.add_argument("--exactly", type=int)
    c.set_defaults(func=count)
    sub.add_parser("no-auth-without-tls").set_defaults(func=no_auth_without_tls)
    sub.add_parser("login-codes").set_defaults(func=login_codes)
    lc = sub.add_parser("login-code", help="PLAIN and LOGIN give this code")
    lc.add_argument("--user", required=True)
    lc.add_argument("--expect", type=int, required=True)
    lc.set_defaults(func=login_code_check)
    sub.add_parser("rcpt-without-login").set_defaults(func=rcpt_without_login)
    sub.add_parser("rewrite").set_defaults(func=rewrite)
    sub.add_parser("envelope-sender").set_defaults(func=envelope_sender)
    sub.add_parser("per-host-limit").set_defaults(func=per_host_limit)
    r = sub.add_parser("rate-limit")
    r.add_argument("--user", required=True)
    r.set_defaults(func=rate_limit)
    sub.add_parser("lowercase-identity").set_defaults(func=lowercase_identity)
    v = sub.add_parser("removed-client")
    v.add_argument("--remove", required=True, help="shell command that removes the client")
    v.set_defaults(func=removed_client)
    n = sub.add_parser("newest-to")
    n.add_argument("address")
    n.set_defaults(func=newest_to)
    nr = sub.add_parser("newest-recipients")
    nr.add_argument("address", nargs="+")
    nr.set_defaults(func=newest_recipients)
    ns = sub.add_parser("newest-sender")
    ns.add_argument("address")
    ns.set_defaults(func=newest_sender)
    args = p.parse_args()
    PORT = args.port
    try:
        args.func(args)
    except AssertionError as e:
        sys.exit(f"{args.check}: {e}")
    except Exception as e:
        sys.exit(f"{args.check}: {e!r}")


if __name__ == "__main__":
    main()
