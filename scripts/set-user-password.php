#!/usr/bin/env php
<?php
/**
 * Lab helper: set a SuiteCRM user's password by writing user_hash directly.
 *
 * Needs database access from the host. Only here so the demo can carry on
 * past step 1; a remote attacker does not get to do this.
 */
$user = $argv[1] ?? 'auditor8';
$pass = $argv[2] ?? 'Auditor@1234567890!';

$hash = password_hash(strtolower(md5($pass)), PASSWORD_DEFAULT);

$host = getenv('DB_HOST') ?: 'mariadb';
$name = getenv('DB_NAME') ?: 'suitecrm';
$dbUser = getenv('DB_USER') ?: 'suitecrm';
$dbPass = getenv('DB_PASS') ?: 'SuitecrmLabDb@2026';

$pdo = new PDO(
    "mysql:host={$host};dbname={$name};charset=utf8mb4",
    $dbUser,
    $dbPass,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);
$st = $pdo->prepare('UPDATE users SET user_hash = ? WHERE user_name = ?');
$st->execute([$hash, $user]);
echo $st->rowCount() ? "updated $user\n" : "no row for $user\n";
