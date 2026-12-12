<?php
/**
 * KHS Save REST & Delta-Sync API
 * Works on any cPanel shared host via /api/<route> OR /api.php?route=<route>.
 * Designed for Android, Web, Windows, and iOS clients.
 */

declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store, no-cache, must-revalidate');

// Allow native/web clients cleanly
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
    header('Access-Control-Allow-Headers: Content-Type, Authorization, X-Auth-Token');
    http_response_code(204);
    exit;
}

require_once __DIR__ . '/db.php';

function now_ms(): int {
    return (int) floor(microtime(true) * 1000);
}

function respond(int $status, array $payload): never {
    http_response_code($status);
    echo json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

function read_json_body(): array {
    $raw = file_get_contents('php://input');
    if ($raw === false || trim($raw) === '') {
        return [];
    }
    $decoded = json_decode($raw, true);
    return is_array($decoded) ? $decoded : [];
}

function get_bearer_token(): ?string {
    $auth = $_SERVER['HTTP_AUTHORIZATION']
        ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION']
        ?? '';
    if ($auth === '' && function_exists('apache_request_headers')) {
        $headers = apache_request_headers();
        foreach ($headers as $k => $v) {
            if (strtolower($k) === 'authorization') {
                $auth = (string) $v;
                break;
            }
        }
    }
    if (preg_match('/^Bearer\s+([A-Za-z0-9]+)$/i', trim($auth), $m)) {
        return $m[1];
    }
    // Fallback header in case a proxy strips Authorization
    $alt = $_SERVER['HTTP_X_AUTH_TOKEN'] ?? '';
    if (preg_match('/^[A-Za-z0-9]{32,128}$/', trim($alt))) {
        return trim($alt);
    }
    return null;
}

function check_rate_limit(PDO $pdo, string $bucket, int $maxAttempts = 20, int $windowSec = 600): void {
    $ip = $_SERVER['REMOTE_ADDR'] ?? 'unknown';
    $key = hash('sha256', $bucket . '|' . $ip);
    $now = time();
    $stmt = $pdo->prepare('SELECT attempts, window_start FROM rate_limits WHERE ip_key = ?');
    $stmt->execute([$key]);
    $row = $stmt->fetch();

    if (!$row || ($now - (int)$row['window_start']) > $windowSec) {
        $up = $pdo->prepare('REPLACE INTO rate_limits (ip_key, attempts, window_start) VALUES (?, 1, ?)');
        $up->execute([$key, $now]);
        return;
    }

    $attempts = (int)$row['attempts'] + 1;
    if ($attempts > $maxAttempts) {
        respond(429, ['ok' => false, 'error' => 'تعداد تلاش‌ها زیاد است. چند دقیقه بعد دوباره امتحان کنید.']);
    }
    $up = $pdo->prepare('UPDATE rate_limits SET attempts = ? WHERE ip_key = ?');
    $up->execute([$attempts, $key]);
}

function create_session(PDO $pdo, int $userId, string $deviceName): string {
    $token = bin2hex(random_bytes(32));
    $hash = hash('sha256', $token);
    $now = now_ms();
    $expires = $now + (TOKEN_TTL_DAYS * 86400 * 1000);

    $stmt = $pdo->prepare(
        'INSERT INTO sessions (user_id, token_hash, device_name, created_at, last_used_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)'
    );
    $stmt->execute([$userId, $hash, mb_substr(trim($deviceName) ?: 'unknown', 0, 100), $now, $now, $expires]);
    return $token;
}

function require_auth(PDO $pdo): array {
    $token = get_bearer_token();
    if (!$token) {
        respond(401, ['ok' => false, 'error' => 'احراز هویت انجام نشده است. لطفاً وارد شوید.']);
    }
    $hash = hash('sha256', $token);
    $now = now_ms();
    $stmt = $pdo->prepare(
        'SELECT s.id AS session_id, s.expires_at, u.id AS user_id, u.username
         FROM sessions s
         INNER JOIN users u ON u.id = s.user_id
         WHERE s.token_hash = ?
         LIMIT 1'
    );
    $stmt->execute([$hash]);
    $row = $stmt->fetch();
    if (!$row || (int)$row['expires_at'] < $now) {
        if ($row) {
            $pdo->prepare('DELETE FROM sessions WHERE id = ?')->execute([$row['session_id']]);
        }
        respond(401, ['ok' => false, 'error' => 'نشست کاربری منقضی شده است. دوباره وارد شوید.']);
    }
    $pdo->prepare('UPDATE sessions SET last_used_at = ? WHERE id = ?')->execute([$now, $row['session_id']]);
    return [
        'user_id' => (int)$row['user_id'],
        'username' => (string)$row['username'],
        'session_id' => (int)$row['session_id'],
        'token_hash' => $hash,
    ];
}

function normalize_username(string $raw): string {
    return strtolower(trim($raw));
}

function is_admin_username(string $username): bool {
    $norm = normalize_username($username);
    $admins = defined('ADMIN_USERNAMES') && is_array(ADMIN_USERNAMES) ? ADMIN_USERNAMES : ['aminkhs'];
    foreach ($admins as $a) {
        if ($norm === normalize_username((string)$a)) {
            return true;
        }
    }
    return false;
}

function validate_username(string $username): ?string {
    if (!preg_match('/^[a-z0-9._-]{3,32}$/', $username)) {
        return 'نام کاربری باید بین ۳ تا ۳۲ کاراکتر و فقط شامل حروف انگلیسی، عدد، نقطه، خط تیره یا زیرخط باشد.';
    }
    return null;
}

function sanitize_sync_id(string $raw): string {
    $clean = preg_replace('/[^A-Za-z0-9_-]/', '', trim($raw));
    if (strlen($clean) < 8) {
        return bin2hex(random_bytes(16));
    }
    return substr($clean, 0, 64);
}

$route = trim((string)($_GET['route'] ?? ''), '/');
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';

try {
    $pdo = khs_db();

    if ($route === 'health') {
        respond(200, [
            'ok' => true,
            'service' => 'khs-save-sync',
            'version' => 1,
            'registrationOpen' => ALLOW_REGISTRATION,
            'inviteRequired' => INVITE_CODE !== '',
            'serverTime' => now_ms(),
        ]);
    }

    if ($route === 'register' && $method === 'POST') {
        if (!ALLOW_REGISTRATION) {
            respond(403, ['ok' => false, 'error' => 'ثبت‌نام جدید در حال حاضر غیرفعال است.']);
        }
        check_rate_limit($pdo, 'register', 10, 600);
        $body = read_json_body();
        $username = normalize_username((string)($body['username'] ?? ''));
        $password = (string)($body['password'] ?? '');
        $invite = trim((string)($body['inviteCode'] ?? ''));
        $device = (string)($body['deviceName'] ?? 'device');

        if (INVITE_CODE !== '' && !hash_equals(INVITE_CODE, $invite)) {
            respond(403, ['ok' => false, 'error' => 'کد دعوت معتبر نیست.']);
        }
        $userErr = validate_username($username);
        if ($userErr !== null) {
            respond(400, ['ok' => false, 'error' => $userErr]);
        }
        if (strlen($password) < 6) {
            respond(400, ['ok' => false, 'error' => 'رمز عبور باید حداقل ۶ کاراکتر باشد.']);
        }

        $exists = $pdo->prepare('SELECT id FROM users WHERE username = ? LIMIT 1');
        $exists->execute([$username]);
        if ($exists->fetch()) {
            respond(409, ['ok' => false, 'error' => 'این نام کاربری قبلاً ثبت شده است.']);
        }

        $hash = password_hash($password, PASSWORD_DEFAULT);
        $now = now_ms();
        $ins = $pdo->prepare('INSERT INTO users (username, password_hash, created_at) VALUES (?, ?, ?)');
        $ins->execute([$username, $hash, $now]);
        $userId = (int)$pdo->lastInsertId();
        $token = create_session($pdo, $userId, $device);

        respond(201, [
            'ok' => true,
            'token' => $token,
            'user' => [
                'id' => $userId,
                'username' => $username,
                'isAdmin' => is_admin_username($username),
            ],
            'serverTime' => now_ms(),
        ]);
    }

    if ($route === 'login' && $method === 'POST') {
        check_rate_limit($pdo, 'login', 20, 600);
        $body = read_json_body();
        $username = normalize_username((string)($body['username'] ?? ''));
        $password = (string)($body['password'] ?? '');
        $device = (string)($body['deviceName'] ?? 'device');

        $stmt = $pdo->prepare('SELECT id, username, password_hash FROM users WHERE username = ? LIMIT 1');
        $stmt->execute([$username]);
        $user = $stmt->fetch();

        if (!$user || !password_verify($password, (string)$user['password_hash'])) {
            respond(401, ['ok' => false, 'error' => 'نام کاربری یا رمز عبور اشتباه است.']);
        }

        $token = create_session($pdo, (int)$user['id'], $device);
        $uname = (string)$user['username'];
        respond(200, [
            'ok' => true,
            'token' => $token,
            'user' => [
                'id' => (int)$user['id'],
                'username' => $uname,
                'isAdmin' => is_admin_username($uname),
            ],
            'serverTime' => now_ms(),
        ]);
    }

    if ($route === 'logout' && $method === 'POST') {
        $auth = require_auth($pdo);
        $pdo->prepare('DELETE FROM sessions WHERE id = ?')->execute([$auth['session_id']]);
        respond(200, ['ok' => true]);
    }

    if ($route === 'me' && $method === 'GET') {
        $auth = require_auth($pdo);
        $cCount = $pdo->prepare('SELECT COUNT(*) FROM collections WHERE user_id = ? AND deleted_at IS NULL');
        $cCount->execute([$auth['user_id']]);
        $iCount = $pdo->prepare('SELECT COUNT(*) FROM saved_items WHERE user_id = ? AND deleted_at IS NULL');
        $iCount->execute([$auth['user_id']]);

        respond(200, [
            'ok' => true,
            'user' => [
                'id' => $auth['user_id'],
                'username' => $auth['username'],
                'isAdmin' => is_admin_username($auth['username']),
            ],
            'collectionsCount' => (int)$cCount->fetchColumn(),
            'itemsCount' => (int)$iCount->fetchColumn(),
            'serverTime' => now_ms(),
        ]);
    }

    if ($route === 'admin_stats' && $method === 'GET') {
        $auth = require_auth($pdo);
        if (!is_admin_username($auth['username'])) {
            respond(403, ['ok' => false, 'error' => 'دسترسی این بخش فقط برای مدیر سایت مجاز است.']);
        }

        $now = now_ms();
        $since24h = $now - (86400 * 1000);
        $since7d = $now - (7 * 86400 * 1000);

        // Site Visits
        $totalVisits = (int)$pdo->query('SELECT COUNT(*) FROM page_visits')->fetchColumn();
        $uniqueVisitors = (int)$pdo->query('SELECT COUNT(DISTINCT ip_hash) FROM page_visits')->fetchColumn();
        $v24 = $pdo->prepare('SELECT COUNT(*) FROM page_visits WHERE created_at >= ?');
        $v24->execute([$since24h]);
        $visits24h = (int)$v24->fetchColumn();
        $v7 = $pdo->prepare('SELECT COUNT(*) FROM page_visits WHERE created_at >= ?');
        $v7->execute([$since7d]);
        $visits7d = (int)$v7->fetchColumn();

        // Downloads Overall
        $totalDownloads = (int)$pdo->query('SELECT COUNT(*) FROM download_events')->fetchColumn();
        $uniqueDownloaders = (int)$pdo->query('SELECT COUNT(DISTINCT ip_hash) FROM download_events')->fetchColumn();
        $d24 = $pdo->prepare('SELECT COUNT(*) FROM download_events WHERE created_at >= ?');
        $d24->execute([$since24h]);
        $downloads24h = (int)$d24->fetchColumn();

        // Downloads By Platform (supports Android, Windows, macOS, iOS, and any future platform!)
        $platRows = $pdo->query(
            'SELECT platform, COUNT(*) AS total, COUNT(DISTINCT ip_hash) AS uniq, MAX(created_at) AS last_at
             FROM download_events
             GROUP BY platform
             ORDER BY total DESC'
        )->fetchAll();

        $verRows = $pdo->query(
            'SELECT platform, version, COUNT(*) AS total
             FROM download_events
             GROUP BY platform, version
             ORDER BY platform ASC, total DESC'
        )->fetchAll();
        $versionsByPlatform = [];
        foreach ($verRows as $vr) {
            $p = (string)$vr['platform'];
            $versionsByPlatform[$p][] = [
                'version' => (string)$vr['version'],
                'count' => (int)$vr['total'],
            ];
        }

        $catalog = khs_download_catalog();
        $statsByKey = [];
        foreach ($platRows as $pr) {
            $statsByKey[(string)$pr['platform']] = $pr;
        }

        $allKeys = array_values(array_unique(array_merge(array_keys($catalog), array_keys($statsByKey))));
        $byPlatform = [];
        foreach ($allKeys as $pKey) {
            $row = $statsByKey[$pKey] ?? null;
            $meta = $catalog[$pKey] ?? ['label' => strtoupper($pKey), 'version' => '', 'filename' => ''];
            $byPlatform[] = [
                'platform' => $pKey,
                'label' => (string)$meta['label'],
                'currentVersion' => (string)$meta['version'],
                'available' => !empty($meta['filename']),
                'total' => $row ? (int)$row['total'] : 0,
                'uniqueCount' => $row ? (int)$row['uniq'] : 0,
                'lastDownloadAt' => $row && $row['last_at'] !== null ? (int)$row['last_at'] : null,
                'versions' => $versionsByPlatform[$pKey] ?? [],
            ];
        }

        // Recent 30 downloads
        $recentRows = $pdo->query(
            'SELECT platform, version, filename, user_agent, created_at
             FROM download_events
             ORDER BY created_at DESC
             LIMIT 30'
        )->fetchAll();
        $recent = [];
        foreach ($recentRows as $rr) {
            $recent[] = [
                'platform' => (string)$rr['platform'],
                'version' => (string)$rr['version'],
                'filename' => (string)$rr['filename'],
                'userAgent' => (string)$rr['user_agent'],
                'createdAt' => (int)$rr['created_at'],
            ];
        }

        // Registered Users & Synced Entities
        $totalUsers = (int)$pdo->query('SELECT COUNT(*) FROM users')->fetchColumn();
        $totalCols = (int)$pdo->query('SELECT COUNT(*) FROM collections WHERE deleted_at IS NULL')->fetchColumn();
        $totalItems = (int)$pdo->query('SELECT COUNT(*) FROM saved_items WHERE deleted_at IS NULL')->fetchColumn();

        respond(200, [
            'ok' => true,
            'serverTime' => $now,
            'visits' => [
                'total' => $totalVisits,
                'uniqueVisitors' => $uniqueVisitors,
                'last24h' => $visits24h,
                'last7d' => $visits7d,
            ],
            'downloads' => [
                'total' => $totalDownloads,
                'uniqueDownloaders' => $uniqueDownloaders,
                'last24h' => $downloads24h,
                'byPlatform' => $byPlatform,
                'recent' => $recent,
            ],
            'accounts' => [
                'totalUsers' => $totalUsers,
                'totalCollections' => $totalCols,
                'totalItems' => $totalItems,
            ],
        ]);
    }

    if ($route === 'sync' && $method === 'POST') {
        $auth = require_auth($pdo);
        $userId = $auth['user_id'];
        $body = read_json_body();
        $lastSyncAt = max(0, (int)($body['lastSyncAt'] ?? 0));
        $incomingCols = is_array($body['collections'] ?? null) ? $body['collections'] : [];
        $incomingItems = is_array($body['items'] ?? null) ? $body['items'] : [];
        $serverNow = now_ms();

        $pdo->beginTransaction();

        // 1. Merge incoming collections (Last-Write-Wins by updatedAt)
        $selectCol = $pdo->prepare('SELECT id, updated_at FROM collections WHERE user_id = ? AND sync_id = ? LIMIT 1');
        $insertCol = $pdo->prepare(
            'INSERT INTO collections (user_id, sync_id, name, color_key, is_default, created_at, updated_at, deleted_at, server_updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)'
        );
        $updateCol = $pdo->prepare(
            'UPDATE collections SET name = ?, color_key = ?, is_default = ?, updated_at = ?, deleted_at = ?, server_updated_at = ?
             WHERE id = ?'
        );

        foreach ($incomingCols as $c) {
            if (!is_array($c)) continue;
            $syncId = sanitize_sync_id((string)($c['syncId'] ?? ''));
            $name = mb_substr(trim((string)($c['name'] ?? '')), 0, 140);
            if ($name === '') continue;
            $colorKey = preg_replace('/[^a-z]/', '', strtolower((string)($c['colorKey'] ?? 'mint'))) ?: 'mint';
            $isDefault = !empty($c['isDefault']) ? 1 : 0;
            $createdAt = max(0, (int)($c['createdAt'] ?? $serverNow));
            $updatedAt = max(0, (int)($c['updatedAt'] ?? $serverNow));
            $deletedAt = isset($c['deletedAt']) && $c['deletedAt'] !== null ? (int)$c['deletedAt'] : null;

            $selectCol->execute([$userId, $syncId]);
            $existing = $selectCol->fetch();
            if (!$existing) {
                $insertCol->execute([$userId, $syncId, $name, $colorKey, $isDefault, $createdAt, $updatedAt, $deletedAt, $serverNow]);
            } elseif ($updatedAt >= (int)$existing['updated_at']) {
                $updateCol->execute([$name, $colorKey, $isDefault, $updatedAt, $deletedAt, $serverNow, (int)$existing['id']]);
            }
        }

        // 2. Merge incoming saved items (Last-Write-Wins by updatedAt)
        $selectItem = $pdo->prepare('SELECT id, updated_at FROM saved_items WHERE user_id = ? AND sync_id = ? LIMIT 1');
        $insertItem = $pdo->prepare(
            'INSERT INTO saved_items (
                user_id, sync_id, collection_sync_id, original_url, canonical_url, shortcode,
                post_type, title, caption, author_username, remote_thumbnail_url, is_video,
                saved_at, updated_at, deleted_at, pinned_at, server_updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)'
        );
        $updateItem = $pdo->prepare(
            'UPDATE saved_items SET
                collection_sync_id = ?, original_url = ?, canonical_url = ?, shortcode = ?,
                post_type = ?, title = ?, caption = ?, author_username = ?, remote_thumbnail_url = ?,
                is_video = ?, updated_at = ?, deleted_at = ?, pinned_at = ?, server_updated_at = ?
             WHERE id = ?'
        );

        foreach ($incomingItems as $item) {
            if (!is_array($item)) continue;
            $syncId = sanitize_sync_id((string)($item['syncId'] ?? ''));
            $canonicalUrl = trim((string)($item['canonicalUrl'] ?? ''));
            $originalUrl = trim((string)($item['originalUrl'] ?? $canonicalUrl));
            if ($canonicalUrl === '' && $originalUrl === '') continue;
            if ($canonicalUrl === '') $canonicalUrl = $originalUrl;

            $colSyncId = isset($item['collectionSyncId']) && $item['collectionSyncId'] !== null && trim((string)$item['collectionSyncId']) !== ''
                ? sanitize_sync_id((string)$item['collectionSyncId'])
                : null;
            $shortcode = isset($item['shortcode']) && $item['shortcode'] !== null ? mb_substr((string)$item['shortcode'], 0, 64) : null;
            $postType = preg_replace('/[^A-Z_]/', '', strtoupper((string)($item['postType'] ?? 'REEL'))) ?: 'REEL';
            $title = mb_substr((string)($item['title'] ?? ''), 0, 300);
            $caption = mb_substr((string)($item['caption'] ?? ''), 0, 4000);
            $author = mb_substr((string)($item['authorUsername'] ?? ''), 0, 150);
            $thumb = isset($item['remoteThumbnailUrl']) && $item['remoteThumbnailUrl'] !== null
                ? mb_substr((string)$item['remoteThumbnailUrl'], 0, 1000)
                : null;
            $isVideo = array_key_exists('isVideo', $item) ? (!empty($item['isVideo']) ? 1 : 0) : 1;
            $savedAt = max(0, (int)($item['savedAt'] ?? $serverNow));
            $updatedAt = max(0, (int)($item['updatedAt'] ?? $savedAt));
            $deletedAt = isset($item['deletedAt']) && $item['deletedAt'] !== null ? (int)$item['deletedAt'] : null;
            $pinnedAt = isset($item['pinnedAt']) && $item['pinnedAt'] !== null && (int)$item['pinnedAt'] > 0
                ? (int)$item['pinnedAt']
                : null;

            $selectItem->execute([$userId, $syncId]);
            $existing = $selectItem->fetch();
            if (!$existing) {
                $insertItem->execute([
                    $userId, $syncId, $colSyncId, $originalUrl, $canonicalUrl, $shortcode,
                    $postType, $title, $caption, $author, $thumb, $isVideo,
                    $savedAt, $updatedAt, $deletedAt, $pinnedAt, $serverNow
                ]);
            } elseif ($updatedAt >= (int)$existing['updated_at']) {
                $updateItem->execute([
                    $colSyncId, $originalUrl, $canonicalUrl, $shortcode,
                    $postType, $title, $caption, $author, $thumb,
                    $isVideo, $updatedAt, $deletedAt, $pinnedAt, $serverNow, (int)$existing['id']
                ]);
            }
        }

        $pdo->commit();

        // 3. Return all records changed since $lastSyncAt (for initial sync lastSyncAt=0 returns everything)
        $colQuery = $pdo->prepare(
            'SELECT sync_id, name, color_key, is_default, created_at, updated_at, deleted_at
             FROM collections
             WHERE user_id = ? AND server_updated_at >= ?
             ORDER BY is_default DESC, updated_at DESC'
        );
        $colQuery->execute([$userId, $lastSyncAt]);
        $outCols = [];
        foreach ($colQuery->fetchAll() as $r) {
            $outCols[] = [
                'syncId' => $r['sync_id'],
                'name' => $r['name'],
                'colorKey' => $r['color_key'],
                'isDefault' => ((int)$r['is_default']) === 1,
                'createdAt' => (int)$r['created_at'],
                'updatedAt' => (int)$r['updated_at'],
                'deletedAt' => $r['deleted_at'] !== null ? (int)$r['deleted_at'] : null,
            ];
        }

        $itemQuery = $pdo->prepare(
            'SELECT sync_id, collection_sync_id, original_url, canonical_url, shortcode,
                    post_type, title, caption, author_username, remote_thumbnail_url,
                    is_video, saved_at, updated_at, deleted_at, pinned_at
             FROM saved_items
             WHERE user_id = ? AND server_updated_at >= ?
             ORDER BY saved_at DESC'
        );
        $itemQuery->execute([$userId, $lastSyncAt]);
        $outItems = [];
        foreach ($itemQuery->fetchAll() as $r) {
            $outItems[] = [
                'syncId' => $r['sync_id'],
                'collectionSyncId' => $r['collection_sync_id'],
                'originalUrl' => $r['original_url'],
                'canonicalUrl' => $r['canonical_url'],
                'shortcode' => $r['shortcode'],
                'postType' => $r['post_type'],
                'title' => $r['title'],
                'caption' => $r['caption'],
                'authorUsername' => $r['author_username'],
                'remoteThumbnailUrl' => $r['remote_thumbnail_url'],
                'isVideo' => ((int)$r['is_video']) === 1,
                'savedAt' => (int)$r['saved_at'],
                'updatedAt' => (int)$r['updated_at'],
                'deletedAt' => $r['deleted_at'] !== null ? (int)$r['deleted_at'] : null,
                'pinnedAt' => $r['pinned_at'] !== null ? (int)$r['pinned_at'] : null,
            ];
        }

        respond(200, [
            'ok' => true,
            'serverTime' => now_ms(),
            'collections' => $outCols,
            'items' => $outItems,
        ]);
    }

    respond(404, ['ok' => false, 'error' => 'مسیر API یافت نشد.']);
} catch (Throwable $e) {
    if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
        $pdo->rollBack();
    }
    respond(500, ['ok' => false, 'error' => 'خطای داخلی سرور: ' . $e->getMessage()]);
}
