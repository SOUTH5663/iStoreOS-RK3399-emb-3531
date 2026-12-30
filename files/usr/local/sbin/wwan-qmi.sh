#!/bin/sh
# CLM920-NC5 (05c6:9025) QMI 自动拨号：插卡即用，不插卡不影响启动
# 继承 Armbian 版 wwan-qmi.sh 策略：公网保活，连续 3 次失败才重拨
APN="cmnet"
CDM="/dev/cdc-wdm0"
WWAN="wwan0"
fail=0
log() { logger -t wwan-qmi "$*"; }
qmi() { uqmi -s -d "$CDM" "$@" 2>/dev/null; }

wait_modem() {
	n=0
	while [ $n -lt 60 ]; do
		[ -c "$CDM" ] && [ -d "/sys/class/net/$WWAN" ] && return 0
		sleep 2
		n=$((n + 1))
	done
	return 1
}

dial() {
	ip link set "$WWAN" down 2>/dev/null
	[ -f "/sys/class/net/$WWAN/qmi/raw_ip" ] && echo Y > "/sys/class/net/$WWAN/qmi/raw_ip"
	ip link set "$WWAN" up

	echo "$(qmi --get-sim-status)" | grep -q '"sim_state": "ready"' || return 1
	echo "$(qmi --get-serving-system)" | grep -q '"registration": "registered"' || return 1
	qmi --start-network --apn "$APN" --ip-family ipv4 --autoconnect >/dev/null || return 1
	sleep 2

	cfg="$(qmi --get-current-settings)" || return 1
	ip="$(echo "$cfg" | jsonfilter -e '@.ipv4.ip' 2>/dev/null)"
	gw="$(echo "$cfg" | jsonfilter -e '@.ipv4.gateway' 2>/dev/null)"
	[ -n "$ip" ] && [ -n "$gw" ] || return 1

	ip addr flush dev "$WWAN" 2>/dev/null
	ip addr add "$ip/32" peer "$gw" dev "$WWAN"
	ip route replace default via "$gw" dev "$WWAN" metric 200
	log "connected: ip=$ip gw=$gw apn=$APN"
	return 0
}

wait_modem || exit 0
while :; do
	if ! dial; then
		log "dial failed, retry in 30s"
		sleep 30
		continue
	fi
	while :; do
		sleep 60
		if ping -I "$WWAN" -c 2 -W 3 223.5.5.5 >/dev/null 2>&1; then
			fail=0
		else
			fail=$((fail + 1))
			log "keepalive failed ($fail/3)"
			[ "$fail" -ge 3 ] && break
		fi
	done
	log "reconnecting"
	ip route del default dev "$WWAN" 2>/dev/null
	sleep 5
done
