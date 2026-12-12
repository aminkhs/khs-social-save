# راهنمای راه‌اندازی `save.aminkhs.com` (صفحه لندینگ + دانلود اپ + پنل وب و سینک) روی cPanel

این پوشه (`server-cpanel`) شامل:
- **صفحه لندینگ معرفی و دانلود اپ (`index.php`):** معرفی امکانات، دانلود مستقیم APK اندروید، نقشه راه ویندوز/مک/iOS و لینک ورود به پنل وب.
- **پنل وب خصوصی (`app.php` یا `/app`):** صفحه لاگین و داشبورد مدیریت سیوها روی لپ‌تاپ.
- **REST API همگام‌سازی (`api.php`):** سینک دوطرفه بین اندروید، وب و نسخه‌های آینده ویندوز، مک و iOS.
- **فایل APK آماده دانلود (`downloads/khs-instagram-collection-v1.2.0.apk`):** دکمه دانلود سایت بلافاصله بعد از آپلود کار می‌کند.

---

## مراحل نصب روی cPanel (در کمتر از ۵ دقیقه)

1. در cPanel ساب‌دامین `save.aminkhs.com` را بسازید و **AutoSSL (HTTPS)** را فعال کنید.
2. در **MultiPHP Manager** مطمئن شوید نسخه PHP ساب‌دامین روی **PHP 8.1 یا بالاتر** است.
3. فایل زیپ `save-aminkhs-cpanel.zip` را داخل پوشه روت `save.aminkhs.com` آپلود و **Extract** کنید (و بعد فایل `.zip` را حذف کنید).
4. در مرورگر بررسی کنید:
   - `https://save.aminkhs.com` ← صفحه لندینگ و دانلود اپ
   - `https://save.aminkhs.com/app` (یا `app.php`) ← پنل وب و لاگین
   - `https://save.aminkhs.com/api.php?route=health` ← تست سلامت سرور (`"ok": true`)

---

## آپدیت کردن فایل APK در آینده
هر زمان نسخه جدیدی از اپ آماده شد، فقط فایل APK جدید را داخل پوشه `downloads/` آپلود کنید و ۳ خط `APK_VERSION`، `APK_FILENAME` و `APK_SIZE_MB` را در `config.php` به‌روزرسانی کنید.
