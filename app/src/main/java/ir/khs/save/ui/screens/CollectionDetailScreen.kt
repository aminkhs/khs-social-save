package ir.khs.save.ui.screens

import android.content.Intent
import android.net.Uri
import android.view.ViewGroup
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.BookmarkBorder
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Fullscreen
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material.icons.rounded.Videocam
import androidx.compose.material.icons.rounded.ViewAgenda
import androidx.compose.material.icons.rounded.VolumeOff
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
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
import ir.khs.save.data.CollectionSummary
import ir.khs.save.data.DownloadStatus
import ir.khs.save.data.PostType
import ir.khs.save.data.SavedItemEntity
import ir.khs.save.ui.components.KhsBadge
import ir.khs.save.ui.components.KhsCard
import ir.khs.save.ui.components.KhsPrimaryButton
import ir.khs.save.ui.components.formatBytes
import ir.khs.save.ui.theme.CollectionColor
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.LocalKhsSemantics
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

private enum class ItemFilter(val labelFa: String) {
    ALL("همه"),
    OFFLINE("آفلاین"),
    ONLINE("فقط لینک")
}

private enum class CollectionViewMode { GRID, TIMELINE }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CollectionDetailScreen(
    collection: CollectionEntity?,
    isAllSavesView: Boolean,
    startInTimeline: Boolean = false,
    items: List<SavedItemEntity>,
    allSummaries: List<CollectionSummary>,
    loopVideos: Boolean = true,
    onBack: () -> Unit,
    onOpenItem: (Long) -> Unit,
    onStartDownload: (Long) -> Unit,
    onTogglePin: (SavedItemEntity) -> Unit,
    onUpdateCollection: (CollectionEntity, String, String) -> Unit,
    onQuickAddLink: (url: String, collectionId: Long, title: String, downloadOffline: Boolean) -> Unit
) {
    var filter by remember { mutableStateOf(ItemFilter.ALL) }
    var viewMode by remember {
        mutableStateOf(if (startInTimeline) CollectionViewMode.TIMELINE else CollectionViewMode.GRID)
    }
    var newestFirst by remember { mutableStateOf(true) }
    var showEditDialog by remember { mutableStateOf(false) }
    var showAddDialog by remember { mutableStateOf(false) }

    val collectionNamesById = remember(allSummaries) {
        allSummaries.associate { it.collection.id to it.collection.name }
    }

    val filteredItems = remember(items, filter, newestFirst) {
        val base = when (filter) {
            ItemFilter.ALL -> items
            ItemFilter.OFFLINE -> items.filter { it.isOfflineReady }
            ItemFilter.ONLINE -> items.filter { !it.isOfflineReady }
        }
        if (newestFirst) base.sortedByDescending { it.savedAt }
        else base.sortedBy { it.savedAt }
    }

    val title = if (isAllSavesView) "همه ذخیره‌ها" else (collection?.name ?: "کالکشن")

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
                    Column {
                        Text(
                            text = title,
                            style = MaterialTheme.typography.titleLarge,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "${items.size} مورد • ${items.count { it.isOfflineReady }} آفلاین",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                },
                actions = {
                    // Toggle Grid <-> Instagram-style Timeline Feed
                    Surface(
                        onClick = {
                            viewMode = if (viewMode == CollectionViewMode.GRID) {
                                CollectionViewMode.TIMELINE
                            } else {
                                CollectionViewMode.GRID
                            }
                        },
                        shape = Khs.RadiusPill,
                        color = if (viewMode == CollectionViewMode.TIMELINE) Khs.Lime else MaterialTheme.colorScheme.surfaceVariant,
                        contentColor = if (viewMode == CollectionViewMode.TIMELINE) Khs.Ink else MaterialTheme.colorScheme.onSurface
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                imageVector = if (viewMode == CollectionViewMode.TIMELINE) Icons.Rounded.GridView else Icons.Rounded.ViewAgenda,
                                contentDescription = "تغییر حالت نمایش",
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = if (viewMode == CollectionViewMode.TIMELINE) "شبکه‌ای" else "تایم‌لاین",
                                style = MaterialTheme.typography.labelMedium
                            )
                        }
                    }

                    if (!isAllSavesView && collection != null) {
                        IconButton(onClick = { showEditDialog = true }) {
                            Icon(Icons.Rounded.Edit, contentDescription = "ویرایش کالکشن")
                        }
                    }
                    IconButton(onClick = { showAddDialog = true }) {
                        Icon(Icons.Rounded.Add, contentDescription = "افزودن لینک")
                    }
                }
            )
        }
    ) { innerPadding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
        ) {
            // Shared Filter + Chronological Sort Bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    ItemFilter.entries.forEach { tab ->
                        val selected = filter == tab
                        FilterChip(
                            selected = selected,
                            onClick = { filter = tab },
                            label = { Text(tab.labelFa, style = MaterialTheme.typography.labelMedium) },
                            shape = Khs.RadiusPill,
                            colors = FilterChipDefaults.filterChipColors(
                                selectedContainerColor = Khs.Lime,
                                selectedLabelColor = Khs.Ink
                            )
                        )
                    }
                }

                Surface(
                    onClick = { newestFirst = !newestFirst },
                    shape = Khs.RadiusPill,
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    contentColor = MaterialTheme.colorScheme.onSurface
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(Icons.Rounded.SwapVert, contentDescription = null, modifier = Modifier.size(15.dp))
                        Text(
                            text = if (newestFirst) "جدیدترین" else "قدیمی‌ترین",
                            style = MaterialTheme.typography.labelSmall
                        )
                    }
                }
            }

            if (filteredItems.isEmpty()) {
                Box(modifier = Modifier.padding(16.dp)) {
                    EmptyCollectionCard(onAdd = { showAddDialog = true })
                }
            } else if (viewMode == CollectionViewMode.GRID) {
                LazyVerticalGrid(
                    columns = GridCells.Fixed(2),
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 32.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    items(filteredItems, key = { it.id }) { item ->
                        SavedMediaGridCard(
                            item = item,
                            onClick = { onOpenItem(item.id) },
                            onDownloadClick = { onStartDownload(item.id) },
                            onTogglePin = { onTogglePin(item) }
                        )
                    }
                }
            } else {
                // Instagram-style chronological Timeline Feed with inline offline video playback!
                TimelineFeedView(
                    items = filteredItems,
                    collectionNamesById = collectionNamesById,
                    showCollectionBadge = isAllSavesView,
                    loopVideos = loopVideos,
                    onOpenItem = onOpenItem,
                    onStartDownload = onStartDownload,
                    onTogglePin = onTogglePin
                )
            }
        }
    }

    if (showEditDialog && collection != null) {
        CollectionEditorDialog(
            title = "ویرایش کالکشن",
            initialName = collection.name,
            initialColor = CollectionColor.fromKey(collection.colorKey),
            confirmLabel = "ذخیره",
            onDismiss = { showEditDialog = false },
            onConfirm = { name, color ->
                onUpdateCollection(collection, name, color.key)
                showEditDialog = false
            }
        )
    }

    if (showAddDialog) {
        QuickAddLinkDialog(
            summaries = allSummaries,
            preselectedCollectionId = collection?.id ?: 0L,
            onDismiss = { showAddDialog = false },
            onConfirm = { url, colId, note, offline ->
                onQuickAddLink(url, colId, note, offline)
                showAddDialog = false
            }
        )
    }
}

@Composable
private fun EmptyCollectionCard(onAdd: () -> Unit) {
    KhsCard(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(28.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(58.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.BookmarkBorder,
                    contentDescription = null,
                    modifier = Modifier.size(30.dp)
                )
            }
            Text(
                text = "هنوز موردی اینجا ذخیره نشده",
                style = MaterialTheme.typography.titleMedium
            )
            Text(
                text = "از اینستاگرام یا یوتیوب روی Share بزن یا همین‌جا یک لینک اضافه کن.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            KhsPrimaryButton(onClick = onAdd) {
                Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("افزودن لینک")
            }
        }
    }
}

/**
 * Instagram-like vertical chronological feed with a single shared Media3 ExoPlayer
 * that seamlessly plays the centered offline video inline as the user scrolls!
 */
@Composable
private fun TimelineFeedView(
    items: List<SavedItemEntity>,
    collectionNamesById: Map<Long, String>,
    showCollectionBadge: Boolean,
    loopVideos: Boolean,
    onOpenItem: (Long) -> Unit,
    onStartDownload: (Long) -> Unit,
    onTogglePin: (SavedItemEntity) -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val listState = rememberLazyListState()

    var isMuted by remember { mutableStateOf(false) }
    var manuallyPausedId by remember { mutableStateOf<Long?>(null) }
    var currentlyLoadedPath by remember { mutableStateOf<String?>(null) }

    val sharedPlayer = remember {
        ExoPlayer.Builder(context).build().apply {
            repeatMode = if (loopVideos) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        }
    }

    DisposableEffect(lifecycleOwner, sharedPlayer) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE) {
                sharedPlayer.pause()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            sharedPlayer.release()
        }
    }

    // Determine which visible offline video item is closest to the viewport center
    val activeVideoItem by remember(items) {
        derivedStateOf {
            val layout = listState.layoutInfo
            val visible = layout.visibleItemsInfo
            if (visible.isEmpty()) return@derivedStateOf null
            val viewportCenter = (layout.viewportStartOffset + layout.viewportEndOffset) / 2

            visible
                .mapNotNull { info ->
                    val item = items.getOrNull(info.index) ?: return@mapNotNull null
                    val path = item.localMediaPath
                    if (!item.isOfflineReady || !item.isVideo || path.isNullOrBlank() || !File(path).exists()) {
                        return@mapNotNull null
                    }
                    val itemCenter = info.offset + info.size / 2
                    item to abs(itemCenter - viewportCenter)
                }
                .minByOrNull { it.second }
                ?.first
        }
    }

    LaunchedEffect(activeVideoItem?.id, activeVideoItem?.localMediaPath, manuallyPausedId, isMuted) {
        sharedPlayer.volume = if (isMuted) 0f else 1f
        val target = activeVideoItem
        val path = target?.localMediaPath
        if (target == null || path.isNullOrBlank()) {
            sharedPlayer.pause()
            return@LaunchedEffect
        }
        sharedPlayer.repeatMode = if (loopVideos && target.typeEnum != PostType.YOUTUBE) {
            Player.REPEAT_MODE_ONE
        } else {
            Player.REPEAT_MODE_OFF
        }
        if (currentlyLoadedPath != path) {
            currentlyLoadedPath = path
            sharedPlayer.setMediaItem(MediaItem.fromUri(Uri.fromFile(File(path))))
            sharedPlayer.prepare()
        }
        if (manuallyPausedId == target.id) {
            sharedPlayer.pause()
        } else {
            sharedPlayer.playWhenReady = true
            sharedPlayer.play()
        }
    }

    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 40.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        items(items, key = { "tl_${it.id}" }) { item ->
            val isActiveVideo = activeVideoItem?.id == item.id
            val isPaused = manuallyPausedId == item.id
            TimelineFeedCard(
                item = item,
                collectionName = if (showCollectionBadge) item.collectionId?.let { collectionNamesById[it] } else null,
                isActiveVideo = isActiveVideo,
                isPaused = isPaused,
                isMuted = isMuted,
                sharedPlayer = sharedPlayer,
                onTogglePlayPause = {
                    if (isActiveVideo) {
                        manuallyPausedId = if (manuallyPausedId == item.id) null else item.id
                    } else {
                        onOpenItem(item.id)
                    }
                },
                onToggleMute = { isMuted = !isMuted },
                onOpenDetail = { onOpenItem(item.id) },
                onStartDownload = { onStartDownload(item.id) },
                onTogglePin = { onTogglePin(item) }
            )
        }
    }
}

@Composable
private fun TimelineFeedCard(
    item: SavedItemEntity,
    collectionName: String?,
    isActiveVideo: Boolean,
    isPaused: Boolean,
    isMuted: Boolean,
    sharedPlayer: ExoPlayer,
    onTogglePlayPause: () -> Unit,
    onToggleMute: () -> Unit,
    onOpenDetail: () -> Unit,
    onStartDownload: () -> Unit,
    onTogglePin: () -> Unit
) {
    val context = LocalContext.current
    val semantics = LocalKhsSemantics.current
    val thumb = item.localThumbnailPath ?: item.remoteThumbnailUrl ?: item.localMediaPath
    val isWidescreen = item.typeEnum == PostType.YOUTUBE
    val dateLabel = remember(item.savedAt) { formatTimelineDate(item.savedAt) }

    KhsCard(modifier = Modifier.fillMaxWidth()) {
        // Feed Header (Author / Date / Pin)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = when {
                            item.authorUsername.isNotBlank() ->
                                if (item.typeEnum.isYouTube) item.authorUsername else "@${item.authorUsername}"
                            else -> item.typeEnum.labelFa
                        },
                        style = MaterialTheme.typography.titleSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    KhsBadge(
                        text = item.typeEnum.badgeEn,
                        containerColor = if (item.isOfflineReady) Khs.Lime else MaterialTheme.colorScheme.surfaceVariant,
                        contentColor = if (item.isOfflineReady) Khs.Ink else MaterialTheme.colorScheme.onSurface,
                        useLatinFont = true
                    )
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = dateLabel,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    if (!collectionName.isNullOrBlank()) {
                        Text(
                            text = "• $collectionName",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }

            IconButton(onClick = onTogglePin) {
                Icon(
                    imageVector = Icons.Rounded.PushPin,
                    contentDescription = if (item.isPinned) "برداشتن از پین" else "پین بالای کالکشن‌ها",
                    tint = if (item.isPinned) semantics.focus else MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }

        // Feed Media Stage (Inline ExoPlayer for active offline video!)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(if (isWidescreen) 16f / 9f else 0.85f)
                .background(Khs.Ink)
                .clickable {
                    if (item.isOfflineReady && item.isVideo) onTogglePlayPause() else onOpenDetail()
                }
        ) {
            if (isActiveVideo && item.isOfflineReady && item.isVideo) {
                AndroidView(
                    factory = { ctx ->
                        PlayerView(ctx).apply {
                            useController = false
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                        }
                    },
                    update = { view ->
                        if (view.player !== sharedPlayer) {
                            view.player = sharedPlayer
                        }
                    },
                    modifier = Modifier.fillMaxSize()
                )

                // Play/Pause indicator overlay when paused
                if (isPaused) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.Center)
                            .size(56.dp)
                            .clip(CircleShape)
                            .background(Khs.Lime.copy(alpha = 0.92f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.PlayArrow,
                            contentDescription = "پخش",
                            tint = Khs.Ink,
                            modifier = Modifier.size(34.dp)
                        )
                    }
                }

                // Inline controls: Mute + Pause + Fullscreen
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Surface(
                        onClick = onToggleMute,
                        shape = CircleShape,
                        color = Khs.Ink.copy(alpha = 0.72f),
                        contentColor = Khs.White
                    ) {
                        Icon(
                            imageVector = if (isMuted) Icons.Rounded.VolumeOff else Icons.Rounded.VolumeUp,
                            contentDescription = "صدا",
                            modifier = Modifier
                                .padding(8.dp)
                                .size(18.dp)
                        )
                    }
                    Surface(
                        onClick = onTogglePlayPause,
                        shape = CircleShape,
                        color = Khs.Ink.copy(alpha = 0.72f),
                        contentColor = Khs.White
                    ) {
                        Icon(
                            imageVector = if (isPaused) Icons.Rounded.PlayArrow else Icons.Rounded.Pause,
                            contentDescription = "پخش/توقف",
                            modifier = Modifier
                                .padding(8.dp)
                                .size(18.dp)
                        )
                    }
                    Surface(
                        onClick = onOpenDetail,
                        shape = CircleShape,
                        color = Khs.Lime,
                        contentColor = Khs.Ink
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Fullscreen,
                            contentDescription = "تمام صفحه",
                            modifier = Modifier
                                .padding(8.dp)
                                .size(18.dp)
                        )
                    }
                }
            } else {
                val slides = remember(item.mediaSlidesJson) { item.slides }
                if (slides.size > 1) {
                    val pagerState = rememberPagerState(pageCount = { slides.size })
                    HorizontalPager(
                        state = pagerState,
                        modifier = Modifier.fillMaxSize()
                    ) { page ->
                        val s = slides[page]
                        val sModel = s.previewModel ?: s.remoteUrl.takeIf { it.isNotBlank() }
                        if (sModel != null) {
                            AsyncImage(
                                model = toCoilModel(sModel),
                                contentDescription = "اسلاید ${page + 1}",
                                contentScale = ContentScale.Fit,
                                modifier = Modifier
                                    .fillMaxSize()
                                    .background(Khs.Ink)
                            )
                        } else {
                            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                Icon(
                                    imageVector = Icons.Rounded.Videocam,
                                    contentDescription = null,
                                    tint = Color.White.copy(alpha = 0.45f),
                                    modifier = Modifier.size(48.dp)
                                )
                            }
                        }
                    }
                    KhsBadge(
                        text = "${pagerState.currentPage + 1} / ${slides.size}",
                        modifier = Modifier
                            .align(Alignment.TopStart)
                            .padding(10.dp),
                        containerColor = Khs.Ink.copy(alpha = 0.78f),
                        contentColor = Khs.White,
                        useLatinFont = true
                    )
                    Row(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = 10.dp),
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        slides.forEachIndexed { idx, s ->
                            Box(
                                modifier = Modifier
                                    .size(if (idx == pagerState.currentPage) 7.dp else 5.dp)
                                    .clip(CircleShape)
                                    .background(
                                        when {
                                            idx == pagerState.currentPage -> Khs.Lime
                                            s.isDownloaded -> Khs.Mint
                                            else -> Color.White.copy(alpha = 0.4f)
                                        }
                                    )
                            )
                        }
                    }
                } else if (thumb != null) {
                    AsyncImage(
                        model = toCoilModel(thumb),
                        contentDescription = item.displayTitle,
                        contentScale = if (!item.isVideo) ContentScale.Fit else ContentScale.Crop,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Rounded.Videocam,
                            contentDescription = null,
                            tint = Color.White.copy(alpha = 0.45f),
                            modifier = Modifier.size(48.dp)
                        )
                    }
                }

                if (item.isOfflineReady && item.isVideo) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.Center)
                            .size(54.dp)
                            .clip(CircleShape)
                            .background(Khs.Lime.copy(alpha = 0.92f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.PlayArrow,
                            contentDescription = "پخش آفلاین",
                            tint = Khs.Ink,
                            modifier = Modifier.size(32.dp)
                        )
                    }
                } else if (item.statusEnum == DownloadStatus.DOWNLOADING || item.statusEnum == DownloadStatus.QUEUED) {
                    Column(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .fillMaxWidth()
                            .background(Color.Black.copy(alpha = 0.65f))
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = if (item.statusEnum == DownloadStatus.QUEUED) "در صف دانلود..." else "دانلود ${item.downloadProgress}%",
                            style = MaterialTheme.typography.labelMedium,
                            color = Khs.Lime
                        )
                        LinearProgressIndicator(
                            progress = { (item.downloadProgress / 100f).coerceIn(0.05f, 1f) },
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(6.dp)
                                .clip(Khs.RadiusPill),
                            color = Khs.Lime,
                            trackColor = Color.White.copy(alpha = 0.25f)
                        )
                    }
                } else if (!item.isOfflineReady) {
                    Surface(
                        onClick = onStartDownload,
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .padding(12.dp),
                        shape = Khs.RadiusPill,
                        color = Khs.Lime,
                        contentColor = Khs.Ink
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(17.dp))
                            Text("دانلود برای پخش آفلاین در فید", style = MaterialTheme.typography.labelMedium)
                        }
                    }
                }
            }

            // Offline badge in bottom-start when ready
            if (item.isOfflineReady) {
                Surface(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(12.dp),
                    shape = Khs.RadiusPill,
                    color = Khs.Mint,
                    contentColor = Khs.MintInk
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(Icons.Rounded.DownloadDone, contentDescription = null, modifier = Modifier.size(14.dp))
                        Text(
                            text = "آفلاین • ${formatBytes(item.fileSizeBytes)}",
                            style = MaterialTheme.typography.labelSmall
                        )
                    }
                }
            }
        }

        // Caption & Quick Footer
        Column(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (item.title.isNotBlank()) {
                Text(
                    text = item.title,
                    style = MaterialTheme.typography.titleMedium
                )
            }
            if (item.caption.isNotBlank()) {
                Text(
                    text = item.caption,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 4,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Surface(
                    onClick = onOpenDetail,
                    shape = Khs.RadiusPill,
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    contentColor = MaterialTheme.colorScheme.onSurface
                ) {
                    Text(
                        text = "جزئیات و مدیریت",
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                        style = MaterialTheme.typography.labelMedium
                    )
                }
                Surface(
                    onClick = {
                        runCatching {
                            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(item.canonicalUrl)))
                        }
                    },
                    shape = Khs.RadiusPill,
                    color = Khs.Ink,
                    contentColor = Khs.White
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(Icons.AutoMirrored.Rounded.OpenInNew, contentDescription = null, modifier = Modifier.size(14.dp))
                        Text(
                            text = if (item.typeEnum.isYouTube) "یوتیوب" else "اینستاگرام",
                            style = MaterialTheme.typography.labelMedium
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SavedMediaGridCard(
    item: SavedItemEntity,
    onClick: () -> Unit,
    onDownloadClick: () -> Unit,
    onTogglePin: () -> Unit
) {
    val semantics = LocalKhsSemantics.current
    val thumb = item.localThumbnailPath ?: item.remoteThumbnailUrl ?: item.localMediaPath

    KhsCard(
        modifier = Modifier.fillMaxWidth(),
        onClick = onClick
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(0.84f)
                .background(MaterialTheme.colorScheme.surfaceVariant)
        ) {
            if (thumb != null) {
                AsyncImage(
                    model = toCoilModel(thumb),
                    contentDescription = item.displayTitle,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Videocam,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f),
                        modifier = Modifier.size(38.dp)
                    )
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(64.dp)
                    .align(Alignment.BottomCenter)
                    .background(
                        Brush.verticalGradient(
                            colors = listOf(Color.Transparent, Color.Black.copy(alpha = 0.65f))
                        )
                    )
            )

            val slidesCount = remember(item.mediaSlidesJson) { item.slides.size }
            KhsBadge(
                text = if (slidesCount > 1) "${slidesCount} اسلاید" else item.typeEnum.badgeEn,
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(8.dp),
                containerColor = Khs.Ink.copy(alpha = 0.72f),
                contentColor = if (slidesCount > 1) Khs.Lime else Khs.White,
                useLatinFont = slidesCount <= 1
            )

            // Quick Pin toggle pill on top-end
            Surface(
                onClick = onTogglePin,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(8.dp),
                shape = CircleShape,
                color = if (item.isPinned) Khs.Lime else Khs.Ink.copy(alpha = 0.62f),
                contentColor = if (item.isPinned) Khs.Ink else Khs.White
            ) {
                Icon(
                    imageVector = Icons.Rounded.PushPin,
                    contentDescription = "پین",
                    modifier = Modifier
                        .padding(6.dp)
                        .size(15.dp)
                )
            }

            if (item.isOfflineReady && item.isVideo) {
                Box(
                    modifier = Modifier
                        .align(Alignment.Center)
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(Khs.Lime.copy(alpha = 0.92f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.PlayArrow,
                        contentDescription = "پخش",
                        tint = Khs.Ink,
                        modifier = Modifier.size(28.dp)
                    )
                }
            }

            when (item.statusEnum) {
                DownloadStatus.COMPLETED -> {
                    Row(
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .padding(8.dp),
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Surface(
                            shape = Khs.RadiusPill,
                            color = Khs.Mint,
                            contentColor = Khs.MintInk
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Icon(Icons.Rounded.DownloadDone, contentDescription = null, modifier = Modifier.size(13.dp))
                                Text(
                                    text = if (item.fileSizeBytes > 0L) formatBytes(item.fileSizeBytes) else "آفلاین",
                                    style = MaterialTheme.typography.labelSmall
                                )
                            }
                        }
                    }
                }

                DownloadStatus.QUEUED, DownloadStatus.DOWNLOADING -> {
                    Column(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .fillMaxWidth()
                            .padding(8.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Text(
                            text = if (item.statusEnum == DownloadStatus.QUEUED) "در صف دانلود..." else "دانلود ${item.downloadProgress}%",
                            style = MaterialTheme.typography.labelSmall,
                            color = Khs.White
                        )
                        LinearProgressIndicator(
                            progress = { (item.downloadProgress / 100f).coerceIn(0.05f, 1f) },
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(5.dp)
                                .clip(Khs.RadiusPill),
                            color = Khs.Lime,
                            trackColor = Color.White.copy(alpha = 0.25f)
                        )
                    }
                }

                DownloadStatus.FAILED -> {
                    Surface(
                        onClick = onDownloadClick,
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .padding(8.dp),
                        shape = Khs.RadiusPill,
                        color = semantics.error,
                        contentColor = Khs.White
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(Icons.Rounded.ErrorOutline, contentDescription = null, modifier = Modifier.size(13.dp))
                            Text("تلاش مجدد", style = MaterialTheme.typography.labelSmall)
                        }
                    }
                }

                DownloadStatus.NONE -> {
                    Surface(
                        onClick = onDownloadClick,
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(8.dp),
                        shape = CircleShape,
                        color = Khs.Lime,
                        contentColor = Khs.Ink
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Download,
                            contentDescription = "دانلود آفلاین",
                            modifier = Modifier
                                .padding(7.dp)
                                .size(18.dp)
                        )
                    }
                }
            }
        }

        Column(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(
                text = item.displayTitle,
                style = MaterialTheme.typography.titleSmall,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            if (item.authorUsername.isNotBlank()) {
                Text(
                    text = if (item.typeEnum.isYouTube) item.authorUsername else "@${item.authorUsername}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

private fun formatTimelineDate(epochMs: Long): String {
    if (epochMs <= 0L) return ""
    return runCatching {
        SimpleDateFormat("yyyy/MM/dd • HH:mm", Locale.getDefault()).format(Date(epochMs))
    }.getOrDefault("")
}
