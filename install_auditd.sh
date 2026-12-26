#!/bin/bash
# Phase 6 - HIDS auditd sur debian37 (detecte l'escalade root, faille 4).
# A lancer : sudo bash install_auditd.sh
set -e
WS="http://localhost/cinema/uploads/shell.php"

echo "=== [1/3] Installation auditd ==="
apt-get update
apt-get install -y auditd audispd-plugins

echo
echo "=== [2/3] Regles de detection d'escalade ==="
cat > /etc/audit/rules.d/privesc.rules <<'RULES'
## Faille 4 - escalade de privileges
# execution du binaire SUID plante
-w /usr/local/bin/tms-maint -p x -k suid_exec
# modification des fichiers sudo
-w /etc/sudoers -p wa -k sudoers
-w /etc/sudoers.d/ -p wa -k sudoers
# acces/ecriture sur des fichiers sensibles
-w /etc/shadow -p wa -k shadow
-w /root -p wa -k root_write
# toute execution de commande lancee par www-data (webshell / RCE)
-a always,exit -F arch=b64 -S execve -F uid=33 -k webshell_exec
-a always,exit -F arch=b32 -S execve -F uid=33 -k webshell_exec
# processus qui devient root (uid != euid, euid=0) = escalade reussie
-a always,exit -F arch=b64 -S execve -C uid!=euid -F euid=0 -k priv_esc
RULES
augenrules --load
systemctl enable --now auditd >/dev/null 2>&1 || service auditd restart || true
echo "--- regles chargees ---"
auditctl -l | grep -E "tms-maint|sudoers|shadow|root|execve" || true

echo
echo "=== [3/3] On rejoue l'attaque via le webshell, puis on verifie la detection ==="
curl -s -G "$WS" --data-urlencode "c=id" >/dev/null
curl -s -G "$WS" --data-urlencode "c=/usr/local/bin/tms-maint -p -c id" >/dev/null
curl -s -G "$WS" --data-urlencode "c=sudo /usr/bin/awk 'BEGIN{system(\"id\")}'" >/dev/null
sleep 2

echo "--- [suid_exec] execution de tms-maint reperee par auditd ---"
ausearch -k suid_exec -ts recent -i 2>/dev/null | grep -E "type=(SYSCALL|PROCTITLE)" | tail -n 3 || echo "(rien)"
echo
echo "--- [priv_esc] processus devenu root (euid=0) ---"
ausearch -k priv_esc -ts recent -i 2>/dev/null | grep -E "comm=|exe=" | tail -n 4 || echo "(rien)"
echo
echo "--- [webshell_exec] commandes lancees par www-data (uid=33) ---"
ausearch -k webshell_exec -ts recent -i 2>/dev/null | grep -E "proctitle=|comm=" | tail -n 6 || echo "(rien)"
echo
echo "--- sudo dans /var/log/auth.log (www-data -> awk) ---"
grep -aE "sudo.*www-data.*COMMAND" /var/log/auth.log 2>/dev/null | tail -n 3 || echo "(voir /var/log/auth.log)"
echo
echo "=== FIN : auditd detecte l'escalade (faille 4) ==="
