"""Checks of the mail test; test/run.sh starts the stack and calls them in order.

Usage: python3 checks.py <check> [args]. Exit 0: the check passed. Exit 1:
it failed; the reason is on stderr. The checks share state (send limit,
Mailpit messages), so they only hold in the order run.sh calls them.
"""
import argparse
import base64
import json
import smtplib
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
    print(total)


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


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = p.add_subparsers(dest="check", required=True)
    sub.add_parser("smtp-up").set_defaults(func=smtp_up)
    c = sub.add_parser("count", help="print the Mailpit message total")
    c.add_argument("--at-least", type=int)
    c.add_argument("--exactly", type=int)
    c.set_defaults(func=count)
    sub.add_parser("no-auth-without-tls").set_defaults(func=no_auth_without_tls)
    sub.add_parser("login-codes").set_defaults(func=login_codes)
    sub.add_parser("rewrite").set_defaults(func=rewrite)
    sub.add_parser("envelope-sender").set_defaults(func=envelope_sender)
    sub.add_parser("per-host-limit").set_defaults(func=per_host_limit)
    r = sub.add_parser("rate-limit")
    r.add_argument("--user", required=True)
    r.set_defaults(func=rate_limit)
    sub.add_parser("lowercase-identity").set_defaults(func=lowercase_identity)
    args = p.parse_args()
    try:
        args.func(args)
    except AssertionError as e:
        sys.exit(f"{args.check}: {e}")
    except Exception as e:
        sys.exit(f"{args.check}: {e!r}")


if __name__ == "__main__":
    main()
