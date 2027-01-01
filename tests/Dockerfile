FROM debian:trixie-slim
RUN printf '#!/bin/sh\nexit 101\n' >/usr/sbin/policy-rc.d && chmod +x /usr/sbin/policy-rc.d && apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends systemd nginx rtl-sdr multimon-ng python3 logrotate curl sysvinit-utils sudo && useradd -m tester
