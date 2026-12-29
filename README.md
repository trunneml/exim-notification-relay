# Exim Notification Relay

[![CI](https://github.com/trunneml/exim-notification-relay/actions/workflows/build.yaml/badge.svg?branch=main)](https://github.com/trunneml/exim-notification-relay/actions/workflows/build.yaml)
[![Release](https://img.shields.io/github/v/release/trunneml/exim-notification-relay)](https://github.com/trunneml/exim-notification-relay/releases)
[![Container](https://img.shields.io/badge/ghcr.io-exim--notification--relay-blue?logo=docker)](https://github.com/trunneml/exim-notification-relay/pkgs/container/exim-notification-relay)
[![License](https://img.shields.io/github/license/trunneml/exim-notification-relay)](LICENCE)
[![Renovate](https://img.shields.io/badge/renovate-enabled-brightgreen?logo=renovatebot)](https://github.com/renovatebot/renovate)

An SMTP relay for notification mails from servers, routers and web apps. Mails of each client are redirected to one configured mailbox.

Clients log in with their own password. Whatever recipient a client sets, the mail reaches only the configured mailbox and the client's trusted recipients, if it has any; so clients need neither a real mailbox nor a recipient configuration. Only the relay holds the credentials of your mail provider. The restrictions that make the relay secure are the same ones that make it easy to operate (see [Why](#why)).

```mermaid
flowchart LR
    S["Server<br/>(cron, backup, ...)"] -- "To: root@localhost" --> R
    F["Router<br/>(FRITZ!Box, ...)"] -- "To: support@vendor.example" --> R
    W["Web app<br/>(notifications, ...)"] -- "To: customer@shop.example" --> R
    R["<b>Exim Notification Relay</b>"]
    R -- "from server, router<br/>To: it-admin@company.example" --> M["Your mail provider"]
    R -- "from web app<br/>To: web-admin@company.example" --> M
    M --> A1["IT admin mailbox"]
    M --> A2["Web admin mailbox"]

    classDef relay fill:#2563eb,stroke:#1e3a8a,stroke-width:3px,color:#ffffff
    class R relay
```


## Why

Servers, backup jobs, monitoring and containers send notification mails: to `root@localhost`, to an address built into the application, or to a configured admin address. The common setup gives every host the credentials of a real mailbox. Each host can then send to anyone, under any sender address.

The relay restricts what a client can do. Each restriction also removes an operations task:

| Restriction | Operations effect |
|---|---|
| Every recipient is rewritten to the client's destination, except the client's trusted recipients | No recipient configuration per application; a built-in `root@localhost` still reaches the admin; a misconfigured application cannot mail real people |
| One destination per client, plus its trusted recipients | A leaked client password reaches these mailboxes; unless the list holds `*`, the relay mails no one else, so it cannot be used to send spam |
| Only the relay knows the smarthost credentials | The real mailbox password is stored on one host, not on every server |
| One password per client | Revoke or rotate one client by changing one line in `clients` |
| Sender is rewritten to `<username>@<MAILNAME>` | The sender names the client; all mails come from one domain, which SPF and DMARC can permit |

Typical clients:

- servers: monitoring alerts, backup and cron job reports
- devices with a mail push function, such as routers (FRITZ!Box), NAS and printers
- web applications operated for oneself, such as WordPress or Paperless-ngx: update notices, error reports, password resets of the operator

All mails of a client reach its destination, except mails to its [trusted recipients](#trusted-recipients), for example the team members of a web application. A web application that must mail the public, for example the password resets of a WordPress site, can trust `*`; it is then no longer restricted. A public site with many mails needs a regular mail account instead.


## How It Works

```mermaid
sequenceDiagram
    participant W as Web app
    participant R as Exim Notification Relay
    participant M as Your mail provider
    participant A as Web admin mailbox
    W->>R: login as "webapp"
    W->>R: From: wordpress@localhost<br/>To: customer@shop.example
    Note over R: To → web-admin@company.example<br/>From → webapp@notify.company.example
    R->>M: From: webapp@notify.company.example<br/>To: web-admin@company.example
    M->>A: deliver
```

- Each client authenticates with its own username and password from `clients`.
- Mails of each client are redirected to one configured mailbox: every authenticated user is mapped to exactly one destination email address. Recipients in the client's trusted list keep their address.
- Recipient rewrite: the envelope recipients and the `To`, `Cc`, `Bcc` and `Reply-To` headers become the client's destination address, except the trusted recipients.
- Sender rewrite: the envelope sender and the `From` and `Sender` headers become `<username>@<MAILNAME>`, or `OVERRIDE_SENDER` if set.
- The relay delivers every mail through `SMARTHOST`, with TLS and a verified certificate.

Mails are only classified as legitimate if the SPF and DMARC records of the `MAILNAME` domain permit the smarthost to send for it.


## Alternatives

Other projects cover parts of this. Only Exim Notification Relay combines a central installation with a fixed mailbox and a fixed sender per client.

| Software | Central installation | Destination | Login per client | Fixed mailbox per client | Fixed sender per client |
|---|---|---|---|---|---|
| **Exim Notification Relay**<br>![last commit](https://img.shields.io/github/last-commit/trunneml/exim-notification-relay) | ✅ | 📬 mailbox | ✅ | ✅ | ✅ |
| [Postfix](https://www.postfix.org/), own config<br>![last commit](https://img.shields.io/github/last-commit/vdukhovni/postfix) | ✅ | 📬 mailbox | ✅ | 🟡 same for all clients | 🟡 rejects other senders |
| [bokysan/docker-postfix](https://github.com/bokysan/docker-postfix)<br>![last commit](https://img.shields.io/github/last-commit/bokysan/docker-postfix) | ✅ | 📬 mailbox | ✅ `SMTPD_SASL_USERS` | ❌ | 🟡 domains only |
| [juanluisbaptiste/docker-postfix](https://github.com/juanluisbaptiste/docker-postfix)<br>![last commit](https://img.shields.io/github/last-commit/juanluisbaptiste/docker-postfix) | ✅ | 📬 mailbox | ❌ trusts the LAN | ❌ | 🟡 same for all clients |
| [namshi/docker-smtp](https://github.com/namshi/docker-smtp)<br>![last commit](https://img.shields.io/github/last-commit/namshi/docker-smtp) | ✅ | 📬 mailbox | ❌ IP allowlist | ❌ | ❌ |
| [Mailrise](https://github.com/YoRyan/mailrise)<br>![last commit](https://img.shields.io/github/last-commit/YoRyan/mailrise) | ✅ | 📱 [Apprise](https://github.com/caronc/apprise) | ✅ static list | 🟡 client picks target | ➖ |
| [ntfy](https://docs.ntfy.sh/publish/#e-mail-publishing)<br>![last commit](https://img.shields.io/github/last-commit/binwiederhier/ntfy) | ✅ | 📱 [ntfy](https://ntfy.sh/) | 🟡 with access control | 🟡 client picks topic | ➖ |
| [msmtp](https://marlam.de/msmtp/)<br>![last commit](https://img.shields.io/github/last-commit/marlam/msmtp) | ❌ credentials on every client | 📬 mailbox | ❌ | 🟡 envelope only | ✅ `set_from_header` |
| [nullmailer](https://github.com/bruceg/nullmailer)<br>![last commit](https://img.shields.io/github/last-commit/bruceg/nullmailer) | ❌ credentials on every client | 📬 mailbox | ❌ | 🟡 `localhost` only | 🟡 envelope only |

✅ yes, ❌ no, 🟡 partly, ➖ does not apply (push gateways send no mail), 📬 mailbox, 📱 push service such as Telegram or Discord


## Configuration

### Define Clients

The `clients` file has one line per client:

```
username:password-hash:destination-email-address[:trusted-recipients]
```

The destination is exactly one address with local part and domain; a line without one cannot log in.

User names are not case-sensitive; the sender uses the lower-case name.

The password hash is a crypt hash, for example bcrypt. Use a random password per client and bcrypt cost 12 (about 0.2 s per login). Unknown user names cost the same cost 12 work (`DUMMY_HASH` in exim.conf), so a client with another cost answers at another speed and shows that it exists:

```sh
openssl rand -base64 24                     # random client password
htpasswd -nBC 12 username | cut -d: -f2     # bcrypt hash; prompts for the password
```

#### Trusted Recipients

The optional last field of a client lists recipients that keep their address; every other recipient of the client becomes the destination. The field is a comma-separated list, for example `friend@example.com,example.org,*.example.org`.

| Entry | Matches |
|---|---|
| `friend@example.com` | that address |
| `example.com` | that domain, not its subdomains |
| `*.example.com` | its subdomains, not the domain itself; for both, list `example.com,*.example.com` |
| `*` | every address (see below) |

- Case is ignored. An entry cannot contain `:`.
- The list is configuration, not user input. Exim reads it as an address list and evaluates every item, so it accepts more than the table (a regex that starts with `^`, a lookup). Only the administrator writes it.
- List only addresses and domains that you control. Whoever has the client's password can mail them, with the client's sender address and any text.
- Only the recipients change. The sender is always `<username>@<MAILNAME>`, also when its address is in the list.
- The send limit counts mails, not recipients.

**`*` removes the restriction.** A client with `*` can mail anyone, and whoever has its password can send spam through the relay for that client, within the send limit. The destination is then only needed to log in. Use `*` only for an application that must mail the public, for example the password reset mails of a WordPress site.

#### Clients File Written by a Program

A program, for example a web UI, can write the `clients` file. Mount a folder instead of the single file, and set `CLIENTS_FILE` to the path inside the container:

```yaml
volumes:
  - ./clients.d:/etc/exim/clients.d:ro
environment:
  CLIENTS_FILE: /etc/exim/clients.d/clients
```

The program writes a temporary file in the same folder and renames it to `clients`. The relay then reads either the old or the new file, never a half-written one, and needs no restart. A mount of the single file does not work for this: it keeps showing the old file after the rename.

A client that is removed while it is connected can send at most one more mail, which reaches its configured mailbox; the relay refuses the next one.

The container's `exim` user must be able to read the file. While the file is missing or not readable, logins fail with a temporary error (435).

#### Clients in PostgreSQL

With `CLIENTS_SOURCE=pgsql`, the relay reads the clients from the view `relay_clients` in a PostgreSQL database, so several relays on different hosts can share them. The view has the fields of a `clients` line:

```sql
CREATE VIEW relay_clients AS
  SELECT username, password_hash, destination, trusted_recipients FROM clients;  -- your table
CREATE ROLE relay LOGIN PASSWORD '...';
GRANT SELECT ON relay_clients TO relay;
```

- `username`: lower-case and unique; the relay compares the lower-case login name.
- `password_hash`: a crypt hash as in the `clients` file (bcrypt cost 12), not the password format of a web framework such as Django.
- `destination`: exactly one address, as in the `clients` file.
- `trusted_recipients`: the [trusted recipients](#trusted-recipients) as in the `clients` file. NULL means none. The column is required: while the view lacks it, every login fails with a temporary error (435), and the log names the column.

The relay reads the connection from a libpq [service file](https://www.postgresql.org/docs/current/libpq-pgservice.html), for example a Docker secret. Its section is named `relay` (`PGSERVICE`):

```ini
[relay]
host=db.example
dbname=relay
user=relay
password=...
sslrootcert=system
```

```yaml
services:
  exim4relay:
    environment:
      CLIENTS_SOURCE: pgsql
      PGSERVICEFILE: /run/secrets/pg_service
    secrets: [pg_service]
secrets:
  pg_service:
    file: ./pg_service.conf
```

The relay verifies the database's certificate (`PGSSLMODE=verify-full`), because a database it cannot verify could send mails to any destination. `sslrootcert=system` trusts the CA bundle of the image; for a private CA, give the path of its certificate. A database in an isolated network without TLS needs `sslmode=disable` in the service file, in place of `sslrootcert`: libpq refuses `sslmode=disable` together with `sslrootcert=system`.

While the database is not reachable, logins fail with a temporary error (435) and mails with 451. The relay keeps no copy of the clients, so a removed client cannot log in during an outage. A client that is removed while it is connected behaves as with the file.

Every SMTP connection opens its own database connection, up to 100 at a time (the relay's connection limit). The PostgreSQL default `max_connections` is also 100, shared with all other users of the server.


### Configure Environment Variables

The Docker Compose setup reads these variables, for example from an `.env` file:

- **MAILNAME**  
  Domain of the rewritten sender addresses (for example `notify.company.example`). It is also the relay's host name, which the relay uses in EHLO and which its TLS certificate must match.

- **OVERRIDE_SENDER**  
  Sender address for all outgoing mails.  
  Leave empty to use `<username>@<MAILNAME>`.

- **SMARTHOST**  
  Mail server and port, separated by `::`.  
  The smarthost's certificate must name this host; an IP address works only with a certificate for that IP.

- **SMARTHOST_USERNAME**  
  Username for the smarthost.

- **SMARTHOST_PASSWORD**  
  Password for the smarthost. The relay reads the Docker secret `/run/secrets/SMARTHOST_PASSWORD` instead if it exists; a secret, unlike an environment variable, is not shown by `docker inspect`.

- **SSL_DIR**  
  Directory with the relay's certificate and private key in PEM format, mounted to `/etc/exim/ssl`.

- **SSL_CRT**  
  File name of the certificate in `SSL_DIR` (default `exim.crt`).

- **SSL_KEY**  
  File name of the private key in `SSL_DIR` (default `exim.key`).

- **SMTP_ACCEPT_MAX_PER_HOST**  
  Parallel connections per client IP address (default `10`). The relay accepts at most 100 connections in total.

- **RATELIMIT_CLIENT**  
  Mails per client and period, in the form `<mails>/<period>` (default `500/1h`). Above the limit the relay answers "try again later" (451).

- **CLIENTS_SOURCE**  
  Where the relay reads the clients: `file` (default) or `pgsql` ([PostgreSQL](#clients-in-postgresql)). Any other value fails every login with a temporary error (435).

- **CLIENTS_FILE**  
  Path of the `clients` file inside the container (default `/etc/exim/clients`). Use it to [mount a folder](#clients-file-written-by-a-program).

- **PGSERVICEFILE**  
  Path of the libpq service file inside the container, for `CLIENTS_SOURCE=pgsql`.

- **PGSERVICE**  
  Section of the service file (default `relay`).

- **PGSSLMODE**  
  TLS to the database (default `verify-full`). A setting in the service file overrides it. The relay passes the other libpq variables (`PG…`) to libpq as well.

#### Example `.env` file

```sh
MAILNAME=notify.company.example
SMARTHOST=mail.provider.example::587
SMARTHOST_USERNAME=username
SMARTHOST_PASSWORD=password123
SSL_DIR=./ssl
```

### SSL Certificates

Clients verify the relay's certificate. It must be issued for `MAILNAME` by a public CA such as [Let's Encrypt](https://letsencrypt.org/getting-started/), and be stored in PEM format in `SSL_DIR`.

A relay that is reachable only inside a network cannot answer the HTTP challenge; use the [DNS challenge](https://letsencrypt.org/docs/challenge-types/) there. ACME clients that run in Docker: [lego](https://go-acme.github.io/lego/), [acme.sh](https://github.com/acmesh-official/acme.sh/wiki/Run-acme.sh-in-docker).


## Connect a Client

Enter these values in the mail or notification settings of the client (router, NAS, web app, monitoring):

| Setting | Value |
|---|---|
| SMTP server | the relay's host name, e.g. `notify.company.example` (must match its certificate) |
| Port | 587 |
| Encryption | STARTTLS (sometimes called "TLS"; not "SSL" or port 465) |
| Authentication | on; username and password of the client from `clients` |
| Sender address | any; the relay rewrites it |
| Recipient | any, e.g. `root@localhost`; the relay redirects it to the client's mailbox |

To test the relay from a shell:

```sh
printf 'Subject: test\n\nTest mail.\n' |
  curl --url smtp://notify.company.example:587 --ssl-reqd \
       --user 'username:secret' \
       --mail-from test@localhost --mail-rcpt root@localhost -T -
```

The relay does not block hosts after failed logins. Use fail2ban or CrowdSec for that; both can read the relay's log, which it writes to stdout.


## Releases and Versions

Image tags: `X.Y.Z`, `X.Y`, `X` and `latest`, on `ghcr.io/trunneml/exim-notification-relay`.

The version number describes the image interface, not exim:

- environment variables listed above
- mounts `/etc/exim/clients` or the path in `CLIENTS_FILE` (format above), and `/etc/exim/ssl`
- the view `relay_clients` and its fields, for `CLIENTS_SOURCE=pgsql`
- port 587
- the recipient and sender rewrite rules

| Change | Version bump |
|---|---|
| Interface breaks (rename, removal, changed behaviour) | major |
| Interface grows (new optional setting) | minor |
| Nothing visible to users (exim or Alpine fix) | patch |

Pin `:X` to receive exim fixes without breaking changes.

The exim and Alpine versions of a release are in the image labels `org.opencontainers.image.exim.version` and `org.opencontainers.image.alpine.version` and in the release notes.

How releases are built and tested: [CONTRIBUTING.md](CONTRIBUTING.md). Security reports: [SECURITY.md](SECURITY.md).

## Credits

This project is inspired by:

- https://github.com/devture/exim-relay/
