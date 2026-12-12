# Exim4 Notification Mail Relay

This project provides a lightweight Exim4-based mail relay that forwards all received emails to a configured destination address based on the authenticated user via a smarthost, regardless of the original recipient.

It is especially useful for systems that need SMTP capabilities only to send notification or alert emails to an administrator, while preventing mail delivery to arbitrary external addresses.


## How It Works

- Each notification sender authenticates via SMTP using an individual username and password.
- Every authenticated user is mapped to exactly one destination email address.
- When an email is received:
  - The recipient address is rewritten to the configured destination.
  - All recipient-related headers (`To`, `Cc`, `Bcc`) are rewritten accordingly.
  - The sender (SMTP envelope and `From` header) is rewritten to:

    ```
    <username>@<notify-domain>
    ```

This guarantees:
- A clear and consistent sender identity
- Reduced risk of spam classification
- No accidental mail forwarding to unintended recipients


## Configuration

### Define Clients

Edit the `clients` file. Each line defines one SMTP client, its encrypted password, and the destination email address for all messages sent by that client.

```
username:encrypted-password:destination-email-address
```

Each client can only forward mail to its configured destination.


### Configure Environment Variables

The Docker Compose setup is parameterized via environment variables. The recommended approach is to create an `.env` file with the following entries:

- **MAILNAME**  
  Domain appended to rewritten sender addresses (for example `notify.example.com`).

- **OVERRIDE_SENDER**  
  Email address used as the sender and `From` header for all outgoing messages.  
  Leave empty to use the default `<username>@<MAILNAME>` pattern.

- **SMARTHOST**  
  External mail server including port, separated by `::`.

- **SMARTHOST_USERNAME**  
  Username used to authenticate against the smarthost.

- **SMARTHOST_PASSWORD**  
  Password used to authenticate against the smarthost.

- **SSL_DIR**  
  Directory mounted into the container containing the SSL certificate and private key files in PEM format.

- **SSL_CRT**  
  Filename of the certificate file located in `SSL_DIR`.

- **SSL_KEY**  
  Filename of the private key file located in `SSL_DIR`.

#### Example `.env` file

```sh
MAILNAME=notify.example.com
SMARTHOST=mail.example.com::587
SMARTHOST_USERNAME=username
SMARTHOST_PASSWORD=password123
SSL_DIR=./ssl
```

### SSL Certificates

It is highly recommended to use certificates issued by a trusted Certificate Authority, such as Let’s Encrypt or another public CA.

For more information on running certificate automation in Docker environments, see:  
https://github.com/acmesh-official/acme.sh/wiki/Run-acme.sh-in-docker

> **Note**  
> Self-signed certificates are not trusted by default and may cause TLS validation errors or failed SMTP connections.  
> They should only be used for testing or local development, never in production environments.

#### Creating Self-Signed Certificates

For testing or local development, you can create self-signed certificates:

```sh
mkdir ssl
openssl req -x509 -newkey rsa:2048 -keyout ssl/exim.key -out ssl/exim.crt -nodes
```

## Releases and Versions

Image tags: `X.Y.Z`, `X.Y`, `X` and `latest`, on `ghcr.io/trunneml/exim-notification-relay`.

The version number describes the image interface, not exim:

- environment variables listed above
- mounts `/etc/exim/clients` (format above) and `/etc/exim/ssl`
- port 587
- the recipient and sender rewrite rules

| Change | Version bump |
|---|---|
| Interface breaks (rename, removal, changed behaviour) | major |
| Interface grows (new optional setting) | minor |
| Nothing visible to users (exim or Alpine fix) | patch |

Pin `:X` to receive exim fixes without breaking changes.

A release is built automatically when a change to `Dockerfile`, `exim.conf`, `docker-compose.yaml` or `.github/workflows/build.yaml` reaches `main`, after the mail test (`test/run.sh`) passed on the image. The bump comes from the conventional commit subject (`feat:`, `fix:`, `feat!:`), which is the PR title of the squash merge.

Renovate opens a PR for each new exim, Alpine or GitHub Action version. The exim and Alpine versions of a release are in the image labels `org.opencontainers.image.exim.version` and `org.opencontainers.image.alpine.version` and in the release notes.

A PR that moves Alpine to a new minor release (for example 3.25 to 3.26) needs the `alpine_3_25` part of the exim marker in the `Dockerfile` changed by hand.

### Testing

`test/run.sh` builds nothing; it runs the image given in `IMAGE` (default `exim-notification-relay:test`) against Mailpit:

```sh
docker build -t exim-notification-relay:test . && test/run.sh
```

`test/send_mail.py` sends a single test mail; see `python3 test/send_mail.py --help`.

## Use Cases

- Server and infrastructure monitoring alerts
- Backup and cron job notifications
- Containerized applications requiring SMTP without full mail server complexity


## Credits

This project is inspired by:

- https://github.com/devture/exim-relay/
