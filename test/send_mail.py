"""Send one test mail through the relay (manual use and test/run.sh).

Every option falls back to an SMTP_* environment variable.
STARTTLS does not verify the relay's certificate, so self-signed test
certificates work.
"""
import argparse
import os
import smtplib


def env_list(name, default):
    value = os.environ.get(name)
    return value.split(",") if value else default


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--host", default=os.environ.get("SMTP_HOST", "localhost"))
    p.add_argument("--port", type=int, default=int(os.environ.get("SMTP_PORT", "587")))
    p.add_argument("--user", default=os.environ.get("SMTP_USER", "username"))
    p.add_argument("--password", default=os.environ.get("SMTP_PASSWORD", "password"))
    p.add_argument("--sender", default=os.environ.get("SMTP_SENDER", "system@sub.example.com"))
    p.add_argument("--to", action="append",
                   help="recipient, repeatable (env SMTP_TO: comma list)")
    p.add_argument("--subject", default="Testmail")
    args = p.parse_args()
    to_addrs = args.to or env_list("SMTP_TO", ["admin@dest.example.com"])

    msg = (
        f"From: {args.sender}\n"
        f"To: {', '.join(to_addrs)}\n"
        f"Subject: {args.subject}\n"
        "\n"
        "This is a notification mail relay test\n"
    )

    with smtplib.SMTP(args.host, args.port, timeout=30) as smtp:
        smtp.ehlo("testsystem.example.com")
        smtp.starttls()
        smtp.ehlo("testsystem.example.com")
        smtp.login(args.user, args.password)
        smtp.sendmail(from_addr=args.sender, to_addrs=to_addrs, msg=msg)


if __name__ == "__main__":
    main()
