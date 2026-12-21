# Contributing

## Pull Requests

PRs are squash-merged. The PR title becomes the commit subject on `main` and must be a conventional commit (`feat:`, `fix:`, `docs:`, `feat!:` …); CI checks it.

## Testing

`test/run.sh` builds nothing; it runs the image given in `IMAGE` (default `exim-notification-relay:test`) against Mailpit:

```sh
docker build -t exim-notification-relay:test . && test/run.sh
```

`test/send_mail.py` sends a single test mail; see `python3 test/send_mail.py --help`.

## Releases

A release is built automatically when a change to `Dockerfile`, `exim.conf`, `exim-wrapper.sh`, `docker-compose.yaml` or `.github/workflows/build.yaml` reaches `main`, after the mail test (`test/run.sh`) passed on the image. The bump comes from the conventional commit subject (`feat:`, `fix:`, `feat!:`); which change needs which bump is in [README.md](README.md#releases-and-versions).

## Dependency Updates

Renovate opens a PR for each new exim, Alpine or GitHub Action version.

A PR that moves Alpine to a new minor release (for example 3.25 to 3.26) needs the `alpine_3_25` part of the exim marker in the `Dockerfile` changed by hand.
