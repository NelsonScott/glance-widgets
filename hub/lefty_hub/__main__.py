"""python -m lefty_hub: serve the hub on every address in LEFTY_BIND (loopback and Tailscale only), port LEFTY_PORT.

Same binding as ~/projects/journal: one listening socket per address, one uvicorn process. At boot the user unit can
start before tailscaled has put its address on tailscale0; such an address is bound with IP_FREEBIND and starts
answering the moment it appears, so loopback is never taken down by a systemd retry loop.
Exit 2 = config error (no token, a bind that is not loopback/Tailscale): restarting cannot help.
"""

from __future__ import annotations

import errno
import ipaddress
import logging
import socket
import sys

import uvicorn

from .app import create_app
from .config import ConfigError, from_env

IP_FREEBIND = getattr(socket, "IP_FREEBIND", 15)
IPV6_FREEBIND = getattr(socket, "IPV6_FREEBIND", 78)


def bind_listen(host: str, port: int, backlog: int = 128) -> tuple[socket.socket, bool]:
    fam = socket.AF_INET6 if ":" in host else socket.AF_INET
    s = socket.socket(fam, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    pending = False
    try:
        try:
            s.bind((host, port))
        except OSError as e:
            if e.errno != errno.EADDRNOTAVAIL or ipaddress.ip_address(host).is_loopback:
                raise
            if fam == socket.AF_INET6:
                s.setsockopt(socket.IPPROTO_IPV6, IPV6_FREEBIND, 1)
            else:
                s.setsockopt(socket.IPPROTO_IP, IP_FREEBIND, 1)
            s.bind((host, port))
            pending = True
        s.listen(backlog)
    except BaseException:
        s.close()
        raise
    return s, pending


def main() -> int:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    try:
        cfg = from_env()
    except ConfigError as e:
        print(f"lefty-hub: {e}", file=sys.stderr)
        return 2
    app = create_app(cfg)
    socks = []
    for host in cfg.binds:
        try:
            s, pending = bind_listen(host, cfg.port)
        except OSError as e:
            print(f"lefty-hub: cannot bind {host}:{cfg.port}: {e}", file=sys.stderr)
            for o in socks:
                o.close()
            return 3
        if pending:
            print(f"lefty-hub: {host} is not on any interface yet (Tailscale not up?); listening anyway",
                  file=sys.stderr, flush=True)
        socks.append(s)
    where = ", ".join(f"{h}:{cfg.port}" for h in cfg.binds)
    print(f"lefty-hub: listening on {where}{' (MOCK: fixtures only, nothing real)' if cfg.mock else ''}", flush=True)
    # access_log off: request lines would carry nothing secret, but they are noise every 10 s from a widget
    config = uvicorn.Config(app, log_level="info", access_log=False, timeout_graceful_shutdown=5,
                            limit_concurrency=64, proxy_headers=False, server_header=False)
    uvicorn.Server(config).run(sockets=socks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
