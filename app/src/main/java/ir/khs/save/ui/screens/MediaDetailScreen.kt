package ir.khs.save.ui.screens

import android.content.Intent
import android.net.Uri
import android.view.ViewGroup
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.DriveFileMove
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.AttachFile
import androidx.compose.material.icons.rounded.Collections
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.DownloadForOffline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.OfflinePin
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.SaveAlt
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.Videocam
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import coil.compose.AsyncImage
import ir.khs.save.data.CollectionEntity
import ir.khs.save.data.DownloadStatus
import ir.khs.save.data.MediaSlide
import ir.khs.save.data.PostType
import ir.khs.save.data.SavedItemEntity
import ir.khs.save.data.YouTubeQuality
import ir.khs.save.ui.components.KhsBadge
import ir.khs.save.ui.components.KhsCard
import ir.khs.save.ui.components.KhsDarkButton
import ir.khs.save.ui.components.KhsOutlineButton
import ir.khs.save.ui.components.KhsPrimaryButton
import ir.khs.save.ui.components.KhsTextField
import ir.khs.save.ui.components.formatBytes
import ir.khs.save.ui.theme.InterFont
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.LocalKhsSemantics
import java.io.File

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MediaDetailScreen(
    item: SavedItemEntity?,
    collections: List<CollectionEntity>,
    loopVideos: Boolean,
    youtubeQuality: YouTubeQuality,
    onBack: () -> Unit,
    onStartDownload: (Long, String?) -> Unit,
    onDownloadSlide: (Long, Int) -> Unit,
    onRefreshMetadata: (Long) -> Unit,
    onTogglePin: (SavedItemEntity) -> Unit,
    onMoveToCollection: (Long, Long) -> Unit,
    onUpdateTitle: (SavedItemEntity, String) -> Unit,
    onAttachLocalMedia: (Long, Uri) -> Unit,
    onExportToGallery: (SavedItemEntity) -> Unit,
    onExportSlideToGallery: (SavedItemEntity, MediaSlide) -> Unit,
    onDeleteOfflineOnly: (SavedItemEntity) -> Unit,
    onDeleteCompletely: (SavedItemEntity) -> Unit
) {
    val context = LocalContext.current
    val semantics = LocalKhsSemantics.current

    var showMoveDialog by remember { mutableStateOf(false) }
    var showEditTitleDialog by remember { mutableStateOf(false) }
    var showDirectUrlDialog by remember { mutableStateOf(false) }
    var showDeleteConfirm by remember { mutableStateOf(false) }

    val localFilePicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetContent()
    ) { uri ->
        if (uri != null && item != null) {
            onAttachLocalMedia(item.id, uri)
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background
                ),
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "بازگشت")
                    }
                },
                title = {
                    Text(
                        text = item?.typeEnum?.labelFa ?: "جزئیات ذخیره",
                        style = MaterialTheme.typography.titleLarge
                    )
                },
                actions = {
                    if (item != null) {
                        IconButton(onClick = { onTogglePin(item) }) {
                            Icon(
                                imageVector = Icons.Rounded.PushPin,
                                contentDescription = if (item.isPinned) "برداشتن از پین" else "پین بالای کالکشن‌ها",
                                tint = if (item.isPinned) semantics.focus else MaterialTheme.colorScheme.onSurface
                            )
                        }
                        IconButton(onClick = { showEditTitleDialog = true }) {
                            Icon(Icons.Rounded.Edit, contentDescription = "ویرایش عنوان")
                        }
                        IconButton(onClick = {
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, item.canonicalUrl)
                            }
                            context.startActivity(Intent.createChooser(shareIntent, "اشتراک‌گذاری لینک"))
                        }) {
                            Icon(Icons.Rounded.Share, contentDescription = "اشتراک‌گذاری")
                        }
                    }
                }
            )
        }
    ) { innerPadding ->
        if (item == null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(innerPadding),
                contentAlignment = Alignment.Center
            ) {
                Text("این مورد دیگر موجود نیست")
            }
            return@Scaffold
        }

        val currentCollection = collections.firstOrNull { it.id == item.collectionId }
        val localFile = item.localMediaPath?.let { File(it) }?.takeIf { it.exists() }
        val slides = remember(item.mediaSlidesJson) { item.slides }
        val isMultiSlide = slides.size > 1

        // Auto-fetch slides & cover photo if this item was saved/imported without them yet
        LaunchedEffect(item.id) {
            val needsFetch = slides.isEmpty() &&
                item.localMediaPath.isNullOrBlank() &&
                item.statusEnum != DownloadStatus.DOWNLOADING &&
                item.statusEnum != DownloadStatus.QUEUED
            if (needsFetch) {
                onRefreshMetadata(item.id)
            }
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // Media Player / Carousel / Preview Stage
            if (isMultiSlide) {
                val pagerState = rememberPagerState(pageCount = { slides.size })
                val currentSlide = slides[pagerState.currentPage.coerceIn(0, slides.lastIndex)]
                val downloadedCount = slides.count { it.isDownloaded }
                val allDownloaded = downloadedCount == slides.size
                val isBusy = item.statusEnum == DownloadStatus.DOWNLOADING || item.statusEnum == DownloadStatus.QUEUED

                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = Khs.Ink,
                    contentColor = Khs.White,
                    borderColor = null
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .aspectRatio(0.92f)
                            .background(Khs.Ink)
                    ) {
                        HorizontalPager(
                            state = pagerState,
                            modifier = Modifier.fillMaxSize()
                        ) { page ->
                            val slide = slides[page]
                            val slideLocal = slide.localPath?.let { File(it) }?.takeIf { it.exists() }
                            Box(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .background(Khs.Ink),
                                contentAlignment = Alignment.Center
                            ) {
                                if (slide.isVideo && slideLocal != null && pagerState.currentPage == page) {
                                    OfflineVideoPlayerBox(
                                        file = slideLocal,
                                        loop = loopVideos,
                                        modifier = Modifier.fillMaxSize()
                                    )
                                } else {
                                    val preview = slide.previewModel ?: slide.remoteUrl.takeIf { it.isNotBlank() }
                                    if (preview != null) {
                                        AsyncImage(
                                            model = toCoilModel(preview),
                                            contentDescription = "اسلاید ${page + 1}",
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier.fillMaxSize()
                                        )
                                    } else {
                                        Icon(
                                            imageVector = Icons.Rounded.Collections,
                                            contentDescription = null,
                                            tint = Color.White.copy(alpha = 0.45f),
                                            modifier = Modifier.size(48.dp)
                                        )
                                    }
                                    if (slide.isVideo && slideLocal == null) {
                                        Box(
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(Khs.Ink.copy(alpha = 0.72f))
                                                .padding(horizontal = 14.dp, vertical = 8.dp)
                                        ) {
                                            Row(
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                                            ) {
                                                Icon(
                                                    imageVector = Icons.Rounded.Videocam,
                                                    contentDescription = null,
                                                    tint = Khs.Lime,
                                                    modifier = Modifier.size(18.dp)
                                                )
                                                Text(
                                                    text = "اسلاید ویدیویی — برای پخش دانلود کن",
                                                    style = MaterialTheme.typography.labelMedium,
                                                    color = Khs.White
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Instagram-style 1/10 slide counter pill (top-start)
                        KhsBadge(
                            text = "${pagerState.currentPage + 1} / ${slides.size}",
                            modifier = Modifier
                                .align(Alignment.TopStart)
                                .padding(12.dp),
                            containerColor = Khs.Ink.copy(alpha = 0.80f),
                            contentColor = Khs.White,
                            useLatinFont = true
                        )

                        // Per-slide offline badge (top-end)
                        KhsBadge(
                            text = if (currentSlide.isDownloaded) "آفلاین ✓" else "آنلاین",
                            modifier = Modifier
                                .align(Alignment.TopEnd)
                                .padding(12.dp),
                            containerColor = if (currentSlide.isDownloaded) Khs.Mint else Khs.Ink.copy(alpha = 0.72f),
                            contentColor = if (currentSlide.isDownloaded) Khs.MintInk else Color(0xFFCED3C9)
                        )
                    }

                    // Instagram-style pagination dots
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 10.dp, bottom = 4.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        slides.forEachIndexed { idx, s ->
                            val isActive = idx == pagerState.currentPage
                            Box(
                                modifier = Modifier
                                    .padding(horizontal = 3.dp)
                                    .size(if (isActive) 8.dp else 6.dp)
                                    .clip(CircleShape)
                                    .background(
                                        when {
                                            isActive -> Khs.Lime
                                            s.isDownloaded -> Khs.Mint.copy(alpha = 0.85f)
                                            else -> Color.White.copy(alpha = 0.30f)
                                        }
                                    )
                            )
                        }
                    }

                    // Carousel download control bar (Download All OR Download This Slide)
                    Column(
                        modifier = Modifier.padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = "پست اسلایدی (${slides.size} اسلاید • $downloadedCount آفلاین)",
                                    style = MaterialTheme.typography.titleSmall,
                                    color = Khs.White
                                )
                                Text(
                                    text = "می‌توانید همه اسلایدها را یک‌جا یا هر اسلاید را جداگانه دانلود کنید.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = Color(0xFFBAC0B5)
                                )
                            }
                            if (item.fileSizeBytes > 0L) {
                                KhsBadge(
                                    text = formatBytes(item.fileSizeBytes),
                                    containerColor = Color(0xFF2B2E28),
                                    contentColor = Khs.Lime,
                                    useLatinFont = true
                                )
                            }
                        }

                        if (isBusy) {
                            Text(
                                text = "در حال دانلود اسلایدها (${item.downloadProgress}%)...",
                                style = MaterialTheme.typography.labelLarge,
                                color = Khs.Lime
                            )
                            LinearProgressIndicator(
                                progress = { (item.downloadProgress / 100f).coerceIn(0.05f, 1f) },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(7.dp)
                                    .clip(Khs.RadiusPill),
                                color = Khs.Lime,
                                trackColor = Color.White.copy(alpha = 0.2f)
                            )
                        }

                        if (item.statusEnum == DownloadStatus.FAILED && !item.downloadError.isNullOrBlank()) {
                            Text(
                                text = item.downloadError,
                                style = MaterialTheme.typography.bodySmall,
                                color = Color(0xFFFFB4A9)
                            )
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            if (!allDownloaded) {
                                KhsPrimaryButton(
                                    onClick = { onStartDownload(item.id, null) },
                                    enabled = !isBusy,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Icon(Icons.Rounded.DownloadForOffline, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text(
                                        text = if (downloadedCount > 0) "دانلود بقیه (${slides.size - downloadedCount})" else "دانلود همه ${slides.size} اسلاید",
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            } else {
                                KhsPrimaryButton(
                                    onClick = { onExportToGallery(item) },
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Icon(Icons.Rounded.SaveAlt, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("ذخیره همه در گالری", maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                            }

                            if (!currentSlide.isDownloaded) {
                                Surface(
                                    onClick = { if (!isBusy) onDownloadSlide(item.id, currentSlide.index) },
                                    shape = Khs.RadiusPill,
                                    color = Color(0xFF2B2E28),
                                    contentColor = Khs.Lime
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 13.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                                        Text(
                                            text = "دانلود اسلاید ${pagerState.currentPage + 1}",
                                            style = MaterialTheme.typography.labelLarge
                                        )
                                    }
                                }
                            } else {
                                Surface(
                                    onClick = { onExportSlideToGallery(item, currentSlide) },
                                    shape = Khs.RadiusPill,
                                    color = Khs.Mint,
                                    contentColor = Khs.MintInk
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 13.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        Icon(Icons.Rounded.SaveAlt, contentDescription = null, modifier = Modifier.size(18.dp))
                                        Text(
                                            text = "گالری #${pagerState.currentPage + 1}",
                                            style = MaterialTheme.typography.labelLarge
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            } else if (item.isOfflineReady && localFile != null) {
                if (item.isVideo) {
                    val isWidescreen = item.typeEnum == PostType.YOUTUBE
                    OfflineVideoPlayerBox(
                        file = localFile,
                        loop = loopVideos && !isWidescreen,
                        modifier = Modifier
                            .fillMaxWidth()
                            .aspectRatio(if (isWidescreen) 16f / 9f else 0.78f)
                            .clip(Khs.RadiusCard)
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .aspectRatio(0.92f)
                            .clip(Khs.RadiusCard)
                            .background(Khs.Ink),
                        contentAlignment = Alignment.Center
                    ) {
                        AsyncImage(
                            model = localFile,
                            contentDescription = item.displayTitle,
                            contentScale = ContentScale.Fit,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                }

                // Offline Ready status strip
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = if (semantics.isDark) Color(0xFF1E3A28) else Khs.Mint,
                    contentColor = if (semantics.isDark) Khs.Mint else Khs.MintInk,
                    borderColor = null,
                    shape = Khs.RadiusField
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(Icons.Rounded.OfflinePin, contentDescription = null)
                            Column {
                                Text("ذخیره شده برای مشاهده آفلاین", style = MaterialTheme.typography.titleSmall)
                                Text(
                                    text = formatBytes(item.fileSizeBytes),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                        }
                        Surface(
                            onClick = { onExportToGallery(item) },
                            shape = Khs.RadiusPill,
                            color = Khs.Ink,
                            contentColor = Khs.Lime
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Icon(Icons.Rounded.SaveAlt, contentDescription = null, modifier = Modifier.size(16.dp))
                                Text("ذخیره در گالری", style = MaterialTheme.typography.labelMedium)
                            }
                        }
                    }
                }
            } else {
                // Online preview card + download control
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = Khs.Ink,
                    contentColor = Khs.White,
                    borderColor = null
                ) {
                    val thumb = item.localThumbnailPath
                        ?: slides.firstOrNull()?.previewModel
                        ?: item.remoteThumbnailUrl
                        ?: item.remoteMediaUrl?.takeIf { !item.isVideo }
                    if (thumb != null) {
                        AsyncImage(
                            model = toCoilModel(thumb),
                            contentDescription = item.displayTitle,
                            contentScale = if (!item.isVideo) ContentScale.Fit else ContentScale.Crop,
                            modifier = Modifier
                                .fillMaxWidth()
                                .aspectRatio(0.95f)
                                .background(Khs.Ink)
                        )
                    }
                    Column(
                        modifier = Modifier.padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        when (item.statusEnum) {
                            DownloadStatus.QUEUED, DownloadStatus.DOWNLOADING -> {
                                val ytSuffix = if (item.typeEnum.isYouTube) {
                                    " با کیفیت ${youtubeQuality.downloadingLabelFa}"
                                } else ""
                                Text(
                                    text = if (item.statusEnum == DownloadStatus.QUEUED) "در صف دانلود آفلاین$ytSuffix..."
                                    else "در حال دانلود ویدیو$ytSuffix (${item.downloadProgress}%)...",
                                    style = MaterialTheme.typography.titleSmall,
                                    color = Khs.Lime
                                )
                                LinearProgressIndicator(
                                    progress = { (item.downloadProgress / 100f).coerceIn(0.05f, 1f) },
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(8.dp)
                                        .clip(Khs.RadiusPill),
                                    color = Khs.Lime,
                                    trackColor = Color.White.copy(alpha = 0.2f)
                                )
                            }

                            DownloadStatus.FAILED -> {
                                Row(
                                    verticalAlignment = Alignment.Top,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(
                                        Icons.Rounded.ErrorOutline,
                                        contentDescription = null,
                                        tint = Color(0xFFFFB4A9)
                                    )
                                    Text(
                                        text = item.downloadError ?: "دانلود خودکار موفق نبود.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = Color(0xFFFFDAD4)
                                    )
                                }
                                KhsPrimaryButton(
                                    onClick = { onStartDownload(item.id, null) },
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Icon(Icons.Rounded.Refresh, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("تلاش مجدد برای دانلود")
                                }
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Surface(
                                        onClick = { showDirectUrlDialog = true },
                                        modifier = Modifier.weight(1f),
                                        shape = Khs.RadiusPill,
                                        color = Color(0xFF2B2E28),
                                        contentColor = Khs.White
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 10.dp),
                                            horizontalArrangement = Arrangement.Center,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Icon(Icons.Rounded.Link, contentDescription = null, modifier = Modifier.size(16.dp))
                                            Spacer(Modifier.width(4.dp))
                                            Text("لینک مستقیم", style = MaterialTheme.typography.labelMedium)
                                        }
                                    }
                                    Surface(
                                        onClick = { localFilePicker.launch("video/*") },
                                        modifier = Modifier.weight(1f),
                                        shape = Khs.RadiusPill,
                                        color = Color(0xFF2B2E28),
                                        contentColor = Khs.White
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 10.dp),
                                            horizontalArrangement = Arrangement.Center,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Icon(Icons.Rounded.AttachFile, contentDescription = null, modifier = Modifier.size(16.dp))
                                            Spacer(Modifier.width(4.dp))
                                            Text("پیوست از گالری", style = MaterialTheme.typography.labelMedium)
                                        }
                                    }
                                }
                            }

                            else -> {
                                Text(
                                    text = "این پست هنوز دانلود نشده است",
                                    style = MaterialTheme.typography.titleMedium,
                                    color = Khs.White
                                )
                                Text(
                                    text = if (item.typeEnum.isYouTube) {
                                        "کیفیت دانلود یوتیوب: ${youtubeQuality.downloadingLabelFa} (قابل تغییر از تنظیمات)"
                                    } else {
                                        "برای تماشای آفلاین داخل اپلیکیشن، دکمه زیر را بزن."
                                    },
                                    style = MaterialTheme.typography.bodySmall,
                                    color = Color(0xFFBAC0B5)
                                )
                                KhsPrimaryButton(
                                    onClick = { onStartDownload(item.id, null) },
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Icon(Icons.Rounded.DownloadForOffline, contentDescription = null, modifier = Modifier.size(20.dp))
                                    Spacer(Modifier.width(8.dp))
                                    Text("دانلود برای تماشای آفلاین")
                                }
                            }
                        }
                    }
                }
            }

            // Metadata Card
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
                        Surface(
                            onClick = { showMoveDialog = true },
                            shape = Khs.RadiusPill,
                            color = Khs.Lime,
                            contentColor = Khs.Ink
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Icon(Icons.Rounded.Folder, contentDescription = null, modifier = Modifier.size(15.dp))
                                Text(
                                    text = currentCollection?.name ?: "بدون کالکشن",
                                    style = MaterialTheme.typography.labelMedium
                                )
                            }
                        }
                        KhsBadge(
                            text = item.typeEnum.badgeEn,
                            useLatinFont = true
                        )
                    }

                    Text(
                        text = item.displayTitle,
                        style = MaterialTheme.typography.titleLarge
                    )

                    if (item.authorUsername.isNotBlank()) {
                        Text(
                            text = if (item.typeEnum.isYouTube) "کانال: ${item.authorUsername}" else "پیج: @${item.authorUsername}",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }

                    if (item.caption.isNotBlank() && item.caption != item.displayTitle) {
                        Text(
                            text = item.caption,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }

                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                        Text(
                            text = item.canonicalUrl,
                            style = TextStyle(
                                fontFamily = InterFont,
                                fontSize = 12.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            ),
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }

            // Action Buttons
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                KhsDarkButton(
                    onClick = {
                        runCatching {
                            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(item.canonicalUrl)))
                        }
                    },
                    modifier = Modifier.weight(1f)
                ) {
                    Icon(Icons.AutoMirrored.Rounded.OpenInNew, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(
                        text = when {
                            item.typeEnum.isYouTube -> "باز کردن در یوتیوب"
                            item.typeEnum.isTwitter -> "باز کردن در X (توییتر)"
                            item.canonicalUrl.contains("instagram", true) -> "باز کردن در اینستاگرام"
                            else -> "باز کردن لینک اصلی"
                        },
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                KhsOutlineButton(
                    onClick = { showMoveDialog = true }
                ) {
                    Icon(Icons.AutoMirrored.Rounded.DriveFileMove, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("انتقال")
                }
            }

            // Danger / cleanup actions
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (item.isOfflineReady) {
                    KhsOutlineButton(
                        onClick = { onDeleteOfflineOnly(item) },
                        modifier = Modifier.weight(1f)
                    ) {
                        Icon(Icons.Rounded.DeleteOutline, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("حذف فایل آفلاین")
                    }
                }
                KhsOutlineButton(
                    onClick = { showDeleteConfirm = true },
                    modifier = Modifier.weight(1f)
                ) {
                    Icon(
                        Icons.Rounded.Delete,
                        contentDescription = null,
                        tint = semantics.error,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("حذف کامل", color = semantics.error)
                }
            }

            Spacer(Modifier.height(24.dp))
        }
    }

    if (showMoveDialog && item != null) {
        AlertDialog(
            onDismissRequest = { showMoveDialog = false },
            shape = Khs.RadiusCard,
            title = { Text("انتقال به کالکشن دیگر") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    collections.forEach { col ->
                        val isCurrent = col.id == item.collectionId
                        Surface(
                            onClick = {
                                onMoveToCollection(item.id, col.id)
                                showMoveDialog = false
                            },
                            shape = Khs.RadiusField,
                            color = if (isCurrent) Khs.Lime else MaterialTheme.colorScheme.surfaceVariant,
                            contentColor = if (isCurrent) Khs.Ink else MaterialTheme.colorScheme.onSurface,
                            border = if (isCurrent) BorderStroke(1.5.dp, Khs.Ink) else null,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Icon(Icons.Rounded.Folder, contentDescription = null, modifier = Modifier.size(18.dp))
                                Text(col.name, style = MaterialTheme.typography.labelLarge)
                            }
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showMoveDialog = false }) { Text("بستن") }
            }
        )
    }

    if (showEditTitleDialog && item != null) {
        var newTitle by remember { mutableStateOf(item.title.ifBlank { item.displayTitle }) }
        AlertDialog(
            onDismissRequest = { showEditTitleDialog = false },
            shape = Khs.RadiusCard,
            title = { Text("ویرایش عنوان") },
            text = {
                KhsTextField(
                    value = newTitle,
                    onValueChange = { newTitle = it },
                    label = "عنوان دلخواه"
                )
            },
            confirmButton = {
                KhsPrimaryButton(onClick = {
                    onUpdateTitle(item, newTitle)
                    showEditTitleDialog = false
                }) { Text("ذخیره") }
            },
            dismissButton = {
                KhsOutlineButton(onClick = { showEditTitleDialog = false }) { Text("انصراف") }
            }
        )
    }

    if (showDirectUrlDialog && item != null) {
        var directUrl by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { showDirectUrlDialog = false },
            shape = Khs.RadiusCard,
            title = { Text("دانلود با لینک مستقیم فایل") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = "اگر لینک مستقیم فایل mp4 یا تصویر را داری اینجا وارد کن تا آفلاین ذخیره شود:",
                        style = MaterialTheme.typography.bodySmall
                    )
                    KhsTextField(
                        value = directUrl,
                        onValueChange = { directUrl = it },
                        placeholder = "https://.../video.mp4"
                    )
                }
            },
            confirmButton = {
                KhsPrimaryButton(
                    onClick = {
                        onStartDownload(item.id, directUrl.trim())
                        showDirectUrlDialog = false
                    },
                    enabled = directUrl.startsWith("http", ignoreCase = true)
                ) { Text("شروع دانلود") }
            },
            dismissButton = {
                KhsOutlineButton(onClick = { showDirectUrlDialog = false }) { Text("انصراف") }
            }
        )
    }

    if (showDeleteConfirm && item != null) {
        AlertDialog(
            onDismissRequest = { showDeleteConfirm = false },
            shape = Khs.RadiusCard,
            title = { Text("حذف این ذخیره؟") },
            text = { Text("این پست و فایل آفلاین آن (در صورت وجود) به‌طور کامل حذف می‌شود.") },
            confirmButton = {
                TextButton(onClick = {
                    showDeleteConfirm = false
                    onDeleteCompletely(item)
                    onBack()
                }) {
                    Text("حذف", color = semantics.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { showDeleteConfirm = false }) { Text("انصراف") }
            }
        )
    }
}

/** Embedded offline Media3 ExoPlayer playing directly from local storage without network. */
@Composable
private fun OfflineVideoPlayerBox(
    file: File,
    loop: Boolean,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current

    val exoPlayer = remember(file.absolutePath) {
        ExoPlayer.Builder(context).build().apply {
            setMediaItem(MediaItem.fromUri(Uri.fromFile(file)))
            repeatMode = if (loop) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
            prepare()
            playWhenReady = true
        }
    }

    DisposableEffect(lifecycleOwner, exoPlayer) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE) {
                exoPlayer.pause()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            exoPlayer.release()
        }
    }

    Box(
        modifier = modifier.background(Khs.Ink)
    ) {
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = true
                    layoutParams = ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                }
            },
            modifier = Modifier.fillMaxSize()
        )
    }
}
