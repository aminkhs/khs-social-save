<?php
require_once __DIR__ . '/config.php';

function khs_db(): PDO {
    static $pdo = null;
    if ($pdo !== null) {
        return $pdo;
    }

    if (DB_DRIVER === 'mysql') {
        $dsn = 'mysql:host=' . MYSQL_HOST . ';dbname=' . MYSQL_DB . ';charset=utf8mb4';
        $pdo = new PDO($dsn, MYSQL_USER, MYSQL_PASS, [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES => false,
        ]);
        khs_init_mysql_schema($pdo);
    } else {
        $dir = dirname(SQLITE_PATH);
        if (!is_dir($dir)) {
            @mkdir($dir, 0750, true);
        }
        $pdo = new PDO('sqlite:' . SQLITE_PATH, null, null, [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        ]);
        $pdo->exec('PRAGMA journal_mode = WAL;');
        $pdo->exec('PRAGMA foreign_keys = ON;');
        $pdo->exec('PRAGMA busy_timeout = 5000;');
        khs_init_sqlite_schema($pdo);
    }

    return $pdo;
}

function khs_init_sqlite_schema(PDO $pdo): void {
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            username TEXT NOT NULL UNIQUE COLLATE NOCASE,
            password_hash TEXT NOT NULL,
            created_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id INTEGER NOT NULL,
            token_hash TEXT NOT NULL UNIQUE,
            device_name TEXT NOT NULL DEFAULT 'web',
            created_at INTEGER NOT NULL,
            last_used_at INTEGER NOT NULL,
            expires_at INTEGER NOT NULL,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);

        CREATE TABLE IF NOT EXISTS collections (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id INTEGER NOT NULL,
            sync_id TEXT NOT NULL,
            name TEXT NOT NULL,
            color_key TEXT NOT NULL DEFAULT 'mint',
            is_default INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER DEFAULT NULL,
            server_updated_at INTEGER NOT NULL,
            UNIQUE(user_id, sync_id),
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_collections_sync ON collections(user_id, server_updated_at);

        CREATE TABLE IF NOT EXISTS saved_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id INTEGER NOT NULL,
            sync_id TEXT NOT NULL,
            collection_sync_id TEXT DEFAULT NULL,
            original_url TEXT NOT NULL,
            canonical_url TEXT NOT NULL,
            shortcode TEXT DEFAULT NULL,
            post_type TEXT NOT NULL DEFAULT 'REEL',
            title TEXT NOT NULL DEFAULT '',
            caption TEXT NOT NULL DEFAULT '',
            author_username TEXT NOT NULL DEFAULT '',
            remote_thumbnail_url TEXT DEFAULT NULL,
            is_video INTEGER NOT NULL DEFAULT 1,
            saved_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER DEFAULT NULL,
            pinned_at INTEGER DEFAULT NULL,
            server_updated_at INTEGER NOT NULL,
            UNIQUE(user_id, sync_id),
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_items_sync ON saved_items(user_id, server_updated_at);

        CREATE TABLE IF NOT EXISTS rate_limits (
            ip_key TEXT PRIMARY KEY,
            attempts INTEGER NOT NULL,
            window_start INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS page_visits (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            page_path TEXT NOT NULL DEFAULT '/',
            ip_hash TEXT NOT NULL,
            user_agent TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_visits_created ON page_visits(created_at);
        CREATE INDEX IF NOT EXISTS idx_visits_ip ON page_visits(ip_hash);

        CREATE TABLE IF NOT EXISTS download_events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            platform TEXT NOT NULL,
            version TEXT NOT NULL DEFAULT '',
            filename TEXT NOT NULL DEFAULT '',
            ip_hash TEXT NOT NULL,
            user_agent TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_downloads_platform ON download_events(platform, created_at);
        CREATE INDEX IF NOT EXISTS idx_downloads_created ON download_events(created_at);
    ");

    // Non-destructive migration for existing SQLite databases (v1.4.0 pinned_at)
    $cols = $pdo->query('PRAGMA table_info(saved_items)')->fetchAll();
    $hasPinned = false;
    foreach ($cols as $col) {
        if (($col['name'] ?? '') === 'pinned_at') {
            $hasPinned = true;
            break;
        }
    }
    if (!$hasPinned) {
        $pdo->exec('ALTER TABLE saved_items ADD COLUMN pinned_at INTEGER DEFAULT NULL');
    }
}

function khs_init_mysql_schema(PDO $pdo): void {
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS users (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            username VARCHAR(64) NOT NULL UNIQUE,
            password_hash VARCHAR(255) NOT NULL,
            created_at BIGINT NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ");
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS sessions (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            user_id BIGINT NOT NULL,
            token_hash CHAR(64) NOT NULL UNIQUE,
            device_name VARCHAR(120) NOT NULL DEFAULT 'web',
            created_at BIGINT NOT NULL,
            last_used_at BIGINT NOT NULL,
            expires_at BIGINT NOT NULL,
            INDEX idx_sessions_user (user_id),
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ");
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS collections (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            user_id BIGINT NOT NULL,
            sync_id VARCHAR(64) NOT NULL,
            name VARCHAR(160) NOT NULL,
            color_key VARCHAR(24) NOT NULL DEFAULT 'mint',
            is_default TINYINT(1) NOT NULL DEFAULT 0,
            created_at BIGINT NOT NULL,
            updated_at BIGINT NOT NULL,
            deleted_at BIGINT DEFAULT NULL,
            server_updated_at BIGINT NOT NULL,
            UNIQUE KEY uq_col_user_sync (user_id, sync_id),
            INDEX idx_col_sync (user_id, server_updated_at),
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ");
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS saved_items (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            user_id BIGINT NOT NULL,
            sync_id VARCHAR(64) NOT NULL,
            collection_sync_id VARCHAR(64) DEFAULT NULL,
            original_url TEXT NOT NULL,
            canonical_url TEXT NOT NULL,
            shortcode VARCHAR(64) DEFAULT NULL,
            post_type VARCHAR(32) NOT NULL DEFAULT 'REEL',
            title TEXT NOT NULL,
            caption MEDIUMTEXT NOT NULL,
            author_username VARCHAR(160) NOT NULL DEFAULT '',
            remote_thumbnail_url TEXT DEFAULT NULL,
            is_video TINYINT(1) NOT NULL DEFAULT 1,
            saved_at BIGINT NOT NULL,
            updated_at BIGINT NOT NULL,
            deleted_at BIGINT DEFAULT NULL,
            pinned_at BIGINT DEFAULT NULL,
            server_updated_at BIGINT NOT NULL,
            UNIQUE KEY uq_item_user_sync (user_id, sync_id),
            INDEX idx_item_sync (user_id, server_updated_at),
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ");
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS rate_limits (
            ip_key VARCHAR(128) PRIMARY KEY,
            attempts INT NOT NULL,
            window_start BIGINT NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ");
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS page_visits (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            page_path VARCHAR(128) NOT NULL DEFAULT '/',
            ip_hash CHAR(64) NOT NULL,
            user_agent VARCHAR(255) NOT NULL DEFAULT '',
            created_at BIGINT NOT NULL,
            INDEX idx_visits_created (created_at),
            INDEX idx_visits_ip (ip_hash)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ");
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS download_events (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            platform VARCHAR(32) NOT NULL,
            version VARCHAR(32) NOT NULL DEFAULT '',
            filename VARCHAR(255) NOT NULL DEFAULT '',
            ip_hash CHAR(64) NOT NULL,
            user_agent VARCHAR(255) NOT NULL DEFAULT '',
            created_at BIGINT NOT NULL,
            INDEX idx_downloads_platform (platform, created_at),
            INDEX idx_downloads_created (created_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ");

    // Non-destructive migration for existing MySQL databases (v1.4.0 pinned_at)
    $check = $pdo->query("SHOW COLUMNS FROM saved_items LIKE 'pinned_at'")->fetch();
    if (!$check) {
        $pdo->exec('ALTER TABLE saved_items ADD COLUMN pinned_at BIGINT DEFAULT NULL AFTER deleted_at');
    }
}
