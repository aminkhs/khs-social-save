package ir.khs.save.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.CreateNewFolder
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Menu
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.ViewAgenda
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import ir.khs.save.data.CollectionEntity
import ir.khs.save.data.CollectionSummary
import ir.khs.save.data.SavedItemEntity
import ir.khs.save.ui.components.CollectionColorPicker
import ir.khs.save.ui.components.KhsBadge
import ir.khs.save.ui.components.KhsBrandMark
import ir.khs.save.ui.components.KhsCard
import ir.khs.save.ui.components.KhsOutlineButton
import ir.khs.save.ui.components.KhsPrimaryButton
import ir.khs.save.ui.components.KhsTextField
import ir.khs.save.ui.theme.CollectionColor
import ir.khs.save.ui.theme.InterFont
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.LocalKhsSemantics
import java.io.File

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeCollectionsScreen(
    summaries: List<CollectionSummary>,
    allItems: List<SavedItemEntity>,
    pinnedItems: List<SavedItemEntity>,
    onOpenCollection: (Long) -> Unit,
    onOpenAllSaves: (startInTimeline: Boolean) -> Unit,
    onOpenOffline: () -> Unit,
    onOpenItem: (Long) -> Unit,
    onTogglePin: (SavedItemEntity) -> Unit,
    onCreateCollection: (name: String, colorKey: String) -> Unit,
    onUpdateCollection: (collection: CollectionEntity, name: String, colorKey: String) -> Unit,
    onDeleteCollection: (collection: CollectionEntity) -> Unit,
    onQuickAddLink: (url: String, collectionId: Long, title: String, downloadOffline: Boolean) -> Unit
) {
    var searchQuery by remember { mutableStateOf("") }
    var showCreateDialog by remember { mutableStateOf(false) }
    var editingCollection by remember { mutableStateOf<CollectionEntity?>(null) }
    var deletingCollection by remember { mutableStateOf<CollectionEntity?>(null) }
    var showAddLinkDialog by remember { mutableStateOf(false) }

    val totalSaves = allItems.size
    val totalOffline = allItems.count { it.isOfflineReady }
    val filteredSummaries = remember(summaries, searchQuery) {
        if (searchQuery.isBlank()) summaries
        else summaries.filter { it.collection.name.contains(searchQuery.trim(), ignoreCase = true) }
    }
    val matchingItems = remember(allItems, searchQuery) {
        val q = searchQuery.trim()
        if (q.isBlank()) emptyList()
        else allItems.filter {
            it.title.contains(q, true) ||
                it.caption.contains(q, true) ||
                it.authorUsername.contains(q, true) ||
                it.canonicalUrl.contains(q, true)
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets.statusBars,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                    titleContentColor = MaterialTheme.colorScheme.onBackground
                ),
                title = {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        KhsBrandMark(text = "khs.save")
                    }
                },
                actions = {
                    IconButton(onClick = { showCreateDialog = true }) {
                        Icon(
                            imageVector = Icons.Rounded.CreateNewFolder,
                            contentDescription = "کالکشن جدید"
                        )
                    }
                    Surface(
                        onClick = { showAddLinkDialog = true },
                        modifier = Modifier.padding(end = 12.dp),
                        shape = Khs.RadiusPill,
                        color = Khs.Lime,
                        contentColor = Khs.Ink
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                            Text("لینک", style = MaterialTheme.typography.labelMedium)
                        }
                    }
                }
            )
        }
    ) { innerPadding ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(2),
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 32.dp),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Bold KHS Dark Summary Feature Card
            item(span = { GridItemSpan(2) }) {
                KhsCard(
                    modifier = Modifier.fillMaxWidth(),
                    containerColor = Khs.Ink,
                    contentColor = Khs.White,
                    borderColor = null,
                    shape = RoundedCornerShape(32.dp)
                ) {
                    Column(
                        modifier = Modifier.padding(20.dp),
                        verticalArrangement = Arrangement.spacedBy(16.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column {
                                KhsBadge(
                                    text = "IG & YT VAULT",
                                    containerColor = Khs.Lime,
                                    contentColor = Khs.Ink,
                                    useLatinFont = true
                                )
                                Spacer(Modifier.height(8.dp))
                                Text(
                                    text = "کالکشن‌های من",
                                    style = MaterialTheme.typography.headlineMedium,
                                    color = Khs.White
                                )
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Surface(
                                    onClick = { onOpenAllSaves(true) },
                                    shape = Khs.RadiusPill,
                                    color = Khs.Lime,
                                    contentColor = Khs.Ink
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 11.dp, vertical = 7.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                                    ) {
                                        Icon(Icons.Rounded.ViewAgenda, contentDescription = null, modifier = Modifier.size(15.dp))
                                        Text("تایم‌لاین", style = MaterialTheme.typography.labelMedium)
                                    }
                                }
                                Surface(
                                    onClick = { onOpenAllSaves(false) },
                                    shape = Khs.RadiusPill,
                                    color = Color(0xFF2B2E28),
                                    contentColor = Khs.White
                                ) {
                                    Text(
                                        text = "همه ←",
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                                        style = MaterialTheme.typography.labelMedium
                                    )
                                }
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            HeroMetricTile(
                                modifier = Modifier.weight(1f),
                                label = "کل سیوها",
                                value = totalSaves.toString(),
                                accent = Khs.Lime,
                                onClick = { onOpenAllSaves(false) }
                            )
                            HeroMetricTile(
                                modifier = Modifier.weight(1f),
                                label = "کالکشن‌ها",
                                value = summaries.size.toString(),
                                accent = Khs.Butter,
                                onClick = { showCreateDialog = true }
                            )
                            HeroMetricTile(
                                modifier = Modifier.weight(1f),
                                label = "آفلاین",
                                value = totalOffline.toString(),
                                accent = Khs.Mint,
                                onClick = onOpenOffline
                            )
                        }
                    }
                }
            }

            // Search bar
            item(span = { GridItemSpan(2) }) {
                KhsTextField(
                    value = searchQuery,
                    onValueChange = { searchQuery = it },
                    placeholder = "جستجو در کالکشن‌ها، کپشن یا اکانت‌ها...",
                    leadingIcon = {
                        Icon(Icons.Rounded.Search, contentDescription = null)
                    },
                    trailingIcon = if (searchQuery.isNotEmpty()) {
                        {
                            IconButton(onClick = { searchQuery = "" }) {
                                Icon(Icons.Rounded.Close, contentDescription = "پاک کردن")
                            }
                        }
                    } else null
                )
            }

            // Pinned Posts Strip ABOVE Folders (up to 3 pinned items)
            if (searchQuery.isBlank() && pinnedItems.isNotEmpty()) {
                item(span = { GridItemSpan(2) }) {
                    val colsById = remember(summaries) { summaries.associate { it.collection.id to it.collection.name } }
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.PushPin,
                                    contentDescription = null,
                                    modifier = Modifier.size(18.dp),
                                    tint = MaterialTheme.colorScheme.onBackground
                                )
                                Text(
                                    text = "پین‌شده‌ها (${pinnedItems.size}/3)",
                                    style = MaterialTheme.typography.titleMedium
                                )
                            }
                            KhsBadge(text = "دسترسی سریع")
                        }

                        pinnedItems.take(3).forEach { pinned ->
                            PinnedPostBannerCard(
                                item = pinned,
                                collectionName = pinned.collectionId?.let { colsById[it] },
                                onClick = { onOpenItem(pinned.id) },
                                onUnpin = { onTogglePin(pinned) }
                            )
                        }
                    }
                }
            }

            // Section Title
            item(span = { GridItemSpan(2) }) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = if (searchQuery.isBlank()) "فولدرها" else "کالکشن‌های منطبق",
                        style = MaterialTheme.typography.titleLarge
                    )
                    TextButton(onClick = { showCreateDialog = true }) {
                        Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("کالکشن جدید")
                    }
                }
            }

            // Collection Folder Cards
            items(filteredSummaries, key = { it.collection.id }) { summary ->
                CollectionFolderCard(
                    summary = summary,
                    onClick = { onOpenCollection(summary.collection.id) },
                    onEdit = { editingCollection = summary.collection },
                    onDelete = if (!summary.collection.isDefault) {
                        { deletingCollection = summary.collection }
                    } else null
                )
            }

            // "+ New Collection" dashed/soft card when not searching
            if (searchQuery.isBlank()) {
                item {
                    KhsCard(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(216.dp),
                        containerColor = MaterialTheme.colorScheme.surface,
                        borderColor = MaterialTheme.colorScheme.outlineVariant,
                        onClick = { showCreateDialog = true }
                    ) {
                        Box(
                            modifier = Modifier.fillMaxSize(),
                            contentAlignment = Alignment.Center
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(10.dp),
                                modifier = Modifier.padding(16.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(52.dp)
                                        .clip(CircleShape)
                                        .background(Khs.Lime),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Add,
                                        contentDescription = null,
                                        tint = Khs.Ink,
                                        modifier = Modifier.size(28.dp)
                                    )
                                }
                                Text(
                                    text = "کالکشن جدید",
                                    style = MaterialTheme.typography.titleMedium
                                )
                                Text(
                                    text = "فولدر تازه بساز",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    }
                }
            }

            // Matching saved items when searching
            if (searchQuery.isNotBlank() && matchingItems.isNotEmpty()) {
                item(span = { GridItemSpan(2) }) {
                    Text(
                        text = "سیوهای یافت‌شده (${matchingItems.size})",
                        style = MaterialTheme.typography.titleLarge,
                        modifier = Modifier.padding(top = 8.dp)
                    )
                }
                items(matchingItems, key = { "search_${it.id}" }) { item ->
                    SavedItemMiniCard(
                        item = item,
                        onClick = { onOpenItem(item.id) }
                    )
                }
            }

            // Helpful Share Tip Card when app is empty
            if (totalSaves == 0 && searchQuery.isBlank()) {
                item(span = { GridItemSpan(2) }) {
                    val isDark = LocalKhsSemantics.current.isDark
                    KhsCard(
                        modifier = Modifier.fillMaxWidth(),
                        containerColor = if (isDark) Color(0xFF1B3345) else Khs.Sky,
                        contentColor = if (isDark) Khs.Sky else Khs.SkyInk,
                        borderColor = null
                    ) {
                        Column(
                            modifier = Modifier.padding(20.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = "چطور از اینستاگرام، یوتیوب یا X سیو کنیم؟",
                                style = MaterialTheme.typography.titleMedium
                            )
                            Text(
                                text = "در اینستاگرام، یوتیوب یا X (توییتر) زیر هر پست، ریلز یا ویدیو، دکمه Share (ارسال) را بزن، سپس «khs social save» را انتخاب کن. همان‌جا کالکشن را انتخاب می‌کنی و اگر بخواهی ویدیو برایت آفلاین دانلود می‌شود!",
                                style = MaterialTheme.typography.bodyMedium
                            )
                        }
                    }
                }
            }
        }
    }

    if (showCreateDialog) {
        CollectionEditorDialog(
            title = "ساخت کالکشن جدید",
            initialName = "",
            initialColor = CollectionColor.MINT,
            confirmLabel = "ساخت کالکشن",
            onDismiss = { showCreateDialog = false },
            onConfirm = { name, color ->
                onCreateCollection(name, color.key)
                showCreateDialog = false
            }
        )
    }

    editingCollection?.let { target ->
        CollectionEditorDialog(
            title = "ویرایش کالکشن",
            initialName = target.name,
            initialColor = CollectionColor.fromKey(target.colorKey),
            confirmLabel = "ذخیره تغییرات",
            onDismiss = { editingCollection = null },
            onConfirm = { name, color ->
                onUpdateCollection(target, name, color.key)
                editingCollection = null
            }
        )
    }

    deletingCollection?.let { target ->
        AlertDialog(
            onDismissRequest = { deletingCollection = null },
            shape = Khs.RadiusCard,
            title = { Text("حذف کالکشن «${target.name}»؟") },
            text = {
                Text("سیوهای داخل این کالکشن پاک نمی‌شوند و به «ذخیره‌های عمومی» منتقل می‌شوند.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        onDeleteCollection(target)
                        deletingCollection = null
                    }
                ) {
                    Text("حذف کالکشن", color = LocalKhsSemantics.current.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { deletingCollection = null }) {
                    Text("انصراف")
                }
            }
        )
    }

    if (showAddLinkDialog) {
        QuickAddLinkDialog(
            summaries = summaries,
            onDismiss = { showAddLinkDialog = false },
            onConfirm = { url, colId, title, offline ->
                onQuickAddLink(url, colId, title, offline)
                showAddLinkDialog = false
            }
        )
    }
}

@Composable
private fun HeroMetricTile(
    modifier: Modifier,
    label: String,
    value: String,
    accent: Color,
    onClick: () -> Unit
) {
    Surface(
        onClick = onClick,
        modifier = modifier,
        shape = Khs.RadiusField,
        color = Color(0xFF232520),
        contentColor = Khs.White
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Text(
                    text = value,
                    style = TextStyle(
                        fontFamily = InterFont,
                        fontSize = 24.sp,
                        fontWeight = FontWeight.ExtraBold,
                        color = accent,
                        fontFeatureSettings = "tnum"
                    )
                )
            }
            Text(
                text = label,
                style = MaterialTheme.typography.labelSmall,
                color = Color(0xFFBAC0B5),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun CollectionFolderCard(
    summary: CollectionSummary,
    onClick: () -> Unit,
    onEdit: () -> Unit,
    onDelete: (() -> Unit)?
) {
    val isDark = LocalKhsSemantics.current.isDark
    val preset = CollectionColor.fromKey(summary.collection.colorKey)
    val bg = preset.containerColor(isDark)
    val fg = preset.contentColor(isDark)
    var menuExpanded by remember { mutableStateOf(false) }

    KhsCard(
        modifier = Modifier
            .fillMaxWidth()
            .height(216.dp),
        containerColor = bg,
        contentColor = fg,
        borderColor = if (preset == CollectionColor.NEUTRAL) MaterialTheme.colorScheme.outlineVariant else null,
        onClick = onClick
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(14.dp),
            verticalArrangement = Arrangement.SpaceBetween
        ) {
            // Top preview thumbnails or icon + menu
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(104.dp)
            ) {
                if (summary.previewPaths.isNotEmpty()) {
                    FolderPreviewCollage(
                        paths = summary.previewPaths,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .clip(Khs.RadiusField)
                            .background(fg.copy(alpha = 0.08f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Folder,
                            contentDescription = null,
                            tint = fg.copy(alpha = 0.65f),
                            modifier = Modifier.size(38.dp)
                        )
                    }
                }

                // Overflow menu pill
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp)
                ) {
                    Surface(
                        onClick = { menuExpanded = true },
                        shape = CircleShape,
                        color = Khs.Ink.copy(alpha = 0.65f),
                        contentColor = Khs.White
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.MoreVert,
                            contentDescription = "گزینه‌ها",
                            modifier = Modifier
                                .padding(5.dp)
                                .size(16.dp)
                        )
                    }
                    DropdownMenu(
                        expanded = menuExpanded,
                        onDismissRequest = { menuExpanded = false }
                    ) {
                        DropdownMenuItem(
                            text = { Text("ویرایش نام و رنگ") },
                            leadingIcon = { Icon(Icons.Rounded.Edit, contentDescription = null) },
                            onClick = {
                                menuExpanded = false
                                onEdit()
                            }
                        )
                        if (onDelete != null) {
                            DropdownMenuItem(
                                text = { Text("حذف کالکشن", color = LocalKhsSemantics.current.error) },
                                leadingIcon = {
                                    Icon(
                                        Icons.Rounded.Delete,
                                        contentDescription = null,
                                        tint = LocalKhsSemantics.current.error
                                    )
                                },
                                onClick = {
                                    menuExpanded = false
                                    onDelete()
                                }
                            )
                        }
                    }
                }
            }

            // Bottom title and stats
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = summary.collection.name,
                    style = MaterialTheme.typography.titleMedium,
                    color = fg,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "${summary.itemCount} ذخیره",
                        style = MaterialTheme.typography.bodySmall,
                        color = fg.copy(alpha = 0.8f)
                    )
                    if (summary.offlineCount > 0) {
                        Surface(
                            shape = Khs.RadiusPill,
                            color = fg.copy(alpha = 0.14f),
                            contentColor = fg
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.DownloadDone,
                                    contentDescription = null,
                                    modifier = Modifier.size(12.dp)
                                )
                                Text(
                                    text = summary.offlineCount.toString(),
                                    style = TextStyle(
                                        fontFamily = InterFont,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun FolderPreviewCollage(
    paths: List<String>,
    modifier: Modifier = Modifier
) {
    val shown = paths.take(4)
    if (shown.size == 1) {
        AsyncImage(
            model = toCoilModel(shown[0]),
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = modifier.clip(Khs.RadiusField)
        )
    } else {
        Row(
            modifier = modifier.clip(Khs.RadiusField),
            horizontalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            AsyncImage(
                model = toCoilModel(shown[0]),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .weight(1f)
                    .fillMaxSize()
            )
            Column(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxSize(),
                verticalArrangement = Arrangement.spacedBy(3.dp)
            ) {
                AsyncImage(
                    model = toCoilModel(shown[1]),
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                )
                if (shown.size >= 3) {
                    AsyncImage(
                        model = toCoilModel(shown[2]),
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                    )
                }
            }
        }
    }
}

@Composable
private fun SavedItemMiniCard(
    item: SavedItemEntity,
    onClick: () -> Unit
) {
    KhsCard(
        modifier = Modifier.fillMaxWidth(),
        onClick = onClick
    ) {
        val thumb = item.localThumbnailPath ?: item.remoteThumbnailUrl ?: item.localMediaPath
        if (thumb != null) {
            AsyncImage(
                model = toCoilModel(thumb),
                contentDescription = item.displayTitle,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(1.1f)
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(92.dp)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Rounded.Bookmark, contentDescription = null)
            }
        }
        Column(modifier = Modifier.padding(12.dp)) {
            Text(
                text = item.displayTitle,
                style = MaterialTheme.typography.titleSmall,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = if (item.isOfflineReady) "آفلاین آماده پخش" else item.typeEnum.labelFa,
                style = MaterialTheme.typography.labelSmall,
                color = if (item.isOfflineReady) LocalKhsSemantics.current.success else MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
fun CollectionEditorDialog(
    title: String,
    initialName: String,
    initialColor: CollectionColor,
    confirmLabel: String,
    onDismiss: () -> Unit,
    onConfirm: (String, CollectionColor) -> Unit
) {
    var name by remember { mutableStateOf(initialName) }
    var selectedColor by remember { mutableStateOf(initialColor) }

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = Khs.RadiusCard,
        title = { Text(title, style = MaterialTheme.typography.titleLarge) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                KhsTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = "نام کالکشن",
                    placeholder = "مثلاً: ورزش، موزیک، ایده‌ها..."
                )
                Text(
                    text = "انتخاب رنگ فولدر (KHS)",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                CollectionColorPicker(
                    selected = selectedColor,
                    onSelect = { selectedColor = it }
                )
            }
        },
        confirmButton = {
            KhsPrimaryButton(
                onClick = { onConfirm(name.trim(), selectedColor) },
                enabled = name.isNotBlank()
            ) {
                Text(confirmLabel)
            }
        },
        dismissButton = {
            KhsOutlineButton(onClick = onDismiss) {
                Text("انصراف")
            }
        }
    )
}

@Composable
fun QuickAddLinkDialog(
    summaries: List<CollectionSummary>,
    preselectedCollectionId: Long = 0L,
    onDismiss: () -> Unit,
    onConfirm: (url: String, collectionId: Long, title: String, downloadOffline: Boolean) -> Unit
) {
    var urlText by remember { mutableStateOf("") }
    var titleText by remember { mutableStateOf("") }
    var downloadOffline by remember { mutableStateOf(true) }
    var selectedColId by remember {
        mutableLongStateOf(
            if (preselectedCollectionId > 0L) preselectedCollectionId
            else summaries.firstOrNull()?.collection?.id ?: 0L
        )
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = Khs.RadiusCard,
        title = { Text("افزودن لینک اینستاگرام یا یوتیوب", style = MaterialTheme.typography.titleLarge) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                KhsTextField(
                    value = urlText,
                    onValueChange = { urlText = it },
                    label = "لینک پست، ریلز یا ویدیو یوتیوب",
                    placeholder = "https://instagram.com/... یا https://youtu.be/...",
                    leadingIcon = { Icon(Icons.Rounded.Link, contentDescription = null) }
                )
                KhsTextField(
                    value = titleText,
                    onValueChange = { titleText = it },
                    label = "عنوان اختیاری",
                    placeholder = "توضیح کوتاه..."
                )
                if (summaries.isNotEmpty()) {
                    Text(
                        text = "کالکشن مقصد:",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        summaries.take(5).forEach { s ->
                            val selected = s.collection.id == selectedColId
                            Surface(
                                onClick = { selectedColId = s.collection.id },
                                shape = Khs.RadiusSm,
                                color = if (selected) Khs.Lime else MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = if (selected) Khs.Ink else MaterialTheme.colorScheme.onSurface,
                                border = if (selected) BorderStroke(1.5.dp, Khs.Ink) else null,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Text(
                                    text = s.collection.name,
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                                    style = MaterialTheme.typography.labelLarge
                                )
                            }
                        }
                    }
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { downloadOffline = !downloadOffline },
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("دانلود آفلاین ویدیو", style = MaterialTheme.typography.titleSmall)
                    Switch(
                        checked = downloadOffline,
                        onCheckedChange = { downloadOffline = it },
                        colors = SwitchDefaults.colors(
                            checkedThumbColor = Khs.Ink,
                            checkedTrackColor = Khs.Lime
                        )
                    )
                }
            }
        },
        confirmButton = {
            KhsPrimaryButton(
                onClick = { onConfirm(urlText.trim(), selectedColId, titleText.trim(), downloadOffline) },
                enabled = urlText.contains("http", ignoreCase = true)
            ) {
                Text("ذخیره")
            }
        },
        dismissButton = {
            KhsOutlineButton(onClick = onDismiss) {
                Text("انصراف")
            }
        }
    )
}

fun toCoilModel(pathOrUrl: String): Any =
    if (pathOrUrl.startsWith("http://", true) || pathOrUrl.startsWith("https://", true)) {
        pathOrUrl
    } else {
        File(pathOrUrl)
    }

@Composable
private fun PinnedPostBannerCard(
    item: SavedItemEntity,
    collectionName: String?,
    onClick: () -> Unit,
    onUnpin: () -> Unit
) {
    val thumb = item.localThumbnailPath ?: item.remoteThumbnailUrl ?: item.localMediaPath
    KhsCard(
        modifier = Modifier.fillMaxWidth(),
        containerColor = MaterialTheme.colorScheme.surface,
        shape = Khs.RadiusField,
        onClick = onClick
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(58.dp)
                    .clip(Khs.RadiusSm)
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
                    Icon(Icons.Rounded.Bookmark, contentDescription = null)
                }
                if (item.isOfflineReady && item.isVideo) {
                    Box(
                        modifier = Modifier
                            .size(24.dp)
                            .clip(CircleShape)
                            .background(Khs.Lime.copy(alpha = 0.92f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.PlayArrow,
                            contentDescription = null,
                            tint = Khs.Ink,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(3.dp)
            ) {
                Text(
                    text = item.displayTitle,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (!collectionName.isNullOrBlank()) {
                        KhsBadge(text = collectionName)
                    }
                    KhsBadge(
                        text = if (item.isOfflineReady) "آفلاین" else item.typeEnum.badgeEn,
                        containerColor = if (item.isOfflineReady) Khs.Mint else Khs.Lime,
                        contentColor = if (item.isOfflineReady) Khs.MintInk else Khs.Ink,
                        useLatinFont = !item.isOfflineReady
                    )
                }
            }

            IconButton(onClick = onUnpin) {
                Icon(
                    imageVector = Icons.Rounded.PushPin,
                    contentDescription = "برداشتن از پین",
                    tint = LocalKhsSemantics.current.focus,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }
}
