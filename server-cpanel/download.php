<?php
/**
 * Tracked app download endpoint:
 *   /download.php?platform=android  (or /download/android)
 *   /download.php?platform=windows  (or /download/windows)
 *   /download.php?platform=macos    (future)
 *   /download.php?platform=ios      (future)
 *
 * Logs per-platform download metrics to SQLite/MySQL and streams the file cleanly.
 */

declare(strict_types=1);

require_once __DIR__ . '/db.php';

$platform = strtolower(preg_replace('/[^a-z0-9_-]/i', '', (string)($_GET['platform'] ?? '')));
$catalog = khs_download_catalog();

if (!isset($catalog[$platform]) || empty($catalog[$platform]['filename'])) {
    http_response_code(404);
    header('Content-Type: text/plain; charset=utf-8');
    echo 'این نسخه هنوز برای دانلود منتشر نشده است.';
    exit;
}

$entry = $catalog[$platform];
$filename = basename((string)$entry['filename']);
$filePath = __DIR__ . '/downloads/' . $filename;

if (!is_file($filePath) || !is_readable($filePath)) {
    http_response_code(404);
    header('Content-Type: text/plain; charset=utf-8');
    echo 'فایل دانلود روی سرور پیدا نشد.';
    exit;
}

// Only log real downloads (avoid double-counting partial HTTP Range chunks beyond byte 0)
$rangeHeader = $_SERVER['HTTP_RANGE'] ?? '';
$isInitialRequest = ($rangeHeader === '' || preg_match('/^bytes=0-/i', $rangeHeader));
if ($isInitialRequest && ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'GET') {
    try {
        $pdo = khs_db();
        $ip = $_SERVER['HTTP_CF_CONNECTING_IP']
            ?? explode(',', (string)($_SERVER['HTTP_X_FORWARDED_FOR'] ?? ''))[0]
            ?: ($_SERVER['REMOTE_ADDR'] ?? 'unknown');
        $ipHash = hash('sha256', 'dl|' . trim($ip));
        $ua = mb_substr((string)($_SERVER['HTTP_USER_AGENT'] ?? ''), 0, 240);
        $now = (int) floor(microtime(true) * 1000);

        $stmt = $pdo->prepare(
            'INSERT INTO download_events (platform, version, filename, ip_hash, user_agent, created_at)
             VALUES (?, ?, ?, ?, ?, ?)'
        );
        $stmt->execute([$platform, (string)$entry['version'], $filename, $ipHash, $ua, $now]);
    } catch (Throwable $e) {
        // Never block a user's download if analytics logging encounters a transient lock
    }
}

$size = filesize($filePath);
$mime = (string)($entry['mime'] ?? 'application/octet-stream');

if (function_exists('set_time_limit')) {
    @set_time_limit(0);
}
while (ob_get_level() > 0) {
    @ob_end_clean();
}

header('Content-Type: ' . $mime);
header('Content-Disposition: attachment; filename="' . $filename . '"');
header('Accept-Ranges: bytes');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: public, max-age=3600');

$start = 0;
$end = $size - 1;
if ($rangeHeader !== '' && preg_match('/bytes=(\d*)-(\d*)/i', $rangeHeader, $m)) {
    if ($m[1] !== '') $start = max(0, (int)$m[1]);
    if ($m[2] !== '') $end = min($size - 1, (int)$m[2]);
    if ($start > $end || $start >= $size) {
        http_response_code(416);
        header("Content-Range: bytes */$size");
        exit;
    }
    http_response_code(206);
    header("Content-Range: bytes $start-$end/$size");
    header('Content-Length: ' . ($end - $start + 1));
} else {
    header('Content-Length: ' . $size);
}

$fp = fopen($filePath, 'rb');
if ($fp === false) {
    http_response_code(500);
    exit;
}
if ($start > 0) {
    fseek($fp, $start);
}

$remaining = $end - $start + 1;
$chunkSize = 64 * 1024;
while ($remaining > 0 && !feof($fp) && !connection_aborted()) {
    $readLen = (int) min($chunkSize, $remaining);
    $buf = fread($fp, $readLen);
    if ($buf === false || $buf === '') break;
    echo $buf;
    flush();
    $remaining -= strlen($buf);
}
fclose($fp);
exit;
