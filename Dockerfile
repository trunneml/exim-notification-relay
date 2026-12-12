# renovate: datasource=docker depName=alpine
FROM docker.io/alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

# renovate: datasource=repology depName=alpine_3_25/exim versioning=loose
ARG EXIM_VERSION=4.100.3-r0

# EXIM_VERSION is a marker, not a pin: Alpine keeps only the newest build per
# branch, so an exact pin would fail every build once a fix is out.
# Referencing it in this RUN makes a marker change rebuild the layer.
# The guard stops a different exim major version; a newer patch or -rN only warns.
RUN apk --no-cache add exim tini && \
    installed=$(apk info -e -v exim) && installed=${installed#exim-} && \
    if [ "${installed%%.*}" != "${EXIM_VERSION%%.*}" ]; then \
      echo "exim major mismatch: installed $installed, marker $EXIM_VERSION" >&2; exit 1; \
    elif [ "$installed" != "$EXIM_VERSION" ]; then \
      echo "WARNING: exim installed $installed, marker $EXIM_VERSION" >&2; \
    fi && \
    mkdir /var/spool/exim && \
    chmod 777 /var/spool/exim && \
    ln -sf /dev/stdout /var/log/exim/mainlog && \
    ln -sf /dev/stderr /var/log/exim/panic && \
    ln -sf /dev/stderr /var/log/exim/reject && \
    chmod 0755 /usr/sbin/exim

COPY exim.conf /etc/exim/exim.conf

# Regardless of the permissions of the original `exim.conf` file in the build context,
# ensure that the `/etc/exim/exim.conf` configuration file is not writable by the Exim user.
# Otherwise, we'll get an Exim panic:
# > Exim configuration file /etc/exim/exim.conf has the wrong owner, group, or mode
RUN chmod 664 /etc/exim/exim.conf

USER exim
EXPOSE 587

CMD ["exim", "-bdf", "-q15m"]