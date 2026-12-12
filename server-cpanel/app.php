<?php
require_once __DIR__ . '/config.php';
$inviteRequired = INVITE_CODE !== '';
$registrationOpen = ALLOW_REGISTRATION;
?><!doctype html>
<html lang="fa" dir="rtl">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex, nofollow">
  <link rel="icon" type="image/png" href="assets/app-icon.png">
  <title>پنل وب — <?= htmlspecialchars(APP_TITLE, ENT_QUOTES, 'UTF-8') ?></title>
  <link rel="stylesheet" href="assets/style.css">
</head>
<body data-invite-required="<?= $inviteRequired ? '1' : '0' ?>" data-reg-open="<?= $registrationOpen ? '1' : '0' ?>">

  <!-- AUTH VIEW (Only thing visible before login) -->
  <section id="auth-view" class="auth-shell">
    <div class="auth-card khs-card">
      <div class="auth-head">
        <div class="brand">khs.save</div>
        <span class="khs-badge">PRIVATE SYNC</span>
      </div>
      <h1 class="auth-title">ورود به کالکشن شخصی</h1>
      <p class="auth-sub">لینک‌های اینستاگرام، یوتیوب و X (توییتر) خود را بین گوشی و لپ‌تاپ همگام‌سازی کن.</p>

      <div class="tabs" id="auth-tabs">
        <button type="button" class="tab active" data-mode="login">ورود</button>
        <?php if ($registrationOpen): ?>
        <button type="button" class="tab" data-mode="register">ساخت حساب</button>
        <?php endif; ?>
      </div>

      <form id="auth-form" class="form-stack">
        <div class="field-group">
          <label for="auth-username">نام کاربری (انگلیسی)</label>
          <input id="auth-username" class="khs-field ltr-input" autocomplete="username" placeholder="مثلاً: aminkhs" required>
        </div>
        <div class="field-group">
          <label for="auth-password">رمز عبور</label>
          <input id="auth-password" type="password" class="khs-field ltr-input" autocomplete="current-password" placeholder="حداقل ۶ کاراکتر" required>
        </div>
        <div class="field-group hidden" id="invite-group">
          <label for="auth-invite">کد دعوت</label>
          <input id="auth-invite" class="khs-field ltr-input" placeholder="کد دعوت را وارد کنید">
        </div>
        <div id="auth-error" class="error-box hidden"></div>
        <button type="submit" id="auth-submit" class="khs-button khs-button--primary full-w">ورود به حساب</button>
        <a href="./" class="back-home-link">← بازگشت به صفحه معرفی و دانلود اپ</a>
      </form>
    </div>
  </section>

  <!-- DASHBOARD VIEW (Visible only after login) -->
  <main id="app-view" class="khs-container hidden">
    <header class="topbar">
      <div class="topbar-start">
        <a href="./" class="brand" style="text-decoration:none">khs.save</a>
        <span class="khs-badge" id="user-pill">@user</span>
      </div>
      <div class="topbar-actions">
        <button type="button" id="btn-admin-stats" class="khs-button khs-button--dark hidden">آمار دانلود و بازدید</button>
        <button type="button" id="btn-import-file" class="khs-button khs-button--outline">ایمپورت HTML/JSON</button>
        <input type="file" id="import-file-input" accept=".html,.htm,.json,text/html,application/json" class="hidden">
        <button type="button" id="btn-sync" class="khs-button khs-button--outline">همگام‌سازی</button>
        <button type="button" id="btn-add-link" class="khs-button khs-button--primary">+ افزودن لینک</button>
        <button type="button" id="btn-theme" class="khs-button khs-button--outline" title="تغییر تم">◐</button>
        <button type="button" id="btn-logout" class="khs-button khs-button--dark">خروج</button>
      </div>
    </header>

    <!-- ADMIN ANALYTICS VIEW (Strictly visible only to aminkhs) -->
    <section id="admin-panel" class="admin-panel hidden">
      <div class="admin-head">
        <div>
          <span class="khs-badge khs-badge--lime">ADMIN ANALYTICS • AMINKHS</span>
          <h2>آمار بازدید سایت و دانلود نسخه‌ها</h2>
        </div>
        <div class="topbar-actions">
          <button type="button" id="btn-refresh-admin" class="khs-button khs-button--primary">بروزرسانی آمار</button>
          <button type="button" id="btn-close-admin" class="khs-button khs-button--outline">بازگشت به کالکشن‌ها</button>
        </div>
      </div>

      <div class="admin-summary-grid" id="admin-summary-grid"></div>

      <h3 class="admin-subhead">تعداد دانلود به تفکیک پلتفرم</h3>
      <div class="admin-platforms-grid" id="admin-platforms-grid"></div>

      <h3 class="admin-subhead">آخرین دانلودهای ثبت‌شده</h3>
      <div class="khs-card admin-table-wrap">
        <table class="admin-table">
          <thead>
            <tr>
              <th>پلتفرم</th>
              <th>نسخه</th>
              <th>زمان</th>
              <th>دستگاه / مرورگر</th>
            </tr>
          </thead>
          <tbody id="admin-recent-body"></tbody>
        </table>
      </div>
    </section>

    <div id="vault-workspace">
    <!-- KHS Dark Summary Strip -->
    <section class="hero-strip">
      <div>
        <span class="khs-badge khs-badge--lime">IG • YT • X CLOUD VAULT</span>
        <h1 class="hero-heading">کالکشن‌های همگام‌سازی‌شده</h1>
        <p class="hero-meta" id="sync-status-text">آماده همگام‌سازی</p>
      </div>
      <div class="metrics">
        <div class="metric-tile">
          <div class="metric-val" id="stat-items">0</div>
          <div class="metric-lbl">کل سیوها</div>
        </div>
        <div class="metric-tile">
          <div class="metric-val metric-butter" id="stat-cols">0</div>
          <div class="metric-lbl">کالکشن‌ها</div>
        </div>
      </div>
    </section>

    <!-- Search & New Collection -->
    <section class="toolbar">
      <input id="search-input" class="khs-field" placeholder="جستجو در عنوان، کپشن، پیج یا لینک...">
      <button type="button" id="btn-new-col" class="khs-button khs-button--outline">+ کالکشن جدید</button>
    </section>

    <!-- Pinned Posts Strip (Max 3 above collections) -->
    <section id="pinned-section" class="pinned-section hidden">
      <div class="pinned-head">
        <span class="khs-badge khs-badge--lime">پین‌شده‌ها (<span id="pinned-count">0</span>/3)</span>
        <span class="pinned-hint">دسترسی سریع بالای کالکشن‌ها</span>
      </div>
      <div id="pinned-grid" class="pinned-grid"></div>
    </section>

    <!-- Collections Folder Strip -->
    <section id="collections-grid" class="folders-grid"></section>

    <!-- Active Collection Header + Items Grid / Timeline -->
    <section class="items-section">
      <div class="section-head">
        <h2 id="active-col-title">همه ذخیره‌ها</h2>
        <div class="section-head-actions">
          <button type="button" id="btn-sort-order" class="khs-button khs-button--outline">جدیدترین ↓</button>
          <button type="button" id="btn-view-mode" class="khs-button khs-button--outline">نمایش تایم‌لاین</button>
          <button type="button" id="btn-del-col" class="khs-button khs-button--outline hidden">حذف این کالکشن</button>
        </div>
      </div>
      <div id="items-grid" class="items-grid"></div>
      <div id="empty-state" class="khs-card empty-state hidden">
        هنوز لینکی در این بخش ذخیره نشده است. از گوشی با Share ذخیره کن یا بالا روی «+ افزودن لینک» بزن.
      </div>
    </section>
    </div>
  </main>

  <!-- Modal: Add Link -->
  <div id="modal-link" class="modal-backdrop hidden">
    <div class="khs-card modal-box">
      <h3>افزودن لینک اینستاگرام، یوتیوب یا X (توییتر)</h3>
      <form id="form-link" class="form-stack">
        <div class="field-group">
          <label for="link-url">لینک پست، ریلز، ویدیو یوتیوب یا توییت X</label>
          <input id="link-url" class="khs-field ltr-input" placeholder="https://www.instagram.com/reel/... یا https://x.com/..." required>
        </div>
        <div class="field-group">
          <label for="link-title">عنوان / یادداشت (اختیاری)</label>
          <input id="link-title" class="khs-field" placeholder="توضیح کوتاه...">
        </div>
        <div class="field-group">
          <label for="link-col">کالکشن مقصد</label>
          <select id="link-col" class="khs-field"></select>
        </div>
        <div class="modal-actions">
          <button type="submit" class="khs-button khs-button--primary">ذخیره و سینک</button>
          <button type="button" class="khs-button khs-button--outline" data-close-modal>انصراف</button>
        </div>
      </form>
    </div>
  </div>

  <!-- Modal: New Collection -->
  <div id="modal-col" class="modal-backdrop hidden">
    <div class="khs-card modal-box">
      <h3>ساخت کالکشن جدید</h3>
      <form id="form-col" class="form-stack">
        <div class="field-group">
          <label for="col-name">نام کالکشن</label>
          <input id="col-name" class="khs-field" placeholder="مثلاً: کافه، آموزش، طراحی..." required>
        </div>
        <div class="field-group">
          <label>رنگ فولدر (KHS)</label>
          <div class="swatches" id="col-swatches">
            <button type="button" class="swatch active" data-color="mint" style="background:#C9EDCF" title="نعنایی"></button>
            <button type="button" class="swatch" data-color="butter" style="background:#F8E58D" title="کره‌ای"></button>
            <button type="button" class="swatch" data-color="sky" style="background:#B9DDF5" title="آسمانی"></button>
            <button type="button" class="swatch" data-color="lilac" style="background:#DED3F7" title="یاسی"></button>
            <button type="button" class="swatch" data-color="neutral" style="background:#E8E9E4" title="سفید"></button>
            <button type="button" class="swatch" data-color="dark" style="background:#161715" title="تیره"></button>
          </div>
        </div>
        <div class="modal-actions">
          <button type="submit" class="khs-button khs-button--primary">ساخت کالکشن</button>
          <button type="button" class="khs-button khs-button--outline" data-close-modal>انصراف</button>
        </div>
      </form>
    </div>
  </div>

  <div id="toast" class="toast hidden"></div>
  <script src="assets/app.js"></script>
</body>
</html>
