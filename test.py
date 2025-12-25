import smtplib

from_addr = "system@sub.example.com"
to_addrs = ["admin@dest.example.com"]

msg = (
    f"From: {from_addr}\n"
    f"To: {', '.join(to_addrs)}\n"
    "Subject: Testmail\n"
    "This is a notification mail relay test"
)

with smtplib.SMTP("localhost", 587) as smtp:
    smtp.ehlo('testsystem.example.com')
    smtp.starttls()
    smtp.ehlo('testsystem.example.com')
    smtp.login('username', 'password')
    smtp.sendmail(from_addr=from_addr, to_addrs=to_addrs, msg=msg)
