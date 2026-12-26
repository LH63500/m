#!/bin/bash
# Phase 6 - WAF : ModSecurity + OWASP CRS sur debian37. A lancer : sudo bash install_waf.sh
set -e
echo "=== [1/4] Installation ModSecurity + OWASP CRS ==="
apt-get update
apt-get install -y libapache2-mod-security2 modsecurity-crs

echo
echo "=== [2/4] Activation du moteur de regles (blocage) ==="
cp -n /etc/modsecurity/modsecurity.conf-recommended /etc/modsecurity/modsecurity.conf
cp /etc/modsecurity/modsecurity.conf /etc/modsecurity/modsecurity.conf.bak.$(date +%s)
sed -i 's/^SecRuleEngine .*/SecRuleEngine On/' /etc/modsecurity/modsecurity.conf
grep -E "^SecRuleEngine" /etc/modsecurity/modsecurity.conf

echo
echo "=== [3/4] Chargement de l'OWASP CRS ==="
if grep -rslE "owasp-crs.load|crs-setup" /etc/apache2 /etc/modsecurity 2>/dev/null | grep -q . ; then
  echo "[*] CRS deja inclus par le paquet, rien a ajouter"
elif [ -f /usr/share/modsecurity-crs/owasp-crs.load ]; then
  echo "IncludeOptional /usr/share/modsecurity-crs/owasp-crs.load" > /etc/modsecurity/crs-include.conf
  echo "[*] CRS branche via /etc/modsecurity/crs-include.conf"
else
  echo "[!] owasp-crs.load introuvable"
fi
a2enmod security2 >/dev/null 2>&1 || true

echo
echo "=== [4/4] Test de config puis redemarrage ==="
if apache2ctl configtest 2>&1 | grep -qi "Syntax OK"; then
  systemctl restart apache2
  echo "[OK] Apache redemarre, ModSecurity actif (blocage ON)"
else
  echo "[ERREUR] configtest KO, on retire notre include et on revient en arriere :"
  apache2ctl configtest || true
  rm -f /etc/modsecurity/crs-include.conf
  apache2ctl configtest && systemctl restart apache2 || true
  exit 1
fi

echo
echo "=== VERIFICATION : les attaques doivent etre bloquees (403), le site normal rester 200 ==="
echo -n "accueil legitime   : "; curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost/cinema/
echo -n "SQLi sur login     : "; curl -s -o /dev/null -w "HTTP %{http_code}\n" --data-urlencode "username=admin' OR '1'='1" --data-urlencode "password=x" http://localhost/cinema/login.php
echo -n "payload RCE en URL : "; curl -s -o /dev/null -w "HTTP %{http_code}\n" "http://localhost/cinema/?x=/bin/bash;id"
echo
echo "--- dernieres alertes ModSecurity ---"
grep -aiE "Matched|ModSecurity: (Warning|Access denied)" /var/log/apache2/error.log 2>/dev/null | tail -n 6 || true
echo "(journal complet : /var/log/apache2/modsec_audit.log)"
echo
echo "=== FIN : WAF ModSecurity + CRS en place ==="
echo "Note : si le WAF bloque du trafic legitime, repasser en DetectionOnly :"
echo "  sed -i 's/^SecRuleEngine .*/SecRuleEngine DetectionOnly/' /etc/modsecurity/modsecurity.conf && systemctl reload apache2"
