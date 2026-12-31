"""Advertise only the configured LAN interface. No credentials or pairing data."""
import os
import signal
import threading
from zeroconf import IPVersion, ServiceInfo, Zeroconf

ip = os.environ["DART_LAN_IP"]
kind = "_dartscore._tcp.local."
info = ServiceInfo(kind, "DartScore MiniHub." + kind, port=8443,
                   server="dartscore-minihub.local.", parsed_addresses=[ip],
                   properties={"ip": ip, "path": "/darts/"})
stop = threading.Event()
for sig in (signal.SIGINT, signal.SIGTERM):
    signal.signal(sig, lambda *_: stop.set())
with Zeroconf(interfaces=[ip], ip_version=IPVersion.V4Only) as service:
    service.register_service(info)
    try:
        stop.wait()
    finally:
        service.unregister_service(info)
