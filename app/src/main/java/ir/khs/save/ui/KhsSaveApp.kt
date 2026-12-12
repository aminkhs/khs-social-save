package ir.khs.save.ui

import android.widget.Toast
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FolderCopy
import androidx.compose.material.icons.rounded.OfflinePin
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import ir.khs.save.data.KhsRepository
import ir.khs.save.data.UserPreferences
import ir.khs.save.media.InstagramUrlParser
import ir.khs.save.ui.screens.CollectionDetailScreen
import ir.khs.save.ui.screens.HomeCollectionsScreen
import ir.khs.save.ui.screens.MediaDetailScreen
import ir.khs.save.ui.screens.OfflineFilesScreen
import ir.khs.save.ui.screens.SettingsScreen
import ir.khs.save.ui.theme.InterFont
import ir.khs.save.ui.theme.Khs
import ir.khs.save.ui.theme.KhsSaveTheme
import ir.khs.save.ui.theme.LocalKhsSemantics
import kotlinx.coroutines.launch

private object Routes {
    const val HOME = "home"
    const val OFFLINE = "offline"
    const val SETTINGS = "settings"
    const val COLLECTION = "collection/{id}?timeline={timeline}"
    const val ITEM = "item/{id}"

    fun collection(id: Long, timeline: Boolean = false) = "collection/$id?timeline=$timeline"
    fun item(id: Long) = "item/$id"
}

@Composable
fun KhsSaveApp(repository: KhsRepository) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    val prefs by repository.prefs.preferences.collectAsState(initial = UserPreferences())
    val summaries by repository.collectionSummaries.collectAsState(initial = emptyList())
    val collections by repository.collections.collectAsState(initial = emptyList())
    val allItems by repository.allItems.collectAsState(initial = emptyList())
    val offlineItems by repository.offlineItems.collectAsState(initial = emptyList())
    val pinnedItems by repository.pinnedItems.collectAsState(initial = emptyList())

    val collectionsById = remember(collections) { collections.associateBy { it.id } }
    val offlineReadyCount = remember(offlineItems) { offlineItems.count { it.isOfflineReady } }

    KhsSaveTheme(themeMode = prefs.themeMode) {
        val navController = rememberNavController()
        val backStackEntry by navController.currentBackStackEntryAsState()
        val currentRoute = backStackEntry?.destination?.route ?: Routes.HOME

        val showBottomBar = currentRoute == Routes.HOME ||
            currentRoute == Routes.OFFLINE ||
            currentRoute == Routes.SETTINGS

        Scaffold(
            containerColor = MaterialTheme.colorScheme.background,
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
            bottomBar = {
                if (showBottomBar) {
                    KhsBottomNavBar(
                        currentRoute = currentRoute,
                        offlineBadgeCount = offlineReadyCount,
                        onSelectRoute = { target ->
                            if (currentRoute != target) {
                                navController.navigate(target) {
                                    popUpTo(Routes.HOME) { inclusive = (target == Routes.HOME) }
                                    launchSingleTop = true
                                }
                            }
                        }
                    )
                }
            }
        ) { outerPadding ->
            NavHost(
                navController = navController,
                startDestination = Routes.HOME,
                modifier = Modifier.padding(bottom = outerPadding.calculateBottomPadding())
            ) {
                composable(Routes.HOME) {
                    HomeCollectionsScreen(
                        summaries = summaries,
                        allItems = allItems,
                        pinnedItems = pinnedItems,
                        onOpenCollection = { id -> navController.navigate(Routes.collection(id, false)) },
                        onOpenAllSaves = { startTl -> navController.navigate(Routes.collection(-1L, startTl)) },
                        onOpenOffline = {
                            navController.navigate(Routes.OFFLINE) {
                                popUpTo(Routes.HOME)
                                launchSingleTop = true
                            }
                        },
                        onOpenItem = { id -> navController.navigate(Routes.item(id)) },
                        onTogglePin = { target ->
                            scope.launch {
                                val (_, msg) = repository.togglePinItem(target)
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                            }
                        },
                        onCreateCollection = { name, colorKey ->
                            scope.launch {
                                repository.createCollection(name, colorKey)
                            }
                        },
                        onUpdateCollection = { col, name, colorKey ->
                            scope.launch {
                                repository.updateCollection(col, name, colorKey)
                            }
                        },
                        onDeleteCollection = { col ->
                            scope.launch {
                                repository.deleteCollection(col)
                            }
                        },
                        onQuickAddLink = { url, colId, title, offline ->
                            scope.launch {
                                runCatching {
                                    val targetId = if (colId > 0L) colId else repository.ensureDefaultCollection().id
                                    repository.saveSharedLink(url, targetId, title, offline)
                                }.onSuccess {
                                    val isYt = InstagramUrlParser.parse(url)?.isYouTube == true
                                    val msg = when {
                                        offline && isYt -> "ذخیره شد — دانلود با کیفیت ${prefs.youtubeQuality.downloadingLabelFa} شروع شد"
                                        offline -> "ذخیره و دانلود آفلاین شروع شد"
                                        else -> "لینک ذخیره شد"
                                    }
                                    Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                }.onFailure {
                                    Toast.makeText(context, "لینک معتبر نبود", Toast.LENGTH_SHORT).show()
                                }
                            }
                        }
                    )
                }

                composable(
                    route = Routes.COLLECTION,
                    arguments = listOf(
                        navArgument("id") { type = NavType.LongType },
                        navArgument("timeline") { type = NavType.BoolType; defaultValue = false }
                    )
                ) { entry ->
                    val colId = entry.arguments?.getLong("id") ?: -1L
                    val startTl = entry.arguments?.getBoolean("timeline") ?: false
                    val isAll = colId == -1L
                    val col by if (isAll) {
                        remember { androidx.compose.runtime.mutableStateOf(null) }
                    } else {
                        repository.observeCollection(colId).collectAsState(initial = null)
                    }
                    val colItems by if (isAll) {
                        repository.allItems.collectAsState(initial = emptyList())
                    } else {
                        repository.observeItemsInCollection(colId).collectAsState(initial = emptyList())
                    }

                    CollectionDetailScreen(
                        collection = col,
                        isAllSavesView = isAll,
                        startInTimeline = startTl,
                        items = colItems,
                        allSummaries = summaries,
                        loopVideos = prefs.loopVideos,
                        onBack = { navController.popBackStack() },
                        onOpenItem = { itemId -> navController.navigate(Routes.item(itemId)) },
                        onStartDownload = { itemId ->
                            scope.launch {
                                val target = colItems.firstOrNull { it.id == itemId }
                                repository.startOfflineDownload(itemId)
                                val msg = if (target?.typeEnum?.isYouTube == true) {
                                    "در حال دانلود با کیفیت ${prefs.youtubeQuality.downloadingLabelFa}..."
                                } else {
                                    "دانلود آفلاین شروع شد"
                                }
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                            }
                        },
                        onTogglePin = { target ->
                            scope.launch {
                                val (_, msg) = repository.togglePinItem(target)
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                            }
                        },
                        onUpdateCollection = { target, name, colorKey ->
                            scope.launch { repository.updateCollection(target, name, colorKey) }
                        },
                        onQuickAddLink = { url, targetColId, title, offline ->
                            scope.launch {
                                runCatching {
                                    val dest = if (targetColId > 0L) targetColId else repository.ensureDefaultCollection().id
                                    repository.saveSharedLink(url, dest, title, offline)
                                }.onSuccess {
                                    Toast.makeText(context, "ذخیره شد", Toast.LENGTH_SHORT).show()
                                }.onFailure {
                                    Toast.makeText(context, "لینک معتبر نبود", Toast.LENGTH_SHORT).show()
                                }
                            }
                        }
                    )
                }

                composable(Routes.OFFLINE) {
                    OfflineFilesScreen(
                        items = offlineItems,
                        collectionsById = collectionsById,
                        youtubeQuality = prefs.youtubeQuality,
                        onOpenItem = { itemId -> navController.navigate(Routes.item(itemId)) },
                        onRetryDownload = { itemId ->
                            scope.launch { repository.startOfflineDownload(itemId) }
                        },
                        onExportToGallery = { item ->
                            scope.launch {
                                val ok = repository.exportToGallery(item)
                                Toast.makeText(
                                    context,
                                    if (ok) "در گالری گوشی ذخیره شد" else "خطا در ذخیره در گالری",
                                    Toast.LENGTH_SHORT
                                ).show()
                            }
                        },
                        onDeleteOfflineFile = { item ->
                            scope.launch {
                                repository.deleteOfflineMediaOnly(item)
                                Toast.makeText(context, "فایل آفلاین حذف شد", Toast.LENGTH_SHORT).show()
                            }
                        },
                        onClearAllOffline = {
                            scope.launch {
                                repository.clearAllOfflineFiles()
                                Toast.makeText(context, "همه فایل‌های آفلاین پاک شدند", Toast.LENGTH_SHORT).show()
                            }
                        }
                    )
                }

                composable(
                    route = Routes.ITEM,
                    arguments = listOf(navArgument("id") { type = NavType.LongType })
                ) { entry ->
                    val itemId = entry.arguments?.getLong("id") ?: -1L
                    val item by repository.observeItem(itemId).collectAsState(initial = null)

                    MediaDetailScreen(
                        item = item,
                        collections = collections,
                        loopVideos = prefs.loopVideos,
                        youtubeQuality = prefs.youtubeQuality,
                        onBack = { navController.popBackStack() },
                        onStartDownload = { id, directOverride ->
                            scope.launch {
                                repository.startOfflineDownload(id, directOverride, slideIndex = -1)
                                val msg = if (item?.typeEnum?.isYouTube == true && directOverride.isNullOrBlank()) {
                                    "در حال دانلود با کیفیت ${prefs.youtubeQuality.downloadingLabelFa}..."
                                } else if ((item?.slides?.size ?: 0) > 1) {
                                    "دانلود همه اسلایدها شروع شد..."
                                } else {
                                    "دانلود آفلاین شروع شد"
                                }
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                            }
                        },
                        onDownloadSlide = { id, slideIdx ->
                            scope.launch {
                                repository.startOfflineDownload(id, directUrlOverride = null, slideIndex = slideIdx)
                                Toast.makeText(context, "دانلود اسلاید ${slideIdx + 1} شروع شد...", Toast.LENGTH_SHORT).show()
                            }
                        },
                        onRefreshMetadata = { id ->
                            scope.launch {
                                repository.refreshItemMetadata(id)
                            }
                        },
                        onTogglePin = { target ->
                            scope.launch {
                                val (_, msg) = repository.togglePinItem(target)
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                            }
                        },
                        onMoveToCollection = { id, targetColId ->
                            scope.launch {
                                repository.moveItemToCollection(id, targetColId)
                                Toast.makeText(context, "به کالکشن جدید منتقل شد", Toast.LENGTH_SHORT).show()
                            }
                        },
                        onUpdateTitle = { target, newTitle ->
                            scope.launch { repository.updateItemTitle(target, newTitle) }
                        },
                        onAttachLocalMedia = { id, uri ->
                            scope.launch {
                                val ok = repository.attachLocalMedia(id, uri)
                                Toast.makeText(
                                    context,
                                    if (ok) "فایل آفلاین پیوست شد" else "خطا در خواندن فایل",
                                    Toast.LENGTH_SHORT
                                ).show()
                            }
                        },
                        onExportToGallery = { target ->
                            scope.launch {
                                val count = repository.exportAllDownloadedToGallery(target)
                                val msg = when {
                                    count > 1 -> "$count اسلاید در گالری ذخیره شد"
                                    count == 1 -> "در گالری ذخیره شد"
                                    else -> "خطا در ذخیره در گالری"
                                }
                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                            }
                        },
                        onExportSlideToGallery = { target, slide ->
                            scope.launch {
                                val ok = repository.exportSlideToGallery(target, slide)
                                Toast.makeText(
                                    context,
                                    if (ok) "اسلاید ${slide.index + 1} در گالری ذخیره شد" else "خطا در ذخیره در گالری",
                                    Toast.LENGTH_SHORT
                                ).show()
                            }
                        },
                        onDeleteOfflineOnly = { target ->
                            scope.launch {
                                repository.deleteOfflineMediaOnly(target)
                                Toast.makeText(context, "فایل آفلاین حذف شد", Toast.LENGTH_SHORT).show()
                            }
                        },
                        onDeleteCompletely = { target ->
                            scope.launch {
                                repository.deleteItemCompletely(target)
                                Toast.makeText(context, "حذف شد", Toast.LENGTH_SHORT).show()
                            }
                        }
                    )
                }

                composable(Routes.SETTINGS) {
                    SettingsScreen(
                        prefs = prefs,
                        onSetThemeMode = { mode -> scope.launch { repository.prefs.setThemeMode(mode) } },
                        onSetAutoDownloadMode = { mode -> scope.launch { repository.prefs.setAutoDownloadMode(mode) } },
                        onSetYouTubeQuality = { q -> scope.launch { repository.prefs.setYouTubeQuality(q) } },
                        onSetWifiOnly = { enabled -> scope.launch { repository.prefs.setWifiOnlyDownloads(enabled) } },
                        onSetLoopVideos = { enabled -> scope.launch { repository.prefs.setLoopVideos(enabled) } },
                        onSaveAdvancedDownloader = { resolver, cookie ->
                            scope.launch {
                                repository.prefs.setCustomResolverUrl(resolver)
                                repository.prefs.setInstagramCookie(cookie)
                            }
                        },
                        onLoginAccount = { server, user, pass ->
                            repository.loginAndSync(server, user, pass)
                        },
                        onRegisterAccount = { server, user, pass, invite ->
                            repository.registerAndSync(server, user, pass, invite)
                        },
                        onSyncNow = { repository.syncWithCloud() },
                        onLogoutAccount = { repository.logoutAccount() },
                        onCalculateStorageBytes = { repository.calculateOfflineStorageBytes() },
                        onClearAllOfflineFiles = { repository.clearAllOfflineFiles() },
                        onExportBackupJson = { repository.exportBackupJson() },
                        onImportBackupOrHtml = { repository.importCollectionsFromFile(it) }
                    )
                }
            }
        }
    }
}

private data class BottomNavTab(
    val route: String,
    val label: String,
    val icon: ImageVector,
    val badgeCount: Int = 0
)

@Composable
private fun KhsBottomNavBar(
    currentRoute: String,
    offlineBadgeCount: Int,
    onSelectRoute: (String) -> Unit
) {
    val isDark = LocalKhsSemantics.current.isDark
    val tabs = listOf(
        BottomNavTab(Routes.HOME, "کالکشن‌ها", Icons.Rounded.FolderCopy),
        BottomNavTab(Routes.OFFLINE, "آفلاین‌ها", Icons.Rounded.OfflinePin, offlineBadgeCount),
        BottomNavTab(Routes.SETTINGS, "تنظیمات", Icons.Rounded.Settings)
    )

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.background)
            .navigationBarsPadding()
            .padding(horizontal = 16.dp, vertical = 10.dp)
    ) {
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(28.dp),
            color = if (isDark) Color(0xFF1C1E1A) else Khs.Ink,
            border = BorderStroke(
                width = 1.dp,
                color = if (isDark) Color(0xFF343830) else Color(0xFF282A25)
            ),
            shadowElevation = 6.dp
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(6.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                tabs.forEach { tab ->
                    val selected = currentRoute == tab.route
                    val itemBg = if (selected) Khs.Lime else Color.Transparent
                    val itemFg = if (selected) Khs.Ink else Color(0xFFCED3C9)

                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(22.dp))
                            .background(itemBg)
                            .clickable { onSelectRoute(tab.route) }
                            .padding(horizontal = 10.dp, vertical = 11.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = tab.icon,
                            contentDescription = tab.label,
                            tint = itemFg,
                            modifier = Modifier.size(20.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = tab.label,
                            style = MaterialTheme.typography.labelLarge.copy(
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                            ),
                            color = itemFg,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        if (tab.badgeCount > 0) {
                            Spacer(Modifier.width(5.dp))
                            Box(
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(if (selected) Khs.Ink else Color(0xFF2D302A))
                                    .padding(horizontal = 6.dp, vertical = 1.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = if (tab.badgeCount > 99) "99+" else tab.badgeCount.toString(),
                                    style = TextStyle(
                                        fontFamily = InterFont,
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = Khs.Lime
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
