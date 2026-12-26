#!/bin/bash
# Phase 6 - remontee des logs debian37 vers Splunk .50 via le Universal Forwarder.
# A lancer : sudo bash config_splunk_uf.sh
set -e
SPL=/opt/splunkforwarder
LOCAL=$SPL/etc/system/local
mkdir -p "$LOCAL"

echo "=== Config existante ==="
echo "--- outputs.conf ---"; cat "$LOCAL/outputs.conf" 2>/dev/null || echo "(absent)"
echo "--- inputs.conf ---";  cat "$LOCAL/inputs.conf"  2>/dev/null || echo "(absent)"

echo
echo "=== Destination indexeur 192.168.2.50:9997 ==="
if grep -q "192.168.2.50" "$LOCAL/outputs.conf" 2>/dev/null; then
  echo "[*] outputs.conf cible deja .50, inchange"
else
  [ -f "$LOCAL/outputs.conf" ] && cp "$LOCAL/outputs.conf" "$LOCAL/outputs.conf.bak.$(date +%s)"
  cat > "$LOCAL/outputs.conf" <<CONF
[tcpout]
defaultGroup = cinema_idx

[tcpout:cinema_idx]
server = 192.168.2.50:9997
CONF
  echo "[OK] outputs.conf -> 192.168.2.50:9997"
fi

echo
echo "=== Inputs : logs a remonter ==="
[ -f "$LOCAL/inputs.conf" ] && cp "$LOCAL/inputs.conf" "$LOCAL/inputs.conf.bak.$(date +%s)"
cat > "$LOCAL/inputs.conf" <<CONF
[monitor:///var/log/apache2/modsec_audit.log]
sourcetype = modsecurity
index = main

[monitor:///var/log/apache2/error.log]
sourcetype = apache:error
index = main

[monitor:///var/log/audit/audit.log]
sourcetype = linux:audit
index = main

[monitor:///var/log/auth.log]
sourcetype = linux:auth
index = main
CONF
echo "[OK] inputs.conf ecrit (modsec_audit, error, audit, auth)"

echo
echo "=== Droits de lecture du forwarder ==="
SPLPID=$(pgrep -f "$SPL/bin/splunkd" | head -1)
SPLUSER=$(ps -o user= -p "$SPLPID" 2>/dev/null | tr -d ' ')
echo "splunkd tourne en tant que : ${SPLUSER:-inconnu}"
if [ -n "$SPLUSER" ] && [ "$SPLUSER" != "root" ]; then
  usermod -aG adm "$SPLUSER" || true
  chgrp adm /var/log/audit/audit.log 2>/dev/null || true
  chmod 640 /var/log/audit/audit.log 2>/dev/null || true
  echo "[*] $SPLUSER ajoute au groupe adm (+ audit.log lisible par adm)"
fi
ls -l /var/log/apache2/modsec_audit.log /var/log/audit/audit.log /var/log/auth.log 2>/dev/null

echo
echo "=== Redemarrage du forwarder ==="
"$SPL/bin/splunk" restart

echo
echo "=== Verif connexion a l'indexeur (.50:9997) ==="
sleep 6
grep -iE "192.168.2.50|9997|Connected to idx|TcpOutputProc" "$SPL/var/log/splunk/splunkd.log" 2>/dev/null | tail -n 5 || echo "(voir $SPL/var/log/splunk/splunkd.log)"

echo
echo "=== FIN : UF configure. Verifier cote Splunk .50 (recherche) : ==="
echo '  index=main sourcetype=modsecurity        -> alertes WAF'
echo '  index=main sourcetype=linux:audit        -> auditd (escalade)'
echo '  index=main sourcetype=linux:auth         -> sudo www-data'
