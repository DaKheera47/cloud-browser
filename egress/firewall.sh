#!/bin/bash
set -euo pipefail

# Optionally block the host's public IPv4 to prevent access via router hairpin NAT.
wan_rule=''
if [[ -f /config/wan-ip ]]; then
  wan_ip=$(</config/wan-ip)
  wan_ip=${wan_ip%$'\r'}
  if [[ ! $wan_ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    echo 'Expected one IPv4 address in egress/wan-ip.' >&2
    exit 1
  fi
  wan_rule="-A OUTPUT -d $wan_ip/32 -j REJECT"
fi

# Install policy atomically in this network namespace only. The browser does
# not receive NET_ADMIN or NET_RAW and cannot change these rules.
iptables-restore <<RULES
*filter
:INPUT DROP [0:0]
:FORWARD DROP [0:0]
:OUTPUT DROP [0:0]
-A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
-A INPUT -i lo -d 127.0.0.1/32 -j ACCEPT
-A INPUT -i eth0 -s 172.30.247.1/32 -p tcp --dport 3000 -j ACCEPT
-A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
-A OUTPUT -o lo -d 127.0.0.1/32 -j ACCEPT
-A OUTPUT -d 0.0.0.0/8 -j REJECT
-A OUTPUT -d 10.0.0.0/8 -j REJECT
-A OUTPUT -d 26.0.0.0/8 -j REJECT
-A OUTPUT -d 100.64.0.0/10 -j REJECT
-A OUTPUT -d 127.0.0.0/8 -j REJECT
-A OUTPUT -d 169.254.0.0/16 -j REJECT
-A OUTPUT -d 172.16.0.0/12 -j REJECT
-A OUTPUT -d 192.0.0.0/24 -j REJECT
-A OUTPUT -d 192.0.2.0/24 -j REJECT
-A OUTPUT -d 192.88.99.0/24 -j REJECT
-A OUTPUT -d 192.168.0.0/16 -j REJECT
-A OUTPUT -d 198.18.0.0/15 -j REJECT
-A OUTPUT -d 198.51.100.0/24 -j REJECT
-A OUTPUT -d 203.0.113.0/24 -j REJECT
-A OUTPUT -d 224.0.0.0/3 -j REJECT
$wan_rule
-A OUTPUT -d 1.1.1.1/32 -p udp --dport 53 -j ACCEPT
-A OUTPUT -d 1.1.1.1/32 -p tcp --dport 53 -j ACCEPT
-A OUTPUT -p tcp -m multiport --dports 80,443 -j ACCEPT
-A OUTPUT -j REJECT
COMMIT
RULES

ip6tables-restore <<'RULES'
*filter
:INPUT DROP [0:0]
:FORWARD DROP [0:0]
:OUTPUT DROP [0:0]
COMMIT
RULES

# Publish readiness via a reserved route within this specific namespace.
# Docker daemon restarts do not necessarily honor Compose dependency order.
ip route replace blackhole 192.0.2.1/32
exec sleep infinity
