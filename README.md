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

### Define Users

Edit the `users` file. Each line defines one SMTP user, their encrypted password, and the destination email address for all messages sent by that user.

```
username:encrypted-password:destination-email-address
```

Each user can only forward mail to their configured destination.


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

## Use Cases

- Server and infrastructure monitoring alerts
- Backup and cron job notifications
- Containerized applications requiring SMTP without full mail server complexity


## Credits

This project is inspired by:

- https://github.com/devture/exim-relay/
