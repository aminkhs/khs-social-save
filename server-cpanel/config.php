<?php
/**
 * KHS Save Sync Server & Landing Configuration (cPanel Shared Hosting)
 * Domain: https://save.aminkhs.com
 */

// Database driver: 'sqlite' (zero setup, recommended) or 'mysql'
define('DB_DRIVER', 'sqlite');

// Used when DB_DRIVER === 'sqlite'
define('SQLITE_PATH', __DIR__ . '/storage/khs_save.sqlite');

// Used only if you switch DB_DRIVER to 'mysql'
define('MYSQL_HOST', 'localhost');
define('MYSQL_DB', 'aminkhs_save');
define('MYSQL_USER', 'aminkhs_saveuser');
define('MYSQL_PASS', '');

// Registration settings
define('ALLOW_REGISTRATION', true);

// Optional invite code: leave empty '' for open registration,
// or set a code like 'KHS2026' so only invited people can register.
define('INVITE_CODE', '');

// Admin usernames allowed to view site visit & per-platform download analytics
define('ADMIN_USERNAMES', ['aminkhs']);

// Token lifetime in days (180 days default)
define('TOKEN_TTL_DAYS', 180);

// Branding & App Download Metadata (shown on landing page & download tracker)
define('APP_TITLE', 'khs social save');

define('APK_VERSION', '1.6.0');
define('APK_FILENAME', 'khs-social-save-v1.6.0.apk');
define('APK_SIZE_MB', '3.80 MB');

define('WIN_VERSION', '1.6.0');
define('WIN_FILENAME', 'khs-social-save-windows-portable-v1.6.0.zip');
define('WIN_SIZE_MB', '64.0 MB');

// Future platforms (leave filename empty until released; once set, download.php & stats track them automatically!)
define('MAC_VERSION', '');
define('MAC_FILENAME', '');
define('IOS_VERSION', '');
define('IOS_FILENAME', '');

function khs_download_catalog(): array {
    return [
        'android' => [
            'label' => 'Android',
            'version' => APK_VERSION,
            'filename' => APK_FILENAME,
            'mime' => 'application/vnd.android.package-archive',
        ],
        'windows' => [
            'label' => 'Windows Portable',
            'version' => WIN_VERSION,
            'filename' => WIN_FILENAME,
            'mime' => 'application/zip',
        ],
        'macos' => [
            'label' => 'macOS',
            'version' => MAC_VERSION,
            'filename' => MAC_FILENAME,
            'mime' => 'application/octet-stream',
        ],
        'ios' => [
            'label' => 'iOS',
            'version' => IOS_VERSION,
            'filename' => IOS_FILENAME,
            'mime' => 'application/octet-stream',
        ],
    ];
}
