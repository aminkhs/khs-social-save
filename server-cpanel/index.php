<?php
require_once __DIR__ . '/db.php';

// Record landing page visit (ignore obvious automated crawlers/bots)
try {
    $ua = (string)($_SERVER['HTTP_USER_AGENT'] ?? '');
    if ($ua !== '' && !preg_match('/bot|crawl|spider|slurp|bingpreview|uptime|curl|wget/i', $ua)) {
        $pdo = khs_db();
        $ip = $_SERVER['HTTP_CF_CONNECTING_IP']
            ?? explode(',', (string)($_SERVER['HTTP_X_FORWARDED_FOR'] ?? ''))[0]
            ?: ($_SERVER['REMOTE_ADDR'] ?? 'unknown');
        $ipHash = hash('sha256', 'visit|' . trim($ip));
        $now = (int) floor(microtime(true) * 1000);
        $stmt = $pdo->prepare('INSERT INTO page_visits (page_path, ip_hash, user_agent, created_at) VALUES (?, ?, ?, ?)');
        $stmt->execute(['/', $ipHash, mb_substr($ua, 0, 240), $now]);
    }
} catch (Throwable $e) {
    // Never break the landing page if analytics DB is busy
}

$apkUrl = 'download.php?platform=android';
$apkVersion = htmlspecialchars(APK_VERSION, ENT_QUOTES, 'UTF-8');
$apkSize = htmlspecialchars(APK_SIZE_MB, ENT_QUOTES, 'UTF-8');
$winUrl = 'download.php?platform=windows';
$winVersion = htmlspecialchars(WIN_VERSION, ENT_QUOTES, 'UTF-8');
$winSize = htmlspecialchars(WIN_SIZE_MB, ENT_QUOTES, 'UTF-8');
$appTitle = htmlspecialchars(APP_TITLE, ENT_QUOTES, 'UTF-8');
?><!doctype html>
<html lang="fa" dir="rtl">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title><?= $appTitle ?> — مدیریت سیوهای اینستاگرام، یوتیوب و X (توییتر)</title>
  <meta name="description" content="اپلیکیشن khs social save برای دسته‌بندی سیوهای اینستاگرام، یوتیوب و X (توییتر) از منوی Share، دانلود و تماشای آفلاین ویدیوها، و همگام‌سازی اختیاری بین دستگاه‌ها.">
  <link rel="icon" type="image/png" href="assets/app-icon.png">
  <link rel="stylesheet" href="assets/landing.css">
</head>
<body>
  <!-- Sticky Top Navigation -->
  <header class="site-header">
    <div class="khs-container nav-row">
      <a href="./" class="brand-lockup">
        <img src="assets/app-icon.png" alt="<?= $appTitle ?>" class="app-icon-sm">
        <div>
          <span class="brand-name">khs.save</span>
          <span class="brand-sub">khs social save</span>
        </div>
      </a>

      <nav class="nav-links" aria-label="ناوبری صفحه">
        <a href="#features">امکانات</a>
        <a href="#how-it-works">نحوه کار</a>
        <a href="#platforms">پلتفرم‌ها</a>
        <a href="#faq">سوالات متداول</a>
      </nav>

      <div class="nav-actions">
        <button type="button" id="theme-toggle" class="khs-btn khs-btn--icon" aria-label="تغییر تم روشن و تاریک" title="تغییر تم">◐</button>
        <a href="app.php" id="nav-vault-btn" class="khs-btn khs-btn--outline">ورود به پنل وب</a>
        <a href="<?= $apkUrl ?>" download class="khs-btn khs-btn--primary">دانلود اندروید</a>
      </div>
    </div>
  </header>

  <main class="khs-container">
    <!-- KHS Oversized Lime Hero Section -->
    <section class="hero">
      <div class="hero-copy">
        <div class="hero-pills">
          <span class="pill-ink">KHS × BINOSHA</span>
          <span class="pill-soft">نسخه <?= $apkVersion ?> • رایگان</span>
        </div>

        <h1 class="hero-title">
          سیوهای اینستاگرام، یوتیوب و X؛<br>
          منظم، آفلاین و همیشه همراهت.
        </h1>

        <p class="hero-lead">
          به جای شلوغی دکمه سیو، از دکمه <strong>Share</strong> در اینستاگرام، یوتیوب یا توییتر (X) مستقیم وارد اپلیکیشن شو،
          کالکشن بساز، ویدیو را <strong>آفلاین</strong> داخل اپ دانلود کن و اگر خواستی
          لینک‌هایت را بین گوشی و لپ‌تاپ در <span class="latin-inline">save.aminkhs.com</span> همگام‌سازی کن.
        </p>

        <div class="hero-cta">
          <a href="<?= $apkUrl ?>" download class="khs-btn khs-btn--dark khs-btn--lg">
            <span>دانلود اندروید (v<?= $apkVersion ?>)</span>
            <span aria-hidden="true">↓</span>
          </a>
          <a href="<?= $winUrl ?>" download class="khs-btn khs-btn--dark khs-btn--lg">
            <span>دانلود ویندوز پورتابل</span>
            <span aria-hidden="true">↓</span>
          </a>
          <a href="app.php" id="hero-vault-btn" class="khs-btn khs-btn--hero-outline khs-btn--lg">
            <span>ورود به پنل وب</span>
            <span aria-hidden="true">←</span>
          </a>
        </div>

        <div class="hero-meta">
          <span>اندروید ۸+ (<strong class="latin-inline"><?= $apkSize ?></strong>)</span>
          <span class="dot">•</span>
          <span>ویندوز ۱۰/۱۱ پورتابل (<strong class="latin-inline"><?= $winSize ?></strong>)</span>
          <span class="dot">•</span>
          <span>کارکرد کامل بدون نیاز به اکانت</span>
        </div>
      </div>

      <!-- Visual Interactive App Mockup -->
      <div class="hero-visual" aria-hidden="true">
        <div class="phone-frame">
          <div class="phone-top">
            <span class="mock-brand">khs.save</span>
            <span class="mock-pill">+ لینک</span>
          </div>

          <div class="mock-dark-card">
            <span class="mock-badge">IG • YT • X VAULT</span>
            <div class="mock-heading">کالکشن‌های من</div>
            <div class="mock-stats">
              <div><strong class="c-lime">42</strong><span>کل سیوها</span></div>
              <div><strong class="c-butter">6</strong><span>کالکشن‌ها</span></div>
              <div><strong class="c-mint">18</strong><span>آفلاین</span></div>
            </div>
          </div>

          <div class="mock-folders">
            <div class="mock-folder f-mint">
              <span class="mf-icon">☕</span>
              <strong>کافه</strong>
              <small>12 ذخیره • 5 آفلاین</small>
            </div>
            <div class="mock-folder f-butter">
              <span class="mf-icon">✦</span>
              <strong>طراحی و KHS</strong>
              <small>14 ذخیره • 7 آفلاین</small>
            </div>
            <div class="mock-folder f-sky">
              <span class="mf-icon">▶</span>
              <strong>ویدیو یوتیوب</strong>
              <small>9 ذخیره • 4 آفلاین</small>
            </div>
            <div class="mock-folder f-lilac">
              <span class="mf-icon">⚡</span>
              <strong>آموزش</strong>
              <small>7 ذخیره • 2 آفلاین</small>
            </div>
          </div>

          <!-- Floating Share Sheet preview -->
          <div class="mock-sheet">
            <div class="sheet-handle"></div>
            <div class="sheet-row">
              <strong>ذخیره در کالکشن</strong>
              <span class="sheet-tag">IG / YT / X</span>
            </div>
            <div class="sheet-toggle">
              <span>دانلود ویدیو و ذخیره آفلاین</span>
              <span class="fake-switch"><i></i></span>
            </div>
            <div class="sheet-cta">ذخیره و دانلود آفلاین</div>
          </div>
        </div>
      </div>
    </section>

    <!-- Pastel Category Feature Cards (KHS Signature Recipe) -->
    <section id="features" class="section">
      <div class="section-head">
        <span class="khs-badge">FEATURES</span>
        <h2>همه‌چیز برای مدیریت حرفه‌ای سیوها</h2>
        <p>ساده و سریع در استفاده روزمره، قدرتمند در آرشیو آفلاین و همگام‌سازی.</p>
      </div>

      <div class="features-grid">
        <article class="khs-card card-mint">
          <div class="card-icon">↗</div>
          <h3>ذخیره مستقیم از دکمه Share</h3>
          <p>در اینستاگرام، یوتیوب یا X (توییتر) روی Share بزن و <strong>khs social save</strong> را انتخاب کن؛ بدون خروج از اپ، کالکشن را انتخاب کن و برگرد.</p>
        </article>

        <article class="khs-card card-butter">
          <div class="card-icon">↓</div>
          <h3>دانلود و پخش آفلاین Full HD</h3>
          <p>ریلزهای اینستاگرام، ویدیوهای توییتر (X) و ویدیوها/شورتس یوتیوب (پیش‌فرض 720p و قابل تغییر تا 1080p Full HD همراه با صدا) را دانلود کن و بدون اینترنت در پلیر داخلی ببین.</p>
        </article>

        <article class="khs-card card-sky">
          <div class="card-icon">◉</div>
          <h3>کاملاً مستقل و بدون اجبار به اکانت</h3>
          <p>برای استفاده از اپلیکیشن نیازی به ساخت حساب نیست. تمام کالکشن‌ها و ویدیوها روی حافظه گوشی خودت می‌ماند.</p>
        </article>

        <article class="khs-card card-lilac">
          <div class="card-icon">⇄</div>
          <h3>همگام‌سازی ابری اختیاری</h3>
          <p>اگر خواستی روی لپ‌تاپ یا گوشی دوم هم به لینک‌ها دسترسی داشته باشی، با حساب شخصی <span class="latin-inline">save.aminkhs.com</span> سینک کن.</p>
        </article>
      </div>

      <!-- Secondary Utility Proof Row -->
      <div class="utility-strip">
        <div class="utility-item">
          <strong>فولدر‌بندی رنگی KHS</strong>
          <span>ساخت بی‌نهایت کالکشن با ۶ رنگ اختصاصی و جستجوی آنی</span>
        </div>
        <div class="utility-item">
          <strong>ناوبری سریع پایین صفحه</strong>
          <span>دسترسی تک‌لمسی به کالکشن‌ها، فایل‌های آفلاین‌شده، مدیریت حافظه و تنظیمات</span>
        </div>
        <div class="utility-item">
          <strong>تایم‌لاین فید اینستاگرامی + ۳ پین</strong>
          <span>پخش پشت‌سرهم ویدیوهای آفلاین به ترتیب تاریخ و پین‌کردن تا ۳ پست مهم بالای کالکشن‌ها</span>
        </div>
        <div class="utility-item">
          <strong>ایمپورت کالکشن‌های اینستاگرام (HTML)</strong>
          <span>وارد کردن یک‌جای کل کالکشن‌های قبلی (خروجی Muse یا اینستاگرام) و بکاپ JSON</span>
        </div>
      </div>
    </section>

    <!-- 3-Step How It Works -->
    <section id="how-it-works" class="section">
      <div class="section-head">
        <span class="khs-badge">HOW IT WORKS</span>
        <h2>فقط در ۳ قدم ساده</h2>
      </div>

      <div class="steps-grid">
        <article class="khs-card step-card">
          <span class="step-num">01</span>
          <h3>دکمه Share را بزن</h3>
          <p>زیر هر ریلز و پست اینستاگرام، ویدیوی X (توییتر) یا ویدیو و شورتس یوتیوب، روی ارسال (Share) بزن و اپ ما را انتخاب کن.</p>
        </article>

        <article class="khs-card step-card">
          <span class="step-num">02</span>
          <h3>کالکشن و حالت آفلاین را انتخاب کن</h3>
          <p>کالکشن موجود را انتخاب کن یا همان‌جا کالکشن جدید بساز. اگر خواستی ویدیو ذخیره شود، تیک دانلود آفلاین را روشن کن.</p>
        </article>

        <article class="khs-card step-card">
          <span class="step-num">03</span>
          <h3>آفلاین ببین یا در لپ‌تاپ باز کن</h3>
          <p>فایل‌های دانلودشده همیشه در تب آفلاین‌ها پایین صفحه آماده‌اند و در صورت ورود به حساب، لینک‌ها در لپ‌تاپ هم همگام می‌شوند.</p>
        </article>
      </div>
    </section>

    <!-- Dark Feature Section: Multi-Platform Roadmap -->
    <section id="platforms" class="dark-feature">
      <div class="dark-head">
        <div>
          <span class="pill-lime">MULTI-PLATFORM ECOSYSTEM</span>
          <h2>یک کالکشن، روی تمام دستگاه‌هایت</h2>
          <p>نسخه‌های اندروید، ویندوز پورتابل و پنل وب همین حالا آماده استفاده هستند و نسخه‌های بومی مک و iOS با همین سرویس همگام‌سازی در راه هستند.</p>
        </div>
        <div class="hero-cta">
          <a href="<?= $apkUrl ?>" download class="khs-btn khs-btn--primary khs-btn--lg">
            <span>دانلود اندروید</span>
            <span aria-hidden="true">↓</span>
          </a>
          <a href="<?= $winUrl ?>" download class="khs-btn khs-btn--dark-outline khs-btn--lg">
            <span>دانلود ویندوز</span>
            <span aria-hidden="true">↓</span>
          </a>
        </div>
      </div>

      <div class="platforms-grid">
        <!-- Android (Live) -->
        <div class="platform-card platform-live">
          <div class="platform-top">
            <span class="platform-name">Android</span>
            <span class="status-pill status-live">آماده دانلود • v<?= $apkVersion ?></span>
          </div>
          <p>اپلیکیشن نیتیو با Share Sheet مستقیم، دانلود آفلاین اینستاگرام، یوتیوب و X (توییتر)، پلیر داخلی، تایم‌لاین فید و همگام‌سازی ابری.</p>
          <a href="<?= $apkUrl ?>" download class="khs-btn khs-btn--primary full-w">دانلود مستقیم APK (<?= $apkSize ?>) ↓</a>
        </div>

        <!-- Windows Portable (Live!) -->
        <div class="platform-card platform-live">
          <div class="platform-top">
            <span class="platform-name">Windows Portable</span>
            <span class="status-pill status-live">آماده دانلود • v<?= $winVersion ?></span>
          </div>
          <p>نسخه دسکتاپ تک‌فایل و پورتابل بدون نیاز به نصب (با .NET داخلی)، تشخیص خودکار لینک از کلیپ‌بورد، پلیر آفلاین و سینک با گوشی.</p>
          <a href="<?= $winUrl ?>" download class="khs-btn khs-btn--primary full-w">دانلود پورتابل ویندوز (<?= $winSize ?>) ↓</a>
        </div>

        <!-- Web Vault (Live) -->
        <div class="platform-card platform-live">
          <div class="platform-top">
            <span class="platform-name">Web Vault</span>
            <span class="status-pill status-mint">فعال در مرورگر</span>
          </div>
          <p>دسترسی سریع به تمام کالکشن‌ها و لینک‌های همگام‌سازی‌شده از طریق مرورگر لپ‌تاپ، ویندوز، مک یا آیفون.</p>
          <a href="app.php" class="khs-btn khs-btn--dark-outline full-w">ورود به پنل وب ←</a>
        </div>

        <!-- macOS (Coming Soon) -->
        <div class="platform-card platform-soon">
          <div class="platform-top">
            <span class="platform-name">macOS</span>
            <span class="status-pill status-soon">به‌زودی</span>
          </div>
          <p>نسخه بومی مک با دسترسی سریع از منوبار و همگام‌سازی مستقیم کالکشن‌ها و لینک‌ها با گوشی و وب.</p>
          <span class="soon-note">در حال توسعه • متصل به save.aminkhs.com</span>
        </div>

        <!-- iOS (Coming Soon) -->
        <div class="platform-card platform-soon">
          <div class="platform-top">
            <span class="platform-name">iOS &amp; iPadOS</span>
            <span class="status-pill status-soon">به‌زودی</span>
          </div>
          <p>نسخه آیفون و آیپد با Share Extension مستقیم از اینستاگرام و یوتیوب، آرشیو آفلاین و سینک دوطرفه.</p>
          <span class="soon-note">در حال توسعه • تا انتشار از پنل وب استفاده کنید</span>
        </div>
      </div>
    </section>

    <!-- FAQ Section -->
    <section id="faq" class="section">
      <div class="section-head">
        <span class="khs-badge">FAQ</span>
        <h2>سوالات متداول</h2>
      </div>

      <div class="faq-list">
        <details class="khs-card faq-item" open>
          <summary>آیا برای استفاده از اپلیکیشن حتماً باید حساب کاربری بسازم؟</summary>
          <p>خیر! اپلیکیشن بدون هیچ اکانتی کاملاً کار می‌کند و همه کالکشن‌ها و ویدیوهای آفلاین روی خود گوشی ذخیره می‌شوند. ساخت حساب فقط زمانی لازم است که بخواهید لینک‌ها را بین گوشی و لپ‌تاپ (یا دستگاه‌های دیگر) همگام‌سازی کنید.</p>
        </details>

        <details class="khs-card faq-item">
          <summary>آیا ویدیوهای دانلودشده روی سایت آپلود می‌شوند؟</summary>
          <p>خیر. فایل‌های ویدیویی فقط روی حافظه گوشی خودتان ذخیره می‌شوند. در همگام‌سازی ابری صرفاً نام کالکشن‌ها، لینک‌ها و عنوان‌ها به‌صورت رمزنگاری‌شده از طریق HTTPS جابه‌جا می‌شوند و هیچ کاربر دیگری به لیست شما دسترسی ندارد.</p>
        </details>

        <details class="khs-card faq-item">
          <summary>کدام لینک‌ها برای ذخیره و دانلود آفلاین پشتیبانی می‌شوند؟</summary>
          <p>ریلزها، پست‌های ویدیویی، عکس‌ها، پست‌های اسلایدی اینستاگرام، ویدیوها و تصاویر X (توییتر) و همچنین ویدیوهای عادی و Shorts یوتیوب (پیش‌فرض 720p و قابل تنظیم بین 360p، 720p و 1080p Full HD همراه با صدا) به‌صورت مستقیم پشتیبانی می‌شوند.</p>
        </details>

        <details class="khs-card faq-item">
          <summary>چطور نسخه جدید اندروید را نصب کنم تا سیوهای قبلی پاک نشوند؟</summary>
          <p>کافی است فایل APK نسخه جدید را دانلود و مستقیم روی نسخه قبلی نصب (Update) کنید. دیتابیس اپلیکیشن به‌صورت امن به‌روزرسانی می‌شود و تمام کالکشن‌ها و ویدیوهای آفلاین شما حفظ می‌شوند.</p>
        </details>
      </div>
    </section>

    <!-- Final CTA Banner -->
    <section class="final-cta">
      <div class="final-cta-inner">
        <img src="assets/app-icon.png" alt="<?= $appTitle ?>" class="app-icon-lg">
        <h2>آماده‌ای سیوهات رو یک‌بار برای همیشه مرتب کنی؟</h2>
        <p>نسخه اندروید یا ویندوز پورتابل را همین حالا دانلود کن یا وارد پنل وب خصوصی خودت شو.</p>
        <div class="hero-cta" style="justify-content:center">
          <a href="<?= $apkUrl ?>" download class="khs-btn khs-btn--primary khs-btn--lg">دانلود اندروید v<?= $apkVersion ?> ↓</a>
          <a href="<?= $winUrl ?>" download class="khs-btn khs-btn--primary khs-btn--lg">دانلود ویندوز پورتابل ↓</a>
          <a href="app.php" class="khs-btn khs-btn--dark-outline khs-btn--lg">ورود به پنل وب ←</a>
        </div>
      </div>
    </section>
  </main>

  <footer class="site-footer">
    <div class="khs-container footer-row">
      <div class="footer-brand">
        <span class="brand-name-sm">khs.save</span>
        <span><?= $appTitle ?> • بخشی از مجموعه پروژه‌های <a href="https://aminkhs.com" target="_blank" rel="noopener">aminkhs.com</a></span>
      </div>
      <div class="footer-meta">
        <span>طراحی‌شده با KHS Design System (فونت استعداد)</span>
      </div>
    </div>
  </footer>

  <script>
    (() => {
      const THEME_KEY = 'khs_save_theme';
      const applyTheme = (t) => {
        if (t === 'dark') document.documentElement.setAttribute('data-theme', 'dark');
        else document.documentElement.removeAttribute('data-theme');
        localStorage.setItem(THEME_KEY, t);
      };
      const savedTheme = localStorage.getItem(THEME_KEY);
      if (savedTheme) applyTheme(savedTheme);

      document.getElementById('theme-toggle').onclick = () => {
        const isDark = document.documentElement.getAttribute('data-theme') === 'dark';
        applyTheme(isDark ? 'light' : 'dark');
      };

      // If user is already logged into Web Vault on this browser, personalize the Web Vault CTA
      const token = localStorage.getItem('khs_save_token');
      const user = localStorage.getItem('khs_save_user');
      if (token && user) {
        const navBtn = document.getElementById('nav-vault-btn');
        const heroBtn = document.getElementById('hero-vault-btn');
        if (navBtn) navBtn.textContent = 'کالکشن من (@' + user + ')';
        if (heroBtn) heroBtn.querySelector('span').textContent = 'باز کردن کالکشن من (@' + user + ')';
      }
    })();
  </script>
</body>
</html>
