# DartScore LAN discovery

This isolated Docker Compose service announces _dartscore._tcp.local. on the IPv4 interface selected by DART_LAN_IP. The Apple client uses the ip TXT field as a candidate and checks HTTPS on 8443 with the bundled CA and the IP subject alternative name. The service publishes no keys or credentials. It uses host networking for mDNS and does not need the database, Docker socket or application volumes.

From this directory on a build machine with network access, download the Linux x86_64 wheels, then transfer this directory including wheels to ~/minihub/stacks/dartcounter-discovery on MiniHub.

    python3 -m pip download --only-binary=:all: --platform manylinux_2_17_x86_64 --platform manylinux_2_28_x86_64 --python-version 312 --implementation cp zeroconf==0.154.1 ifaddr==0.2.0 -d wheels
    docker compose -f compose.yml up -d --build

Verify from a Mac on the LAN with dns-sd -L 'DartScore MiniHub' _dartscore._tcp local. Stop with docker compose -f compose.yml down from this discovery directory. The API and TV services remain independently available.

Reserve 192.168.2.2 for this deployment. For address changes, update the API origin, TLS identity, interface binding and announcement together. A new origin requires an explicit login. To rotate the CA, ship the verified replacement public DER as MiniHubNext.cer in a signed app update ahead of the server switch. Retire the old anchor after migration. Never distribute the private key. The browser still uses its own trust store.
