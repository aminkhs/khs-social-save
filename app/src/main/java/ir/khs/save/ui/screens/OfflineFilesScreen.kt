package ir.khs.save.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Menu
import androidx.compose.material.icons.rounded.OfflinePin
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.SaveAlt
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import ir.khs.save.data.CollectionEntity
import ir.khs.save.data.DownloadStatus
import ir.khs.save.data.SavedItemEntity
import ir.khs.save.data.YouTubeQuality
import ir.khs.save.ui.components.KhsBadge
import ir.khs.save.ui.components.KhsCard
import ir.khs.save.ui.components.formatBytes
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.LocalKhsSemantics

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OfflineFilesScreen(
    items: List<SavedItemEntity>,
    collectionsById: Map<Long, CollectionEntity>,
    youtubeQuality: YouTubeQuality,
    onOpenItem: (Long) -> Unit,
    onRetryDownload: (Long) -> Unit,
    onExportToGallery: (SavedItemEntity) -> Unit,
    onDeleteOfflineFile: (SavedItemEntity) -> Unit,
    onClearAllOffline: () -> Unit
) {
    val completed = remember(items) { items.filter { it.isOfflineReady } }
    val inProgressOrFailed = remember(items) { items.filter { !it.isOfflineReady } }
    val totalBytes = remember(completed) { completed.sumOf { it.fileSizeBytes } }
    var showClearConfirm by remember { mutableStateOf(false) }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets.statusBars,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background
                ),
                title = {
                    Text("فایل‌های آفلاین", style = MaterialTheme.typography.titleLarge)
                },
                actions = {
                    if (completed.isNotEmpty()) {
                        IconButton(onClick = { showClearConfirm = true }) {
                            Icon(Icons.Rounded.DeleteOutline, contentDescription = "پاکسازی همه آفلاین‌ها")
                        }
                    }
                }
            )
        }
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Storage Summary Hero Card
            item {
                val isDark = LocalKhsSemantics.current.isDark
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = if (isDark) Color(0xFF1E3A28) else Khs.Mint,
                    contentColor = if (isDark) Khs.Mint else Khs.MintInk,
                    borderColor = null,
                    shape = RoundedCornerShape(32.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(20.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            KhsBadge(
                                text = "OFFLINE LIBRARY",
                                containerColor = Khs.Ink,
                                contentColor = Khs.Lime,
                                useLatinFont = true
                            )
                            Text(
                                text = "${completed.size} فایل آماده پخش",
                                style = MaterialTheme.typography.headlineSmall
                            )
                            Text(
                                text = "فضای مصرفی: ${formatBytes(totalBytes)}",
                                style = MaterialTheme.typography.bodyMedium
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(56.dp)
                                .clip(CircleShape)
                                .background(Khs.Ink),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.OfflinePin,
                                contentDescription = null,
                                tint = Khs.Lime,
                                modifier = Modifier.size(30.dp)
                            )
                        }
                    }
                }
            }

            if (inProgressOrFailed.isNotEmpty()) {
                item {
                    Text(
                        text = "در حال دانلود / نیازمند بررسی",
                        style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.padding(top = 6.dp)
                    )
                }
                items(inProgressOrFailed, key = { "active_${it.id}" }) { item ->
                    OfflineItemRow(
                        item = item,
                        collectionName = item.collectionId?.let { collectionsById[it]?.name },
                        youtubeQuality = youtubeQuality,
                        onOpen = { onOpenItem(item.id) },
                        onRetry = { onRetryDownload(item.id) },
                        onExport = { onExportToGallery(item) },
                        onDeleteOffline = { onDeleteOfflineFile(item) }
                    )
                }
            }

            if (completed.isNotEmpty()) {
                item {
                    Text(
                        text = "ویدیوها و فایل‌های ذخیره شده",
                        style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.padding(top = 6.dp)
                    )
                }
                items(completed, key = { "done_${it.id}" }) { item ->
                    OfflineItemRow(
                        item = item,
                        collectionName = item.collectionId?.let { collectionsById[it]?.name },
                        youtubeQuality = youtubeQuality,
                        onOpen = { onOpenItem(item.id) },
                        onRetry = { onRetryDownload(item.id) },
                        onExport = { onExportToGallery(item) },
                        onDeleteOffline = { onDeleteOfflineFile(item) }
                    )
                }
            }

            if (items.isEmpty()) {
                item {
                    KhsCard(modifier = Modifier.fillMaxWidth()) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(28.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.DownloadDone,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(44.dp)
                            )
                            Text(
                                text = "فایل آفلاینی دانلود نشده",
                                style = MaterialTheme.typography.titleMedium
                            )
                            Text(
                                text = "هنگام اشتراک‌گذاری از اینستاگرام یا داخل هر پست، گزینه «دانلود آفلاین» را بزن تا بدون اینترنت همین‌جا تماشا کنی.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            }
        }
    }

    if (showClearConfirm) {
        AlertDialog(
            onDismissRequest = { showClearConfirm = false },
            shape = Khs.RadiusCard,
            title = { Text("حذف همه فایل‌های آفلاین؟") },
            text = { Text("تمام ویدیوهای دانلود شده از حافظه پاک می‌شوند اما لینک‌های سیو شده داخل کالکشن‌ها باقی می‌مانند.") },
            confirmButton = {
                TextButton(
                    onClick = {
                        onClearAllOffline()
                        showClearConfirm = false
                    }
                ) {
                    Text("پاکسازی فایل‌ها", color = LocalKhsSemantics.current.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { showClearConfirm = false }) { Text("انصراف") }
            }
        )
    }
}

@Composable
private fun OfflineItemRow(
    item: SavedItemEntity,
    collectionName: String?,
    youtubeQuality: YouTubeQuality,
    onOpen: () -> Unit,
    onRetry: () -> Unit,
    onExport: () -> Unit,
    onDeleteOffline: () -> Unit
) {
    val semantics = LocalKhsSemantics.current
    val thumb = item.localThumbnailPath ?: item.remoteThumbnailUrl ?: item.localMediaPath

    KhsCard(
        modifier = Modifier.fillMaxWidth(),
        onClick = onOpen
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(84.dp)
                    .clip(Khs.RadiusField)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
                contentAlignment = Alignment.Center
            ) {
                if (thumb != null) {
                    AsyncImage(
                        model = toCoilModel(thumb),
                        contentDescription = item.displayTitle,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    Icon(Icons.Rounded.Videocam, contentDescription = null)
                }
                if (item.isOfflineReady && item.isVideo) {
                    Box(
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .background(Khs.Lime.copy(alpha = 0.92f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.PlayArrow,
                            contentDescription = "پخش",
                            tint = Khs.Ink,
                            modifier = Modifier.size(22.dp)
                        )
                    }
                }
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                Text(
                    text = item.displayTitle,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )

                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (!collectionName.isNullOrBlank()) {
                        KhsBadge(text = collectionName)
                    }
                    if (item.isOfflineReady && item.fileSizeBytes > 0L) {
                        Text(
                            text = formatBytes(item.fileSizeBytes),
                            style = MaterialTheme.typography.labelSmall,
                            color = semantics.success
                        )
                    }
                }

                when (item.statusEnum) {
                    DownloadStatus.QUEUED, DownloadStatus.DOWNLOADING -> {
                        val ytStatus = if (item.typeEnum.isYouTube) {
                            "در حال دانلود با کیفیت ${youtubeQuality.downloadingLabelFa} (${item.downloadProgress}%)"
                        } else {
                            "در حال دانلود (${item.downloadProgress}%)"
                        }
                        Text(
                            text = ytStatus,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        LinearProgressIndicator(
                            progress = { (item.downloadProgress / 100f).coerceIn(0.05f, 1f) },
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(6.dp)
                                .clip(Khs.RadiusPill),
                            color = Khs.Lime,
                            trackColor = MaterialTheme.colorScheme.surfaceVariant
                        )
                    }
                    DownloadStatus.FAILED -> {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                Icons.Rounded.ErrorOutline,
                                contentDescription = null,
                                tint = semantics.error,
                                modifier = Modifier.size(14.dp)
                            )
                            Text(
                                text = item.downloadError ?: "خطا در دانلود",
                                style = MaterialTheme.typography.bodySmall,
                                color = semantics.error,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                    else -> {}
                }
            }

            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                if (item.isOfflineReady) {
                    IconButton(onClick = onExport) {
                        Icon(Icons.Rounded.SaveAlt, contentDescription = "ذخیره در گالری")
                    }
                    IconButton(onClick = onDeleteOffline) {
                        Icon(
                            Icons.Rounded.DeleteOutline,
                            contentDescription = "حذف فایل آفلاین",
                            tint = semantics.error
                        )
                    }
                } else if (item.statusEnum == DownloadStatus.FAILED) {
                    IconButton(onClick = onRetry) {
                        Icon(Icons.Rounded.Refresh, contentDescription = "تلاش مجدد")
                    }
                }
            }
        }
    }
}
