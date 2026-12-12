package ir.khs.save.ui.screens

import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Login
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.rounded.Backup
import androidx.compose.material.icons.rounded.CloudDone
import androidx.compose.material.icons.rounded.CloudSync
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.Menu
import androidx.compose.material.icons.rounded.Restore
import androidx.compose.material.icons.rounded.Sync
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import ir.khs.save.BuildConfig
import ir.khs.save.data.AuthResult
import ir.khs.save.data.AutoDownloadMode
import ir.khs.save.data.UserPreferences
import ir.khs.save.data.YouTubeQuality
import ir.khs.save.ui.components.KhsBadge
import ir.khs.save.ui.components.KhsCard
import ir.khs.save.ui.components.KhsDarkButton
import ir.khs.save.ui.components.KhsOutlineButton
import ir.khs.save.ui.components.KhsPrimaryButton
import ir.khs.save.ui.components.KhsTextField
import ir.khs.save.ui.components.formatBytes
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.LocalKhsSemantics
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    prefs: UserPreferences,
    onSetThemeMode: (String) -> Unit,
    onSetAutoDownloadMode: (AutoDownloadMode) -> Unit,
    onSetYouTubeQuality: (YouTubeQuality) -> Unit,
    onSetWifiOnly: (Boolean) -> Unit,
    onSetLoopVideos: (Boolean) -> Unit,
    onSaveAdvancedDownloader: (resolverUrl: String, cookie: String) -> Unit,
    onLoginAccount: suspend (serverUrl: String, username: String, password: String) -> AuthResult,
    onRegisterAccount: suspend (serverUrl: String, username: String, password: String, inviteCode: String) -> AuthResult,
    onSyncNow: suspend () -> Pair<Boolean, String>,
    onLogoutAccount: suspend () -> Unit,
    onCalculateStorageBytes: suspend () -> Long,
    onClearAllOfflineFiles: suspend () -> Unit,
    onExportBackupJson: suspend () -> String,
    onImportBackupOrHtml: suspend (String) -> Pair<Int, Int>
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val semantics = LocalKhsSemantics.current

    var storageBytes by remember { mutableLongStateOf(0L) }
    var resolverInput by remember(prefs.customResolverUrl) { mutableStateOf(prefs.customResolverUrl) }
    var cookieInput by remember(prefs.instagramCookie) { mutableStateOf(prefs.instagramCookie) }
    var showClearDialog by remember { mutableStateOf(false) }
    var showAuthDialog by remember { mutableStateOf(false) }
    var showLogoutDialog by remember { mutableStateOf(false) }
    var isSyncing by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        storageBytes = onCalculateStorageBytes()
    }

    val exportLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/json")
    ) { uri ->
        if (uri != null) {
            scope.launch {
                runCatching {
                    val json = onExportBackupJson()
                    context.contentResolver.openOutputStream(uri)?.use { it.write(json.toByteArray()) }
                }.onSuccess {
                    Toast.makeText(context, "فایل پشتیبان با موفقیت ذخیره شد", Toast.LENGTH_SHORT).show()
                }.onFailure {
                    Toast.makeText(context, "خطا در ذخیره فایل پشتیبان", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    val importLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                runCatching {
                    val text = context.contentResolver.openInputStream(uri)?.bufferedReader()?.readText().orEmpty()
                    onImportBackupOrHtml(text)
                }.onSuccess { (colsCount, itemsCount) ->
                    val msg = if (colsCount > 0) {
                        "$colsCount کالکشن و $itemsCount سیو با موفقیت ایمپورت شد"
                    } else {
                        "$itemsCount مورد با موفقیت ایمپورت شد"
                    }
                    Toast.makeText(context, msg, Toast.LENGTH_LONG).show()
                }.onFailure { err ->
                    Toast.makeText(context, err.message ?: "فایل انتخاب‌شده معتبر نبود", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets.statusBars,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background
                ),
                title = {
                    Text("تنظیمات", style = MaterialTheme.typography.titleLarge)
                }
            )
        }
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // 0. Optional Cloud Sync Account Card
            item {
                if (prefs.isLoggedIn) {
                    KhsCard(
                        modifier = Modifier.fillMaxWidth(),
                        containerColor = if (semantics.isDark) Color(0xFF1E3A28) else Khs.Mint,
                        contentColor = if (semantics.isDark) Khs.Mint else Khs.MintInk,
                        borderColor = null
                    ) {
                        Column(
                            modifier = Modifier.padding(18.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(Icons.Rounded.CloudDone, contentDescription = null)
                                    Column {
                                        Text(
                                            text = "همگام‌سازی ابری فعال",
                                            style = MaterialTheme.typography.titleMedium
                                        )
                                        Text(
                                            text = "@${prefs.authUsername} • ${prefs.syncServerUrl.removePrefix("https://")}",
                                            style = MaterialTheme.typography.bodySmall
                                        )
                                    }
                                }
                                KhsBadge(
                                    text = "SYNC ON",
                                    containerColor = Khs.Ink,
                                    contentColor = Khs.Lime,
                                    useLatinFont = true
                                )
                            }

                            if (prefs.lastSyncStatus.isNotBlank()) {
                                Text(
                                    text = "وضعیت: ${prefs.lastSyncStatus}",
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                KhsDarkButton(
                                    onClick = {
                                        if (!isSyncing) {
                                            scope.launch {
                                                isSyncing = true
                                                val (_, msg) = onSyncNow()
                                                isSyncing = false
                                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                            }
                                        }
                                    },
                                    enabled = !isSyncing,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    if (isSyncing) {
                                        CircularProgressIndicator(
                                            modifier = Modifier.size(18.dp),
                                            color = Khs.Lime,
                                            strokeWidth = 2.dp
                                        )
                                    } else {
                                        Icon(Icons.Rounded.Sync, contentDescription = null, modifier = Modifier.size(18.dp))
                                    }
                                    Spacer(Modifier.width(6.dp))
                                    Text(if (isSyncing) "در حال سینک..." else "همگام‌سازی الان")
                                }
                                KhsOutlineButton(
                                    onClick = { showLogoutDialog = true }
                                ) {
                                    Icon(Icons.AutoMirrored.Rounded.Logout, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(4.dp))
                                    Text("خروج")
                                }
                            }
                        }
                    }
                } else {
                    KhsCard(modifier = Modifier.fillMaxWidth()) {
                        Column(
                            modifier = Modifier.padding(18.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(Icons.Rounded.CloudSync, contentDescription = null)
                                    Text("همگام‌سازی بین دستگاه‌ها", style = MaterialTheme.typography.titleMedium)
                                }
                                KhsBadge(text = "اختیاری")
                            }
                            Text(
                                text = "اپ بدون اکانت هم کاملاً کار می‌کند. اگر می‌خواهی کالکشن‌ها و لینک‌هایت در لپ‌تاپ (save.aminkhs.com) و دستگاه‌های دیگر همگام باشند، وارد شو یا حساب بساز. ویدیوهای آفلاین فقط روی گوشی می‌مانند.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            KhsPrimaryButton(
                                onClick = { showAuthDialog = true },
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Icon(Icons.AutoMirrored.Rounded.Login, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(8.dp))
                                Text("ورود یا ساخت حساب همگام‌سازی")
                            }
                        }
                    }
                }
            }

            // 1. Appearance (KHS Theme)
            item {
                KhsCard(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier.padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Text("ظاهر اپلیکیشن (KHS)", style = MaterialTheme.typography.titleMedium)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            listOf(
                                "system" to "سیستم",
                                "light" to "روشن",
                                "dark" to "تاریک"
                            ).forEach { (key, label) ->
                                val selected = prefs.themeMode == key
                                Surface(
                                    onClick = { onSetThemeMode(key) },
                                    modifier = Modifier.weight(1f),
                                    shape = Khs.RadiusPill,
                                    color = if (selected) Khs.Lime else MaterialTheme.colorScheme.surfaceVariant,
                                    contentColor = if (selected) Khs.Ink else MaterialTheme.colorScheme.onSurface,
                                    border = if (selected) BorderStroke(1.5.dp, Khs.Ink) else null
                                ) {
                                    Text(
                                        text = label,
                                        modifier = Modifier.padding(vertical = 10.dp),
                                        style = MaterialTheme.typography.labelLarge,
                                        textAlign = TextAlign.Center
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // 2. Offline Download Preferences
            item {
                KhsCard(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier.padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Text("تنظیمات دانلود آفلاین", style = MaterialTheme.typography.titleMedium)
                        Text(
                            text = "حالت پیش‌فرض گزینه «دانلود ویدیو» در پنجره Share:",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )

                        AutoDownloadMode.entries.forEach { mode ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { onSetAutoDownloadMode(mode) }
                                    .padding(vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                RadioButton(
                                    selected = prefs.autoDownloadMode == mode,
                                    onClick = { onSetAutoDownloadMode(mode) }
                                )
                                Spacer(Modifier.width(6.dp))
                                Column {
                                    Text(mode.labelFa, style = MaterialTheme.typography.titleSmall)
                                    Text(
                                        text = mode.subtitleFa,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                            }
                        }

                        Spacer(Modifier.height(6.dp))

                        Text("کیفیت دانلود ویدیوهای یوتیوب", style = MaterialTheme.typography.titleSmall)
                        Text(
                            text = "به‌صورت پیش‌فرض روی 720p دانلود می‌شود. برای Full HD می‌توانید 1080p را انتخاب کنید:",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            YouTubeQuality.entries.forEach { q ->
                                val selected = prefs.youtubeQuality == q
                                Surface(
                                    onClick = { onSetYouTubeQuality(q) },
                                    modifier = Modifier.weight(1f),
                                    shape = Khs.RadiusPill,
                                    color = if (selected) Khs.Lime else MaterialTheme.colorScheme.surfaceVariant,
                                    contentColor = if (selected) Khs.Ink else MaterialTheme.colorScheme.onSurface,
                                    border = if (selected) BorderStroke(1.5.dp, Khs.Ink) else null
                                ) {
                                    Column(
                                        modifier = Modifier.padding(vertical = 8.dp, horizontal = 4.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally
                                    ) {
                                        Text(
                                            text = q.badge,
                                            style = MaterialTheme.typography.labelLarge,
                                            textAlign = TextAlign.Center
                                        )
                                        Text(
                                            text = when (q) {
                                                YouTubeQuality.P360 -> "کم‌حجم"
                                                YouTubeQuality.P720 -> "پیش‌فرض"
                                                YouTubeQuality.P1080 -> "Full HD"
                                            },
                                            style = MaterialTheme.typography.labelSmall,
                                            textAlign = TextAlign.Center
                                        )
                                    }
                                }
                            }
                        }

                        Spacer(Modifier.height(4.dp))

                        SettingsSwitchRow(
                            title = "دانلود فقط روی وای‌فای",
                            subtitle = "تا اتصال به Wi-Fi دانلودها در صف بمانند",
                            checked = prefs.wifiOnlyDownloads,
                            onCheckedChange = onSetWifiOnly
                        )

                        SettingsSwitchRow(
                            title = "پخش تکراری خودکار ریلزها و شورتس (Loop)",
                            subtitle = "مناسب برای تماشای ویدیوهای کوتاه آفلاین",
                            checked = prefs.loopVideos,
                            onCheckedChange = onSetLoopVideos
                        )
                    }
                }
            }

            // 3. Advanced Downloader Settings
            item {
                KhsCard(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier.padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text("موتور دانلود پیشرفته", style = MaterialTheme.typography.titleMedium)
                            KhsBadge(text = "اختیاری")
                        }
                        Text(
                            text = "اپ به‌صورت پیش‌فرض ریلزها و ویدیوهای عمومی اینستاگرام و یوتیوب را مستقیم دانلود می‌کند. اگر سرور شخصی Cobalt داری یا می‌خواهی پست‌های محدودشده را دانلود کنی، می‌توانی این فیلدها را تنظیم کنی:",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        KhsTextField(
                            value = resolverInput,
                            onValueChange = { resolverInput = it },
                            label = "آدرس API دانلودر (مثلاً Cobalt)",
                            placeholder = "https://your-cobalt-server.com/"
                        )
                        KhsTextField(
                            value = cookieInput,
                            onValueChange = { cookieInput = it },
                            label = "کوکی نشست اینستاگرام (اختیاری)",
                            placeholder = "sessionid=...; ds_user_id=..."
                        )
                        KhsPrimaryButton(
                            onClick = {
                                onSaveAdvancedDownloader(resolverInput, cookieInput)
                                Toast.makeText(context, "تنظیمات دانلودر ذخیره شد", Toast.LENGTH_SHORT).show()
                            },
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text("ذخیره تنظیمات دانلودر")
                        }
                    }
                }
            }

            // 4. Storage & Backup
            item {
                KhsCard(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier.padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Text("حافظه و پشتیبان‌گیری", style = MaterialTheme.typography.titleMedium)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text("فضای اشغال‌شده فایل‌های آفلاین:", style = MaterialTheme.typography.bodyMedium)
                            KhsBadge(text = formatBytes(storageBytes), useLatinFont = true)
                        }
                        KhsOutlineButton(
                            onClick = { showClearDialog = true },
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Icon(Icons.Rounded.DeleteSweep, contentDescription = null, tint = semantics.error)
                            Spacer(Modifier.width(8.dp))
                            Text("پاکسازی همه فایل‌های آفلاین", color = semantics.error)
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            KhsDarkButton(
                                onClick = { exportLauncher.launch("khs-save-backup.json") },
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Rounded.Backup, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("بکاپ JSON")
                            }
                            KhsOutlineButton(
                                onClick = { importLauncher.launch(arrayOf("text/html", "application/json", "text/plain", "*/*")) },
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Rounded.Restore, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("ایمپورت HTML/JSON")
                            }
                        }
                        Text(
                            text = "پشتیبانی از فایل بکاپ JSON اپ و فایل HTML خروجی کالکشن‌های اینستاگرام (Muse و خروجی رسمی اینستاگرام).",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }

            // 5. About KHS
            item {
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = Khs.Ink,
                    contentColor = Khs.White,
                    borderColor = null
                ) {
                    Column(
                        modifier = Modifier.padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        KhsBadge(
                            text = "KHS DESIGN SYSTEM v1.1",
                            containerColor = Khs.Lime,
                            contentColor = Khs.Ink,
                            useLatinFont = true
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            text = "khs social save — نسخه ${BuildConfig.VERSION_NAME}",
                            style = MaterialTheme.typography.titleMedium,
                            color = Khs.White
                        )
                        Text(
                            text = "مدیریت اختصاصی سیوهای اینستاگرام، یوتیوب و X (توییتر) با کالکشن‌بندی، آرشیو آفلاین و همگام‌سازی ابری اختیاری. تایپوگرافی: فونت استعداد (Estedad, OFL-1.1) و Inter.",
                            style = MaterialTheme.typography.bodySmall,
                            color = Color(0xFFBAC0B5)
                        )
                    }
                }
            }
        }
    }

    if (showAuthDialog) {
        SyncAuthDialog(
            initialServerUrl = prefs.syncServerUrl,
            onDismiss = { showAuthDialog = false },
            onLogin = { server, user, pass ->
                val res = onLoginAccount(server, user, pass)
                if (res.ok) {
                    showAuthDialog = false
                    Toast.makeText(context, "خوش آمدی @${res.username}! همگام‌سازی انجام شد", Toast.LENGTH_SHORT).show()
                }
                res
            },
            onRegister = { server, user, pass, invite ->
                val res = onRegisterAccount(server, user, pass, invite)
                if (res.ok) {
                    showAuthDialog = false
                    Toast.makeText(context, "حساب @${res.username} ساخته و همگام‌سازی شد", Toast.LENGTH_SHORT).show()
                }
                res
            }
        )
    }

    if (showLogoutDialog) {
        AlertDialog(
            onDismissRequest = { showLogoutDialog = false },
            shape = Khs.RadiusCard,
            title = { Text("خروج از حساب همگام‌سازی؟") },
            text = { Text("سیوها و فایل‌های آفلاین موجود روی گوشی پاک نمی‌شوند؛ فقط همگام‌سازی با سرور متوقف می‌شود.") },
            confirmButton = {
                TextButton(onClick = {
                    showLogoutDialog = false
                    scope.launch {
                        onLogoutAccount()
                        Toast.makeText(context, "از حساب خارج شدید", Toast.LENGTH_SHORT).show()
                    }
                }) {
                    Text("خروج از حساب", color = semantics.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { showLogoutDialog = false }) { Text("انصراف") }
            }
        )
    }

    if (showClearDialog) {
        AlertDialog(
            onDismissRequest = { showClearDialog = false },
            shape = Khs.RadiusCard,
            title = { Text("پاکسازی حافظه آفلاین؟") },
            text = { Text("ویدیوهای دانلودشده پاک می‌شوند اما کالکشن‌ها و لینک‌های ذخیره شده حفظ می‌شوند.") },
            confirmButton = {
                TextButton(onClick = {
                    showClearDialog = false
                    scope.launch {
                        onClearAllOfflineFiles()
                        storageBytes = onCalculateStorageBytes()
                        Toast.makeText(context, "فایل‌های آفلاین پاکسازی شدند", Toast.LENGTH_SHORT).show()
                    }
                }) {
                    Text("پاکسازی", color = semantics.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { showClearDialog = false }) { Text("انصراف") }
            }
        )
    }
}

@Composable
private fun SyncAuthDialog(
    initialServerUrl: String,
    onDismiss: () -> Unit,
    onLogin: suspend (serverUrl: String, username: String, password: String) -> AuthResult,
    onRegister: suspend (serverUrl: String, username: String, password: String, inviteCode: String) -> AuthResult
) {
    val scope = rememberCoroutineScope()
    val semantics = LocalKhsSemantics.current

    var isRegister by remember { mutableStateOf(false) }
    var serverUrl by remember { mutableStateOf(initialServerUrl) }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var inviteCode by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        shape = Khs.RadiusCard,
        title = {
            Text(
                text = if (isRegister) "ساخت حساب همگام‌سازی" else "ورود به حساب همگام‌سازی",
                style = MaterialTheme.typography.titleLarge
            )
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    listOf(false to "ورود", true to "ساخت حساب").forEach { (reg, label) ->
                        val active = isRegister == reg
                        Surface(
                            onClick = { if (!busy) { isRegister = reg; errorMsg = null } },
                            modifier = Modifier.weight(1f),
                            shape = Khs.RadiusPill,
                            color = if (active) Khs.Ink else MaterialTheme.colorScheme.surfaceVariant,
                            contentColor = if (active) Khs.Lime else MaterialTheme.colorScheme.onSurface
                        ) {
                            Text(
                                text = label,
                                modifier = Modifier.padding(vertical = 9.dp),
                                style = MaterialTheme.typography.labelLarge,
                                textAlign = TextAlign.Center
                            )
                        }
                    }
                }

                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    KhsTextField(
                        value = username,
                        onValueChange = { username = it; errorMsg = null },
                        label = "نام کاربری (انگلیسی)",
                        placeholder = "aminkhs"
                    )
                }

                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    OutlinedTextField(
                        value = password,
                        onValueChange = { password = it; errorMsg = null },
                        modifier = Modifier.fillMaxWidth(),
                        label = { Text("رمز عبور") },
                        placeholder = { Text("حداقل ۶ کاراکتر") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        shape = Khs.RadiusField,
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedBorderColor = semantics.focus,
                            focusedLabelColor = semantics.focus,
                            cursorColor = semantics.focus,
                            unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
                            unfocusedContainerColor = MaterialTheme.colorScheme.surface,
                            focusedContainerColor = MaterialTheme.colorScheme.surface
                        )
                    )
                }

                if (isRegister) {
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                        KhsTextField(
                            value = inviteCode,
                            onValueChange = { inviteCode = it },
                            label = "کد دعوت (در صورت نیاز)",
                            placeholder = "اختیاری"
                        )
                    }
                }

                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    KhsTextField(
                        value = serverUrl,
                        onValueChange = { serverUrl = it },
                        label = "آدرس سرور همگام‌سازی",
                        placeholder = UserPreferences.DEFAULT_SYNC_SERVER_URL
                    )
                }

                if (!errorMsg.isNullOrBlank()) {
                    Text(
                        text = errorMsg!!,
                        style = MaterialTheme.typography.bodySmall,
                        color = semantics.error
                    )
                }
            }
        },
        confirmButton = {
            KhsPrimaryButton(
                onClick = {
                    if (busy) return@KhsPrimaryButton
                    scope.launch {
                        busy = true
                        errorMsg = null
                        val res = if (isRegister) {
                            onRegister(serverUrl, username, password, inviteCode)
                        } else {
                            onLogin(serverUrl, username, password)
                        }
                        if (!res.ok) {
                            errorMsg = res.error ?: "خطا در ارتباط با سرور"
                        }
                        busy = false
                    }
                },
                enabled = !busy && username.isNotBlank() && password.length >= 6
            ) {
                if (busy) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        color = Khs.Ink,
                        strokeWidth = 2.dp
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text(if (isRegister) "ثبت‌نام و سینک" else "ورود و سینک")
            }
        },
        dismissButton = {
            KhsOutlineButton(
                onClick = onDismiss,
                enabled = !busy
            ) { Text("انصراف") }
        }
    )
}

@Composable
private fun SettingsSwitchRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onCheckedChange(!checked) }
            .padding(vertical = 4.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Spacer(Modifier.width(10.dp))
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Khs.Ink,
                checkedTrackColor = Khs.Lime
            )
        )
    }
}
