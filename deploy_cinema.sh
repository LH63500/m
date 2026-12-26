#!/bin/bash
# Deploiement site CinePhoria sur debian37 (.20). A lancer avec: sudo bash deploy_cinema.sh
set -e
echo "[*] Installation de la pile LAMP..."
apt-get update
apt-get install -y apache2 php libapache2-mod-php php-mysqli mariadb-server
systemctl enable --now apache2 mariadb
DIR=/var/www/html/cinema
mkdir -p "$DIR/uploads"
cat > $DIR/config.php <<'CINEPHORIA_EOF'
<?php
$DB_HOST = 'localhost';
$DB_USER = 'cinema';
$DB_PASS = 'cinema';
$DB_NAME = 'cinephoria';

$conn = mysqli_connect($DB_HOST, $DB_USER, $DB_PASS, $DB_NAME);
if (!$conn) {
    die('Erreur base de donnees : ' . mysqli_connect_error());
}

define('JWT_SECRET', 'cinephoria_secret');
?>
CINEPHORIA_EOF
cat > $DIR/jwt.php <<'CINEPHORIA_EOF'
<?php
function b64url_encode($data) {
    return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
}

function b64url_decode($data) {
    return base64_decode(strtr($data, '-_', '+/'));
}

function jwt_encode($payload) {
    $header = json_encode(array('alg' => 'HS256', 'typ' => 'JWT'));
    $p = json_encode($payload);
    $segments = b64url_encode($header) . '.' . b64url_encode($p);
    $sig = hash_hmac('sha256', $segments, JWT_SECRET, true);
    return $segments . '.' . b64url_encode($sig);
}

function jwt_decode($token) {
    $parts = explode('.', $token);
    if (count($parts) < 2) {
        return false;
    }
    $header = json_decode(b64url_decode($parts[0]), true);
    $payload = json_decode(b64url_decode($parts[1]), true);

    if (isset($header['alg']) && strtolower($header['alg']) === 'none') {
        return $payload;
    }

    $segments = $parts[0] . '.' . $parts[1];
    $sig = b64url_encode(hash_hmac('sha256', $segments, JWT_SECRET, true));
    if (isset($parts[2]) && hash_equals($sig, $parts[2])) {
        return $payload;
    }
    return false;
}
?>
CINEPHORIA_EOF
cat > $DIR/header.php <<'CINEPHORIA_EOF'
<?php
if (session_status() === PHP_SESSION_NONE) {
    session_start();
}
?>
<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<title>CinéPhoria — Réservation en ligne</title>
<style>
body { font-family: Arial, sans-serif; margin: 0; background:#f4f4f7; color:#222; }
header { background:#1b1b2f; color:#fff; padding:15px 30px; }
header a { color:#e0e0ff; margin-right:20px; text-decoration:none; }
.container { max-width:900px; margin:30px auto; background:#fff; padding:25px; border-radius:8px; box-shadow:0 1px 4px rgba(0,0,0,.1); }
.film { border-bottom:1px solid #eee; padding:12px 0; }
input, button { padding:8px; margin:5px 0; }
button { background:#1b1b2f; color:#fff; border:none; cursor:pointer; border-radius:4px; }
table { width:100%; border-collapse:collapse; }
th, td { text-align:left; padding:8px; border-bottom:1px solid #eee; }
</style>
</head>
<body>
<header>
<strong>CinéPhoria</strong>
<a href="index.php">Films</a>
<a href="dashboard.php">Mes réservations</a>
<?php if (isset($_SESSION['user_id'])): ?>
<a href="upload.php">Justificatif</a>
<a href="logout.php">Déconnexion (<?php echo htmlspecialchars($_SESSION['username']); ?>)</a>
<?php else: ?>
<a href="login.php">Connexion</a>
<?php endif; ?>
</header>
<div class="container">
CINEPHORIA_EOF
cat > $DIR/index.php <<'CINEPHORIA_EOF'
<?php require 'config.php'; require 'header.php'; ?>
<h1>Séances à l'affiche</h1>
<?php
$res = mysqli_query($conn, "SELECT * FROM films ORDER BY horaire");
while ($f = mysqli_fetch_assoc($res)) {
    echo '<div class="film">';
    echo '<strong>' . htmlspecialchars($f['titre']) . '</strong> — ';
    echo htmlspecialchars($f['salle']) . ' — ' . htmlspecialchars($f['horaire']);
    echo ' — ' . htmlspecialchars($f['prix']) . ' €';
    echo '</div>';
}
?>
<p>Connectez-vous pour réserver vos places.</p>
</div></body></html>
CINEPHORIA_EOF
cat > $DIR/login.php <<'CINEPHORIA_EOF'
<?php
require 'config.php';
require 'jwt.php';
if (session_status() === PHP_SESSION_NONE) { session_start(); }

$erreur = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $u = $_POST['username'];
    $p = $_POST['password'];
    $q = "SELECT * FROM users WHERE username = '$u' AND password = '$p'";
    $res = mysqli_query($conn, $q);
    if ($res && mysqli_num_rows($res) > 0) {
        $user = mysqli_fetch_assoc($res);
        $_SESSION['user_id'] = $user['id'];
        $_SESSION['username'] = $user['username'];
        $token = jwt_encode(array('user_id' => (int)$user['id'], 'username' => $user['username']));
        setcookie('token', $token, 0, '/');
        header('Location: dashboard.php');
        exit;
    } else {
        $erreur = 'Identifiants invalides.';
    }
}
require 'header.php';
?>
<h1>Connexion</h1>
<?php if ($erreur) echo '<p style="color:red">' . htmlspecialchars($erreur) . '</p>'; ?>
<form method="post">
<input name="username" placeholder="Nom d'utilisateur"><br>
<input type="password" name="password" placeholder="Mot de passe"><br>
<button type="submit">Se connecter</button>
</form>
</div></body></html>
CINEPHORIA_EOF
cat > $DIR/logout.php <<'CINEPHORIA_EOF'
<?php
session_start();
session_destroy();
setcookie('token', '', time() - 3600, '/');
header('Location: index.php');
exit;
?>
CINEPHORIA_EOF
cat > $DIR/dashboard.php <<'CINEPHORIA_EOF'
<?php
require 'config.php';
require 'header.php';
if (!isset($_SESSION['user_id'])) {
    header('Location: login.php');
    exit;
}
$uid = $_SESSION['user_id'];
?>
<h1>Mes réservations</h1>
<table>
<tr><th>Réservation</th><th>Film</th><th>Places</th><th>Statut</th><th></th></tr>
<?php
$q = "SELECT r.id, f.titre, r.places, r.statut FROM reservations r
      JOIN films f ON f.id = r.film_id WHERE r.user_id = $uid";
$res = mysqli_query($conn, $q);
while ($r = mysqli_fetch_assoc($res)) {
    echo '<tr>';
    echo '<td>#' . $r['id'] . '</td>';
    echo '<td>' . htmlspecialchars($r['titre']) . '</td>';
    echo '<td>' . $r['places'] . '</td>';
    echo '<td>' . htmlspecialchars($r['statut']) . '</td>';
    echo '<td><a href="reservation.php?id=' . $r['id'] . '">Détail</a></td>';
    echo '</tr>';
}
?>
</table>
</div></body></html>
CINEPHORIA_EOF
cat > $DIR/reservation.php <<'CINEPHORIA_EOF'
<?php
require 'config.php';
require 'header.php';
if (!isset($_SESSION['user_id'])) {
    header('Location: login.php');
    exit;
}
$id = $_GET['id'];
$q = "SELECT r.*, f.titre, f.salle, f.horaire, u.username, u.email
      FROM reservations r
      JOIN films f ON f.id = r.film_id
      JOIN users u ON u.id = r.user_id
      WHERE r.id = $id";
$res = mysqli_query($conn, $q);
$r = $res ? mysqli_fetch_assoc($res) : null;
?>
<h1>Détail de la réservation</h1>
<?php if ($r): ?>
<p><strong>Réservation :</strong> #<?php echo htmlspecialchars($r['id']); ?></p>
<p><strong>Client :</strong> <?php echo htmlspecialchars($r['username']); ?> (<?php echo htmlspecialchars($r['email']); ?>)</p>
<p><strong>Film :</strong> <?php echo htmlspecialchars($r['titre']); ?> — <?php echo htmlspecialchars($r['salle']); ?></p>
<p><strong>Séance :</strong> <?php echo htmlspecialchars($r['horaire']); ?></p>
<p><strong>Places :</strong> <?php echo htmlspecialchars($r['places']); ?></p>
<p><strong>Statut :</strong> <?php echo htmlspecialchars($r['statut']); ?></p>
<?php else: ?>
<p>Réservation introuvable.</p>
<?php endif; ?>
</div></body></html>
CINEPHORIA_EOF
cat > $DIR/api.php <<'CINEPHORIA_EOF'
<?php
require 'config.php';
require 'jwt.php';
header('Content-Type: application/json');

$token = null;
if (isset($_SERVER['HTTP_AUTHORIZATION'])) {
    $token = str_replace('Bearer ', '', $_SERVER['HTTP_AUTHORIZATION']);
} elseif (isset($_COOKIE['token'])) {
    $token = $_COOKIE['token'];
}

$claims = $token ? jwt_decode($token) : false;
if (!$claims || !isset($claims['user_id'])) {
    http_response_code(401);
    echo json_encode(array('error' => 'token invalide'));
    exit;
}

$uid = (int)$claims['user_id'];
$q = "SELECT r.id, f.titre, r.places, r.statut, u.username, u.email
      FROM reservations r
      JOIN films f ON f.id = r.film_id
      JOIN users u ON u.id = r.user_id
      WHERE r.user_id = $uid";
$res = mysqli_query($conn, $q);
$out = array();
while ($row = mysqli_fetch_assoc($res)) {
    $out[] = $row;
}
echo json_encode($out);
?>
CINEPHORIA_EOF
cat > $DIR/upload.php <<'CINEPHORIA_EOF'
<?php
require 'config.php';
require 'header.php';
if (!isset($_SESSION['user_id'])) {
    header('Location: login.php');
    exit;
}

$msg = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_FILES['justificatif'])) {
    $dir = __DIR__ . '/uploads/';
    if (!is_dir($dir)) { mkdir($dir, 0777, true); }
    $dest = $dir . basename($_FILES['justificatif']['name']);
    if (move_uploaded_file($_FILES['justificatif']['tmp_name'], $dest)) {
        $url = 'uploads/' . basename($_FILES['justificatif']['name']);
        $msg = 'Fichier enregistré : <a href="' . $url . '">' . htmlspecialchars($url) . '</a>';
    } else {
        $msg = 'Échec de l\'envoi.';
    }
}
?>
<h1>Envoyer un justificatif</h1>
<p>Justificatif de réduction (étudiant, CE, etc.).</p>
<?php if ($msg) echo '<p>' . $msg . '</p>'; ?>
<form method="post" enctype="multipart/form-data">
<input type="file" name="justificatif"><br>
<button type="submit">Envoyer</button>
</form>
</div></body></html>
CINEPHORIA_EOF
cat > /tmp/db.sql <<'CINEPHORIA_EOF'
CREATE DATABASE IF NOT EXISTS cinephoria CHARACTER SET utf8mb4;
CREATE USER IF NOT EXISTS 'cinema'@'localhost' IDENTIFIED BY 'cinema';
GRANT ALL PRIVILEGES ON cinephoria.* TO 'cinema'@'localhost';
FLUSH PRIVILEGES;

USE cinephoria;

DROP TABLE IF EXISTS reservations;
DROP TABLE IF EXISTS films;
DROP TABLE IF EXISTS users;

CREATE TABLE users (
    id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(64) NOT NULL,
    password VARCHAR(128) NOT NULL,
    email VARCHAR(128),
    is_admin TINYINT DEFAULT 0
);

CREATE TABLE films (
    id INT AUTO_INCREMENT PRIMARY KEY,
    titre VARCHAR(128),
    salle VARCHAR(16),
    horaire VARCHAR(32),
    prix DECIMAL(5,2)
);

CREATE TABLE reservations (
    id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT,
    film_id INT,
    places INT,
    statut VARCHAR(32) DEFAULT 'confirmee',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO users (username, password, email, is_admin) VALUES
('admin',   'cinema2024',   'admin@cinephoria.local', 1),
('alice',   'azerty',       'alice@mail.local',       0),
('bob',     'password123',  'bob@mail.local',         0),
('charlie', 'soleil',       'charlie@mail.local',     0);

INSERT INTO films (titre, salle, horaire, prix) VALUES
('Les Gardiens du Temps', 'Salle 1', '2026-12-18 20:30', 9.50),
('Nuit Polaire',          'Salle 2', '2026-12-18 18:00', 8.00),
('Le Dernier Projecteur', 'Salle 3', '2026-12-19 21:00', 10.00);

INSERT INTO reservations (user_id, film_id, places, statut) VALUES
(2, 1, 2, 'confirmee'),
(3, 2, 1, 'confirmee'),
(4, 3, 4, 'en_attente'),
(1, 1, 1, 'confirmee');
CINEPHORIA_EOF
chown -R www-data:www-data "$DIR"
chmod -R 755 "$DIR"
chmod 777 "$DIR/uploads"
mysql < /tmp/db.sql
echo "[OK] Site deploye dans $DIR et base cinephoria creee."
echo "Test depuis la Kali: http://192.168.2.20/cinema/"
