package ir.khs.save

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.BookmarkAdd
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DownloadForOffline
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ir.khs.save.data.AutoDownloadMode
import ir.khs.save.data.CollectionSummary
import ir.khs.save.data.YouTubeQuality
import ir.khs.save.media.InstagramUrlParser
import ir.khs.save.ui.components.CollectionColorPicker
import ir.khs.save.ui.components.KhsBadge
import ir.khs.save.ui.components.KhsBrandMark
import ir.khs.save.ui.components.KhsCard
import ir.khs.save.ui.components.KhsDarkButton
import ir.khs.save.ui.components.KhsPrimaryButton
import ir.khs.save.ui.components.KhsTextField
import ir.khs.save.ui.theme.CollectionColor
import ir.khs.save.ui.theme.InterFont
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.KhsSaveTheme
import ir.khs.save.ui.theme.LocalKhsSemantics
import kotlinx.coroutines.launch

/**
 * Transparent overlay activity launched directly from Instagram's Android Share Sheet.
 * Lets the user pick or create a collection and optionally download the video offline,
 * then immediately returns the user back to Instagram.
 */
class ShareReceiverActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val sharedText = extractSharedPayload(intent)
        val parsed = sharedText?.let { InstagramUrlParser.parse(it) }
        if (parsed == null) {
            Toast.makeText(this, "لینک معتبری برای ذخیره پیدا نشد", Toast.LENGTH_SHORT).show()
            finish()
            return
        }

        val app = application as KhsSaveApplication
        val onWifi = isOnWifi(this)

        setContent {
            val prefs by app.preferencesStore.preferences.collectAsState(initial = null)
            val summaries by app.repository.collectionSummaries.collectAsState(initial = emptyList())
            val scope = rememberCoroutineScope()

            KhsSaveTheme(themeMode = prefs?.themeMode ?: "system") {
                val ytQuality = prefs?.youtubeQuality ?: YouTubeQuality.P720
                ShareCollectionSheet(
                    canonicalUrl = parsed.canonicalUrl,
                    sourceHeaderLabel = when {
                        parsed.isYouTube -> parsed.postType.labelFa
                        parsed.isTwitter -> parsed.postType.labelFa
                        parsed.isInstagram -> "${parsed.postType.labelFa} اینستاگرام"
                        else -> "لینک ذخیره شده"
                    },
                    postTypeBadgeEn = parsed.postType.badgeEn,
                    isYouTube = parsed.isYouTube,
                    youtubeQuality = ytQuality,
                    summaries = summaries,
                    defaultCollectionId = prefs?.lastUsedCollectionId ?: 0L,
                    defaultOfflineDownload = when (prefs?.autoDownloadMode) {
                        AutoDownloadMode.ALWAYS -> true
                        AutoDownloadMode.WIFI -> onWifi
                        else -> false
                    },
                    onCreateCollection = { name, colorKey ->
                        app.repository.createCollection(name, colorKey)
                    },
                    onConfirmSave = { colId, colName, title, downloadOffline ->
                        scope.launch {
                            val targetId = if (colId > 0L) colId else app.repository.ensureDefaultCollection().id
                            app.repository.saveSharedLink(
                                rawUrlOrText = parsed.originalUrl,
                                collectionId = targetId,
                                customTitle = title,
                                downloadOffline = downloadOffline
                            )
                            val msg = when {
                                downloadOffline && parsed.isYouTube ->
                                    "در «$colName» ذخیره شد — دانلود با کیفیت ${ytQuality.downloadingLabelFa} شروع شد"
                                downloadOffline ->
                                    "در «$colName» ذخیره و دانلود آفلاین شروع شد"
                                else ->
                                    "در «$colName» ذخیره شد"
                            }
                            Toast.makeText(this@ShareReceiverActivity, msg, Toast.LENGTH_SHORT).show()
                            finish()
                        }
                    },
                    onDismiss = { finish() }
                )
            }
        }
    }

    private fun extractSharedPayload(intent: Intent?): String? {
        if (intent == null) return null
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
        return listOfNotNull(text, subject).joinToString(" ").takeIf { it.isNotBlank() }
    }

    private fun isOnWifi(context: Context): Boolean {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ShareCollectionSheet(
    canonicalUrl: String,
    sourceHeaderLabel: String,
    postTypeBadgeEn: String,
    isYouTube: Boolean,
    youtubeQuality: YouTubeQuality,
    summaries: List<CollectionSummary>,
    defaultCollectionId: Long,
    defaultOfflineDownload: Boolean,
    onCreateCollection: suspend (String, String) -> Long,
    onConfirmSave: (collectionId: Long, collectionName: String, title: String, downloadOffline: Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val isDark = LocalKhsSemantics.current.isDark

    var selectedCollectionId by remember { mutableLongStateOf(0L) }
    var downloadOffline by remember { mutableStateOf(defaultOfflineDownload) }
    var offlineTouched by remember { mutableStateOf(false) }
    var customTitle by remember { mutableStateOf("") }
    var showNewCollectionForm by remember { mutableStateOf(false) }
    var newCollectionName by remember { mutableStateOf("") }
    var newCollectionColor by remember { mutableStateOf(CollectionColor.MINT) }
    var isSaving by remember { mutableStateOf(false) }

    LaunchedEffect(defaultOfflineDownload) {
        if (!offlineTouched) downloadOffline = defaultOfflineDownload
    }

    LaunchedEffect(summaries, defaultCollectionId) {
        if (selectedCollectionId == 0L && summaries.isNotEmpty()) {
            selectedCollectionId = summaries.firstOrNull { it.collection.id == defaultCollectionId }?.collection?.id
                ?: summaries.first().collection.id
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss
            ),
        contentAlignment = Alignment.BottomCenter
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {}
                ),
            shape = RoundedCornerShape(topStart = 36.dp, topEnd = 36.dp),
            color = MaterialTheme.colorScheme.background,
            contentColor = MaterialTheme.colorScheme.onBackground,
            tonalElevation = 0.dp
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 20.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                // Drag Handle
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterHorizontally)
                        .size(width = 44.dp, height = 5.dp)
                        .clip(Khs.RadiusPill)
                        .background(MaterialTheme.colorScheme.outlineVariant)
                )

                // Header
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        KhsBrandMark(text = "khs.")
                        Column {
                            Text(
                                text = "ذخیره در کالکشن",
                                style = MaterialTheme.typography.titleLarge
                            )
                            Text(
                                text = "کالکشن مورد نظر را انتخاب یا ایجاد کن",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                    IconButton(onClick = onDismiss) {
                        Icon(Icons.Rounded.Close, contentDescription = "بستن")
                    }
                }

                // Detected Instagram URL preview pill card
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = Khs.Ink,
                    contentColor = Khs.White,
                    borderColor = null,
                    shape = Khs.RadiusField
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        KhsBadge(
                            text = postTypeBadgeEn,
                            containerColor = Khs.Lime,
                            contentColor = Khs.Ink,
                            useLatinFont = true
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = sourceHeaderLabel,
                                style = MaterialTheme.typography.labelLarge,
                                color = Khs.White
                            )
                            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                                Text(
                                    text = canonicalUrl.removePrefix("https://").removePrefix("www."),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    style = TextStyle(
                                        fontFamily = InterFont,
                                        fontSize = 12.sp,
                                        color = Color(0xFFBAC0B5)
                                    )
                                )
                            }
                        }
                    }
                }

                // Collection Picker Section
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "انتخاب کالکشن",
                        style = MaterialTheme.typography.titleMedium
                    )
                    Surface(
                        onClick = { showNewCollectionForm = !showNewCollectionForm },
                        shape = Khs.RadiusPill,
                        color = if (showNewCollectionForm) Khs.Ink else MaterialTheme.colorScheme.surfaceVariant,
                        contentColor = if (showNewCollectionForm) Khs.Lime else MaterialTheme.colorScheme.onSurface
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                imageVector = if (showNewCollectionForm) Icons.Rounded.Close else Icons.Rounded.Add,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = if (showNewCollectionForm) "بستن" else "کالکشن جدید",
                                style = MaterialTheme.typography.labelMedium
                            )
                        }
                    }
                }

                // Inline Create New Collection form
                AnimatedVisibility(visible = showNewCollectionForm) {
                    KhsCard(
                        modifier = Modifier.fillMaxWidth(),
                        containerColor = MaterialTheme.colorScheme.surface,
                        shape = Khs.RadiusCard
                    ) {
                        Column(
                            modifier = Modifier.padding(16.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            KhsTextField(
                                value = newCollectionName,
                                onValueChange = { newCollectionName = it },
                                label = "نام کالکشن جدید",
                                placeholder = "مثلاً: آموزش، آشپزی، طراحی..."
                            )
                            Text(
                                text = "رنگ فولدر",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            CollectionColorPicker(
                                selected = newCollectionColor,
                                onSelect = { newCollectionColor = it }
                            )
                            KhsDarkButton(
                                onClick = {
                                    val trimmed = newCollectionName.trim()
                                    if (trimmed.isNotEmpty()) {
                                        scope.launch {
                                            val newId = onCreateCollection(trimmed, newCollectionColor.key)
                                            selectedCollectionId = newId
                                            newCollectionName = ""
                                            showNewCollectionForm = false
                                        }
                                    }
                                },
                                enabled = newCollectionName.isNotBlank(),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("ساخت و انتخاب کالکشن")
                            }
                        }
                    }
                }

                // Existing collections chips
                FlowRow(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    summaries.forEach { summary ->
                        val col = summary.collection
                        val selected = col.id == selectedCollectionId
                        val preset = CollectionColor.fromKey(col.colorKey)
                        val bg = if (selected) Khs.Lime else preset.containerColor(isDark)
                        val fg = if (selected) Khs.Ink else preset.contentColor(isDark)
                        Surface(
                            onClick = { selectedCollectionId = col.id },
                            shape = Khs.RadiusPill,
                            color = bg,
                            contentColor = fg,
                            border = if (selected) {
                                BorderStroke(2.dp, Khs.Ink)
                            } else {
                                BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f))
                            }
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(
                                    imageVector = if (selected) Icons.Rounded.Check else Icons.Rounded.Folder,
                                    contentDescription = null,
                                    modifier = Modifier.size(17.dp)
                                )
                                Text(
                                    text = col.name,
                                    style = MaterialTheme.typography.labelLarge,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Box(
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(fg.copy(alpha = 0.14f))
                                        .padding(horizontal = 7.dp, vertical = 1.dp)
                                ) {
                                    Text(
                                        text = summary.itemCount.toString(),
                                        style = TextStyle(
                                            fontFamily = InterFont,
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = fg
                                        )
                                    )
                                }
                            }
                        }
                    }
                }

                // Optional short note / title
                KhsTextField(
                    value = customTitle,
                    onValueChange = { customTitle = it },
                    label = "عنوان یا یادداشت (اختیاری)",
                    placeholder = "اگر خالی باشد عنوان از پست خوانده می‌شود"
                )

                // Offline Video Download Toggle Card
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = if (downloadOffline) {
                        if (isDark) Color(0xFF1E3A28) else Khs.Mint
                    } else {
                        MaterialTheme.colorScheme.surface
                    },
                    contentColor = if (downloadOffline) {
                        if (isDark) Khs.Mint else Khs.MintInk
                    } else {
                        MaterialTheme.colorScheme.onSurface
                    },
                    borderColor = if (downloadOffline) null else MaterialTheme.colorScheme.outlineVariant,
                    shape = Khs.RadiusField,
                    onClick = {
                        offlineTouched = true
                        downloadOffline = !downloadOffline
                    }
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Row(
                            modifier = Modifier.weight(1f),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.DownloadForOffline,
                                contentDescription = null,
                                modifier = Modifier.size(26.dp)
                            )
                            Column {
                                Text(
                                    text = "دانلود ویدیو و ذخیره آفلاین",
                                    style = MaterialTheme.typography.titleSmall
                                )
                                Text(
                                    text = if (isYouTube) {
                                        "دانلود با کیفیت ${youtubeQuality.downloadingLabelFa} (قابل تغییر از تنظیمات)"
                                    } else {
                                        "درون اپلیکیشن بدون اینترنت قابل تماشا باشد"
                                    },
                                    style = MaterialTheme.typography.bodySmall,
                                    color = if (downloadOffline) {
                                        (if (isDark) Khs.Mint else Khs.MintInk).copy(alpha = 0.85f)
                                    } else {
                                        MaterialTheme.colorScheme.onSurfaceVariant
                                    }
                                )
                            }
                        }
                        Spacer(Modifier.width(8.dp))
                        Switch(
                            checked = downloadOffline,
                            onCheckedChange = {
                                offlineTouched = true
                                downloadOffline = it
                            },
                            colors = SwitchDefaults.colors(
                                checkedThumbColor = Khs.Ink,
                                checkedTrackColor = Khs.Lime,
                                uncheckedThumbColor = MaterialTheme.colorScheme.outline,
                                uncheckedTrackColor = MaterialTheme.colorScheme.surfaceVariant
                            )
                        )
                    }
                }

                // Primary KHS Lime Save CTA
                val chosenName = summaries.firstOrNull { it.collection.id == selectedCollectionId }
                    ?.collection?.name ?: "ذخیره‌های عمومی"
                KhsPrimaryButton(
                    onClick = {
                        if (!isSaving) {
                            isSaving = true
                            onConfirmSave(selectedCollectionId, chosenName, customTitle, downloadOffline)
                        }
                    },
                    enabled = !isSaving,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Icon(
                        imageVector = if (downloadOffline) Icons.Rounded.DownloadForOffline else Icons.Rounded.BookmarkAdd,
                        contentDescription = null,
                        modifier = Modifier.size(20.dp)
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        text = if (downloadOffline) "ذخیره و دانلود آفلاین" else "ذخیره در کالکشن",
                        style = MaterialTheme.typography.labelLarge
                    )
                }

                Spacer(Modifier.height(4.dp))
            }
        }
    }
}
