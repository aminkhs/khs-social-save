using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using KhsSaveWindows.Models;
using KhsSaveWindows.Services;
using KhsSaveWindows.Views;
using Microsoft.Win32;

namespace KhsSaveWindows;

public partial class MainWindow : Window
{
    private readonly PortableStore _store = new();
    private readonly MediaExtractorAndDownloader _downloader = new();
    private readonly CloudSyncService _sync = new();
    private readonly DispatcherTimer _toastTimer = new() { Interval = TimeSpan.FromSeconds(3) };

    private string _activeNav = "collections"; // collections | offline | settings
    private string _selectedColSyncId = "ALL";
    private string _itemFilter = "all"; // all | offline | youtube
    private bool _isTimelineMode;
    private bool _newestFirst = true;
    private MediaElement? _activeInlinePlayer;

    // Modal editing state
    private CollectionModel? _editingCollection;
    private string _chosenColColor = "mint";
    private SavedItemModel? _detailItem;
    private int _detailSlideIndex;

    private static readonly (string Key, string Label, string LightBg, string LightFg, string DarkBg, string DarkFg, string Swatch)[] ColorPresets =
    [
        ("mint", "نعنایی", "#C9EDCF", "#163C26", "#1E3A28", "#C9EDCF", "#C9EDCF"),
        ("butter", "کره‌ای", "#F8E58D", "#514116", "#3D3315", "#F8E58D", "#F8E58D"),
        ("sky", "آسمانی", "#B9DDF5", "#173C57", "#1B3345", "#B9DDF5", "#B9DDF5"),
        ("lilac", "یاسی", "#DED3F7", "#443567", "#31264A", "#DED3F7", "#DED3F7"),
        ("neutral", "سفید", "#FFFFFF", "#161715", "#1C1E1A", "#F7F8F5", "#E8E9E4"),
        ("dark", "تیره", "#161715", "#D4FA56", "#272A23", "#D4FA56", "#161715")
    ];

    public MainWindow()
    {
        InitializeComponent();
        App.ApplyKhsTheme(_store.Db.Settings.DarkTheme);
        _toastTimer.Tick += (_, _) => { _toastTimer.Stop(); ToastBanner.Visibility = Visibility.Collapsed; };

        Loaded += async (_, _) =>
        {
            RefreshAll();
            if (_store.Db.Settings.IsLoggedIn)
            {
                await RunSyncAsync(silent: true);
            }
        };
    }

    private void Window_PreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.V && Keyboard.Modifiers == ModifierKeys.Control)
        {
            if (Keyboard.FocusedElement is TextBox || Keyboard.FocusedElement is PasswordBox) return;
            if (ModalAddLink.Visibility == Visibility.Visible || ModalCollection.Visibility == Visibility.Visible || ModalItemDetail.Visibility == Visibility.Visible) return;
            try
            {
                if (Clipboard.ContainsText() && UrlParser.Parse(Clipboard.GetText()) is { } p && (p.IsInstagram || p.IsYouTube))
                {
                    OpenAddLink_Click(this, new RoutedEventArgs());
                    e.Handled = true;
                }
            }
            catch { }
        }
        else if (e.Key == Key.Escape)
        {
            CloseModals_Click(this, new RoutedEventArgs());
        }
    }

    private void ShowToast(string msg)
    {
        ToastText.Text = msg;
        ToastBanner.Visibility = Visibility.Visible;
        _toastTimer.Stop();
        _toastTimer.Start();
    }

    private static SolidColorBrush BrushFromHex(string hex) =>
        new((Color)ColorConverter.ConvertFromString(hex));

    private void RefreshAll()
    {
        var cols = _store.ActiveCollections();
        var items = _store.ActiveItems();
        var offlineItems = items.Where(i => i.IsOfflineReady).ToList();
        var s = _store.Db.Settings;

        SidebarStatsText.Text = $"{items.Count} سیو • {offlineItems.Count} آفلاین";
        HeroStatSaves.Text = items.Count.ToString();
        HeroStatOffline.Text = offlineItems.Count.ToString();

        if (s.IsLoggedIn)
        {
            SidebarSyncText.Text = $"@{s.AuthUsername} • متصل به سرور";
            SidebarSyncText.Foreground = BrushFromHex("#D4FA56");
            QuickSyncBtn.Visibility = Visibility.Visible;
        }
        else
        {
            SidebarSyncText.Text = _store.IsPortableMode ? "حالت پورتابل (بدون اکانت)" : "حالت آفلاین (بدون اکانت)";
            SidebarSyncText.Foreground = BrushFromHex("#BAC0B5");
            QuickSyncBtn.Visibility = Visibility.Collapsed;
        }

        NavCollectionsBtn.Style = (Style)FindResource(_activeNav == "collections" ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        NavOfflineBtn.Style = (Style)FindResource(_activeNav == "offline" ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        NavSettingsBtn.Style = (Style)FindResource(_activeNav == "settings" ? "KhsPrimaryBtn" : "KhsOutlineBtn");

        ViewCollections.Visibility = _activeNav == "collections" ? Visibility.Visible : Visibility.Collapsed;
        ViewOffline.Visibility = _activeNav == "offline" ? Visibility.Visible : Visibility.Collapsed;
        ViewSettings.Visibility = _activeNav == "settings" ? Visibility.Visible : Visibility.Collapsed;

        RenderSidebarFolders(cols, items);
        if (_activeNav == "collections") RenderCollectionsWorkspace(cols, items);
        if (_activeNav == "offline") RenderOfflineList(cols, offlineItems);
        if (_activeNav == "settings") RenderSettingsView();
    }

    private void RenderSidebarFolders(List<CollectionModel> cols, List<SavedItemModel> items)
    {
        SidebarFoldersPanel.Children.Clear();

        SidebarFoldersPanel.Children.Add(MakeSidebarFolderButton("همه ذخیره‌ها", items.Count, "dark", _selectedColSyncId == "ALL", () =>
        {
            _selectedColSyncId = "ALL";
            _activeNav = "collections";
            RefreshAll();
        }));

        foreach (var col in cols)
        {
            var count = items.Count(i => i.CollectionSyncId == col.SyncId);
            SidebarFoldersPanel.Children.Add(MakeSidebarFolderButton(col.Name, count, col.ColorKey, _selectedColSyncId == col.SyncId, () =>
            {
                _selectedColSyncId = col.SyncId;
                _activeNav = "collections";
                RefreshAll();
            }));
        }
    }

    private Button MakeSidebarFolderButton(string name, int count, string colorKey, bool selected, Action onClick)
    {
        var preset = ColorPresets.FirstOrDefault(p => p.Key == colorKey);
        if (string.IsNullOrEmpty(preset.Key)) preset = ColorPresets[0];

        var panel = new DockPanel { LastChildFill = true };
        var dot = new Border
        {
            Width = 12,
            Height = 12,
            CornerRadius = new CornerRadius(4),
            Background = BrushFromHex(preset.Swatch),
            BorderBrush = BrushFromHex("#161715"),
            BorderThickness = new Thickness(1),
            Margin = new Thickness(0, 0, 10, 0),
            VerticalAlignment = VerticalAlignment.Center
        };
        DockPanel.SetDock(dot, Dock.Left);

        var countText = new TextBlock
        {
            Text = count.ToString(),
            FontSize = 12,
            FontWeight = FontWeights.Bold,
            Opacity = 0.78,
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(8, 0, 0, 0)
        };
        DockPanel.SetDock(countText, Dock.Right);

        var title = new TextBlock
        {
            Text = name,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center,
            FontSize = 13.5,
            FontWeight = selected ? FontWeights.Bold : FontWeights.Medium
        };

        panel.Children.Add(dot);
        panel.Children.Add(countText);
        panel.Children.Add(title);

        var btn = new Button
        {
            Content = panel,
            Style = (Style)FindResource(selected ? "KhsPrimaryBtn" : "KhsOutlineBtn"),
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Margin = new Thickness(0, 0, 0, 7),
            Padding = new Thickness(14, 9, 14, 9)
        };
        btn.Click += (_, _) => onClick();
        return btn;
    }

    private void RenderCollectionsWorkspace(List<CollectionModel> cols, List<SavedItemModel> allItems)
    {
        var activeCol = cols.FirstOrDefault(c => c.SyncId == _selectedColSyncId);
        ActiveFolderTitle.Text = activeCol?.Name ?? "همه ذخیره‌ها";
        EditFolderBtn.Visibility = activeCol != null ? Visibility.Visible : Visibility.Collapsed;
        DeleteFolderBtn.Visibility = (activeCol != null && !activeCol.IsDefault) ? Visibility.Visible : Visibility.Collapsed;

        var q = SearchBox.Text.Trim();
        SearchPlaceholder.Visibility = string.IsNullOrEmpty(q) ? Visibility.Visible : Visibility.Collapsed;

        FilterAllBtn.Style = (Style)FindResource(_itemFilter == "all" ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        FilterOfflineBtn.Style = (Style)FindResource(_itemFilter == "offline" ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        FilterYoutubeBtn.Style = (Style)FindResource(_itemFilter == "youtube" ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        SortOrderBtn.Content = _newestFirst ? "جدیدترین ↓" : "قدیمی‌ترین ↑";
        ViewModeBtn.Content = _isTimelineMode ? "نمایش شبکه‌ای" : "تایم‌لاین فید";
        ViewModeBtn.Style = (Style)FindResource(_isTimelineMode ? "KhsPrimaryBtn" : "KhsDarkBtn");

        // Stop any running inline timeline player before re-rendering
        if (_activeInlinePlayer != null)
        {
            try { _activeInlinePlayer.Stop(); _activeInlinePlayer.Close(); } catch { }
            _activeInlinePlayer = null;
        }

        // Pinned Posts Strip ABOVE Folders (when on Home view & not searching)
        var pinned = _store.PinnedItems();
        var showHomeTop = _selectedColSyncId == "ALL" && string.IsNullOrEmpty(q);
        PinnedSection.Visibility = (showHomeTop && pinned.Count > 0) ? Visibility.Visible : Visibility.Collapsed;
        if (showHomeTop && pinned.Count > 0)
        {
            RenderPinnedStrip(pinned, cols);
        }

        // Pastel KHS Folder Cards on Home (when viewing ALL saves and not typing a search)
        var showFoldersStrip = showHomeTop && !_isTimelineMode;
        HomeFoldersSection.Visibility = showFoldersStrip ? Visibility.Visible : Visibility.Collapsed;
        if (showFoldersStrip)
        {
            RenderHomePastelFolders(cols, allItems);
        }

        var filteredQuery = allItems.Where(i =>
        {
            if (_selectedColSyncId != "ALL" && i.CollectionSyncId != _selectedColSyncId) return false;
            if (_itemFilter == "offline" && !i.IsOfflineReady) return false;
            if (_itemFilter == "youtube" && !i.IsYouTube) return false;
            if (!string.IsNullOrEmpty(q))
            {
                return i.Title.Contains(q, StringComparison.OrdinalIgnoreCase)
                       || i.Caption.Contains(q, StringComparison.OrdinalIgnoreCase)
                       || i.AuthorUsername.Contains(q, StringComparison.OrdinalIgnoreCase)
                       || i.CanonicalUrl.Contains(q, StringComparison.OrdinalIgnoreCase);
            }
            return true;
        });
        var filtered = (_newestFirst ? filteredQuery.OrderByDescending(i => i.SavedAt) : filteredQuery.OrderBy(i => i.SavedAt)).ToList();

        ActiveFolderSubtitle.Text = $"{filtered.Count} ذخیره • {filtered.Count(x => x.IsOfflineReady)} فایل آماده پخش آفلاین";
        ItemsSectionHeading.Text = _isTimelineMode
            ? (activeCol != null ? $"تایم‌لاین «{activeCol.Name}» ({filtered.Count})" : $"تایم‌لاین همه ذخیره‌ها ({filtered.Count})")
            : (activeCol != null ? $"موارد داخل «{activeCol.Name}» ({filtered.Count})" : $"همه ذخیره‌ها ({filtered.Count})");

        ItemsWrapPanel.Children.Clear();
        TimelineFeedPanel.Children.Clear();
        EmptyStateCard.Visibility = filtered.Count == 0 ? Visibility.Visible : Visibility.Collapsed;

        var colBySync = cols.ToDictionary(c => c.SyncId, c => c.Name);
        if (_isTimelineMode)
        {
            ItemsWrapPanel.Visibility = Visibility.Collapsed;
            TimelineFeedPanel.Visibility = Visibility.Visible;
            foreach (var item in filtered)
            {
                TimelineFeedPanel.Children.Add(BuildTimelineCard(item, colBySync));
            }
        }
        else
        {
            TimelineFeedPanel.Visibility = Visibility.Collapsed;
            ItemsWrapPanel.Visibility = Visibility.Visible;
            foreach (var item in filtered)
            {
                ItemsWrapPanel.Children.Add(BuildItemCard(item, colBySync));
            }
        }
    }

    private void RenderPinnedStrip(List<SavedItemModel> pinned, List<CollectionModel> cols)
    {
        PinnedSectionHeading.Text = $"پین‌شده‌ها ({pinned.Count}/3)";
        PinnedWrapPanel.Children.Clear();
        var colBySync = cols.ToDictionary(c => c.SyncId, c => c.Name);

        foreach (var item in pinned)
        {
            var card = new Border
            {
                Width = 286,
                Background = (Brush)FindResource("KhsSurface"),
                BorderBrush = BrushFromHex("#D4FA56"),
                BorderThickness = new Thickness(2),
                CornerRadius = new CornerRadius(18),
                Padding = new Thickness(12),
                Margin = new Thickness(0, 0, 12, 10),
                Cursor = Cursors.Hand
            };

            var dock = new DockPanel();
            var unpinBtn = new Button
            {
                Content = "×",
                Style = (Style)FindResource("KhsSmallOutlineBtn"),
                Padding = new Thickness(8, 3, 8, 3),
                MinHeight = 26,
                ToolTip = "برداشتن از پین",
                VerticalAlignment = VerticalAlignment.Top
            };
            unpinBtn.Click += async (s, ev) =>
            {
                ev.Handled = true;
                await HandleTogglePinAsync(item);
            };
            DockPanel.SetDock(unpinBtn, Dock.Right);

            var info = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };
            var colName = item.CollectionSyncId != null && colBySync.TryGetValue(item.CollectionSyncId, out var cn) ? cn : "عمومی";
            info.Children.Add(new TextBlock
            {
                Text = $"📌 {colName} • {(item.IsOfflineReady ? "آفلاین" : item.PostTypeLabelFa)}",
                FontSize = 11,
                FontWeight = FontWeights.SemiBold,
                Foreground = (Brush)FindResource("KhsMuted")
            });
            info.Children.Add(new TextBlock
            {
                Text = item.DisplayTitle,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 3, 0, 0)
            });

            dock.Children.Add(unpinBtn);
            dock.Children.Add(info);
            card.Child = dock;
            card.MouseLeftButtonUp += (_, _) =>
            {
                if (item.IsOfflineReady) OpenOfflinePlayer(item);
                else OpenItemDetail(item);
            };
            PinnedWrapPanel.Children.Add(card);
        }
    }

    private UIElement BuildTimelineCard(SavedItemModel item, Dictionary<string, string> colNames)
    {
        var card = new Border
        {
            Background = (Brush)FindResource("KhsSurface"),
            BorderBrush = (Brush)FindResource("KhsBorder"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(24),
            Margin = new Thickness(0, 0, 0, 20),
            ClipToBounds = true
        };

        var root = new StackPanel();

        // Feed Header
        var header = new DockPanel { Margin = new Thickness(18, 14, 18, 12) };
        var pinBtn = new Button
        {
            Content = item.IsPinned ? "📌 پین‌شده" : "پین",
            Style = (Style)FindResource(item.IsPinned ? "KhsSmallPrimaryBtn" : "KhsSmallOutlineBtn")
        };
        pinBtn.Click += async (_, _) => await HandleTogglePinAsync(item);
        DockPanel.SetDock(pinBtn, Dock.Right);

        var colLabel = item.CollectionSyncId != null && colNames.TryGetValue(item.CollectionSyncId, out var cn) ? cn : "عمومی";
        var dt = DateTimeOffset.FromUnixTimeMilliseconds(item.SavedAt).ToLocalTime().ToString("yyyy/MM/dd • HH:mm");
        var metaStack = new StackPanel();
        metaStack.Children.Add(new TextBlock
        {
            Text = string.IsNullOrWhiteSpace(item.AuthorUsername)
                ? item.PostTypeLabelFa
                : (item.IsYouTube ? item.AuthorUsername : $"@{item.AuthorUsername}"),
            FontSize = 14.5,
            FontWeight = FontWeights.ExtraBold
        });
        metaStack.Children.Add(new TextBlock
        {
            Text = $"{dt}  •  {colLabel}  •  {item.PostType}",
            FontSize = 11.5,
            Foreground = (Brush)FindResource("KhsMuted")
        });

        header.Children.Add(pinBtn);
        header.Children.Add(metaStack);
        root.Children.Add(header);

        // Media Stage (Inline Video Player for Offline Videos!)
        var fullMediaPath = _store.ResolvePath(item.LocalMediaRelPath);
        var hasOfflineVideo = item.IsOfflineReady && item.IsVideo && fullMediaPath != null && File.Exists(fullMediaPath);

        var mediaBox = new Grid
        {
            Height = item.PostType == "YOUTUBE" ? 340 : 460,
            Background = BrushFromHex("#10110F"),
            ClipToBounds = true
        };

        if (hasOfflineVideo)
        {
            var inlinePlayer = new MediaElement
            {
                Source = new Uri(fullMediaPath!),
                LoadedBehavior = MediaState.Manual,
                UnloadedBehavior = MediaState.Stop,
                Stretch = Stretch.Uniform,
                Volume = 0.85
            };
            bool playing = false;
            bool muted = false;

            inlinePlayer.MediaEnded += (_, _) =>
            {
                inlinePlayer.Position = TimeSpan.Zero;
                inlinePlayer.Play();
            };

            // Static thumbnail overlay shown before pressing Play
            var thumbOverlay = new Grid();
            var localThumb = _store.ResolvePath(item.LocalThumbnailRelPath);
            if (localThumb != null && File.Exists(localThumb))
            {
                try
                {
                    var bmp = new BitmapImage();
                    bmp.BeginInit(); bmp.CacheOption = BitmapCacheOption.OnLoad; bmp.UriSource = new Uri(localThumb); bmp.EndInit();
                    thumbOverlay.Children.Add(new Image { Source = bmp, Stretch = Stretch.UniformToFill });
                }
                catch { }
            }

            var playOverlayBtn = new Button
            {
                Content = "▶ پخش در فید",
                Style = (Style)FindResource("KhsPrimaryBtn"),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Padding = new Thickness(20, 11, 20, 11)
            };

            var controlsBar = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(12),
                Visibility = Visibility.Collapsed
            };
            var pauseBtn = new Button { Content = "توقف", Style = (Style)FindResource("KhsSmallPrimaryBtn"), Margin = new Thickness(0, 0, 6, 0) };
            var muteBtn = new Button { Content = "بی‌صدا", Style = (Style)FindResource("KhsSmallOutlineBtn"), Background = BrushFromHex("#CC161715"), Foreground = Brushes.White, Margin = new Thickness(0, 0, 6, 0) };
            var fullBtn = new Button { Content = "تمام صفحه", Style = (Style)FindResource("KhsSmallOutlineBtn"), Background = BrushFromHex("#CC161715"), Foreground = Brushes.White };

            void StartInlinePlay()
            {
                if (_activeInlinePlayer != null && _activeInlinePlayer != inlinePlayer)
                {
                    try { _activeInlinePlayer.Pause(); } catch { }
                }
                _activeInlinePlayer = inlinePlayer;
                thumbOverlay.Visibility = Visibility.Collapsed;
                playOverlayBtn.Visibility = Visibility.Collapsed;
                controlsBar.Visibility = Visibility.Visible;
                inlinePlayer.Play();
                playing = true;
                pauseBtn.Content = "توقف";
            }

            playOverlayBtn.Click += (_, _) => StartInlinePlay();
            pauseBtn.Click += (_, _) =>
            {
                if (playing) { inlinePlayer.Pause(); playing = false; pauseBtn.Content = "ادامه پخش"; }
                else StartInlinePlay();
            };
            muteBtn.Click += (_, _) =>
            {
                muted = !muted;
                inlinePlayer.Volume = muted ? 0 : 0.85;
                muteBtn.Content = muted ? "صدا دار" : "بی‌صدا";
            };
            fullBtn.Click += (_, _) =>
            {
                inlinePlayer.Pause(); playing = false; pauseBtn.Content = "ادامه پخش";
                OpenOfflinePlayer(item);
            };

            controlsBar.Children.Add(pauseBtn);
            controlsBar.Children.Add(muteBtn);
            controlsBar.Children.Add(fullBtn);

            mediaBox.Children.Add(inlinePlayer);
            mediaBox.Children.Add(thumbOverlay);
            mediaBox.Children.Add(playOverlayBtn);
            mediaBox.Children.Add(controlsBar);

            var offTag = new Border
            {
                Background = BrushFromHex("#C9EDCF"),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(10, 4, 10, 4),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(12)
            };
            offTag.Child = new TextBlock { Text = $"آفلاین • {FormatHelpers.FormatBytes(item.FileSizeBytes)}", Foreground = BrushFromHex("#163C26"), FontSize = 11, FontWeight = FontWeights.Bold };
            mediaBox.Children.Add(offTag);
        }
        else
        {
            var localThumb = _store.ResolvePath(item.LocalThumbnailRelPath);
            if (localThumb != null && File.Exists(localThumb))
            {
                try
                {
                    var bmp = new BitmapImage();
                    bmp.BeginInit(); bmp.CacheOption = BitmapCacheOption.OnLoad; bmp.UriSource = new Uri(localThumb); bmp.EndInit();
                    mediaBox.Children.Add(new Image { Source = bmp, Stretch = Stretch.Uniform });
                }
                catch { }
            }
            else
            {
                mediaBox.Children.Add(new TextBlock
                {
                    Text = item.IsYouTube ? "▶ YouTube Video" : item.IsTwitter ? "𝕏 X (Twitter)" : "◉ Instagram Post",
                    Foreground = BrushFromHex("#D4FA56"),
                    FontSize = 18,
                    FontWeight = FontWeights.Bold,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            if (!item.IsOfflineReady && item.DownloadStatus == "DOWNLOADING")
            {
                var dlStatusBadge = new Border
                {
                    Background = BrushFromHex("#D4FA56"),
                    CornerRadius = new CornerRadius(10),
                    Padding = new Thickness(14, 7, 14, 7),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Bottom,
                    Margin = new Thickness(14)
                };
                var ytTag = item.IsYouTube ? $" با کیفیت {_store.Db.Settings.YouTubeDownloadingLabelFa}" : "";
                dlStatusBadge.Child = new TextBlock
                {
                    Text = $"در حال دانلود{ytTag} ({item.DownloadProgress}%)...",
                    Foreground = BrushFromHex("#161715"),
                    FontSize = 12,
                    FontWeight = FontWeights.Bold
                };
                mediaBox.Children.Add(dlStatusBadge);
            }
            else if (!item.IsOfflineReady)
            {
                var dlBtn = new Button
                {
                    Content = item.IsYouTube
                        ? $"دانلود آفلاین ({_store.Db.Settings.YouTubeDownloadingLabelFa})"
                        : "دانلود برای پخش آفلاین در فید",
                    Style = (Style)FindResource("KhsPrimaryBtn"),
                    HorizontalAlignment = HorizontalAlignment.Left,
                    VerticalAlignment = VerticalAlignment.Bottom,
                    Margin = new Thickness(14)
                };
                dlBtn.Click += async (_, _) => await StartDownloadAsync(item);
                mediaBox.Children.Add(dlBtn);
            }
        }

        root.Children.Add(mediaBox);

        // Feed Footer (Caption + Actions)
        var footer = new StackPanel { Margin = new Thickness(18, 14, 18, 16) };
        if (!string.IsNullOrWhiteSpace(item.Title))
        {
            footer.Children.Add(new TextBlock { Text = item.Title, FontSize = 15.5, FontWeight = FontWeights.Bold, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 4) });
        }
        if (!string.IsNullOrWhiteSpace(item.Caption))
        {
            footer.Children.Add(new TextBlock { Text = item.Caption, FontSize = 13.5, Foreground = (Brush)FindResource("KhsMuted"), TextWrapping = TextWrapping.Wrap, MaxHeight = 120, Margin = new Thickness(0, 0, 0, 10) });
        }

        var row = new WrapPanel();
        var detBtn = new Button { Content = "جزئیات و انتقال", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 8, 0) };
        detBtn.Click += (_, _) => OpenItemDetail(item);
        var linkBtn = new Button { Content = item.IsYouTube ? "باز کردن در یوتیوب" : "باز کردن در اینستاگرام", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 8, 0) };
        linkBtn.Click += (_, _) => { try { Process.Start(new ProcessStartInfo(item.CanonicalUrl) { UseShellExecute = true }); } catch { } };
        var copyBtn = new Button { Content = "کپی لینک", Style = (Style)FindResource("KhsSmallOutlineBtn") };
        copyBtn.Click += (_, _) => { Clipboard.SetText(item.CanonicalUrl); ShowToast("لینک کپی شد"); };

        row.Children.Add(detBtn);
        row.Children.Add(linkBtn);
        row.Children.Add(copyBtn);
        footer.Children.Add(row);

        root.Children.Add(footer);
        card.Child = root;
        return card;
    }

    private void RenderHomePastelFolders(List<CollectionModel> cols, List<SavedItemModel> allItems)
    {
        HomeFoldersWrap.Children.Clear();
        var isDark = _store.Db.Settings.DarkTheme;

        foreach (var col in cols)
        {
            var preset = ColorPresets.FirstOrDefault(p => p.Key == col.ColorKey);
            if (string.IsNullOrEmpty(preset.Key)) preset = ColorPresets[0];

            var bg = BrushFromHex(isDark ? preset.DarkBg : preset.LightBg);
            var fg = BrushFromHex(isDark ? preset.DarkFg : preset.LightFg);
            var colItems = allItems.Where(i => i.CollectionSyncId == col.SyncId).ToList();
            var offCount = colItems.Count(i => i.IsOfflineReady);

            var card = new Border
            {
                Width = 210,
                Background = bg,
                BorderBrush = col.ColorKey == "neutral" ? (Brush)FindResource("KhsBorder") : Brushes.Transparent,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(22),
                Padding = new Thickness(16),
                Margin = new Thickness(0, 0, 12, 12),
                Cursor = Cursors.Hand
            };

            var stack = new StackPanel();
            var topRow = new DockPanel { Margin = new Thickness(0, 0, 0, 14) };
            var countPill = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(30, 0, 0, 0)),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(9, 3, 9, 3)
            };
            countPill.Child = new TextBlock { Text = $"{colItems.Count} سیو", Foreground = fg, FontSize = 11.5, FontWeight = FontWeights.Bold };
            DockPanel.SetDock(countPill, Dock.Left);

            var editMini = new Button
            {
                Content = "ویرایش",
                FontSize = 11,
                Foreground = fg,
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Cursor = Cursors.Hand,
                Padding = new Thickness(6, 2, 6, 2)
            };
            editMini.Click += (s, ev) =>
            {
                ev.Handled = true;
                OpenCollectionModal(col);
            };
            DockPanel.SetDock(editMini, Dock.Right);
            topRow.Children.Add(countPill);
            topRow.Children.Add(editMini);

            stack.Children.Add(topRow);
            stack.Children.Add(new TextBlock
            {
                Text = col.Name,
                Foreground = fg,
                FontSize = 16,
                FontWeight = FontWeights.ExtraBold,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            stack.Children.Add(new TextBlock
            {
                Text = offCount > 0 ? $"{offCount} ویدیو آفلاین آماده پخش" : "برای باز کردن کلیک کن",
                Foreground = fg,
                Opacity = 0.78,
                FontSize = 11.5,
                Margin = new Thickness(0, 4, 0, 0)
            });

            card.Child = stack;
            card.MouseLeftButtonUp += (_, _) =>
            {
                _selectedColSyncId = col.SyncId;
                RefreshAll();
            };

            HomeFoldersWrap.Children.Add(card);
        }
    }

    private UIElement BuildItemCard(SavedItemModel item, Dictionary<string, string> colNames)
    {
        var card = new Border
        {
            Width = 286,
            Background = (Brush)FindResource("KhsSurface"),
            BorderBrush = (Brush)FindResource("KhsBorder"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(22),
            Margin = new Thickness(0, 0, 14, 14),
            ClipToBounds = true
        };

        var root = new StackPanel();

        // Thumbnail preview (clickable to open Detail Modal or Play!)
        var thumbGrid = new Grid
        {
            Height = 158,
            Background = BrushFromHex("#1A1C18"),
            Cursor = Cursors.Hand
        };
        thumbGrid.MouseLeftButtonUp += (_, _) =>
        {
            if (item.IsOfflineReady) OpenOfflinePlayer(item);
            else OpenItemDetail(item);
        };

        var localThumb = _store.ResolvePath(item.LocalThumbnailRelPath);
        if (localThumb != null && File.Exists(localThumb))
        {
            try
            {
                var bmp = new BitmapImage();
                bmp.BeginInit();
                bmp.CacheOption = BitmapCacheOption.OnLoad;
                bmp.UriSource = new Uri(localThumb);
                bmp.EndInit();
                thumbGrid.Children.Add(new Image { Source = bmp, Stretch = Stretch.UniformToFill });
            }
            catch { }
        }
        else
        {
            thumbGrid.Children.Add(new TextBlock
            {
                Text = item.IsYouTube ? "▶ YouTube" : item.IsTwitter ? "𝕏 X (Twitter)" : "◉ Instagram",
                Foreground = BrushFromHex("#D4FA56"),
                FontWeight = FontWeights.Bold,
                FontSize = 15,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });
        }

        // Play indicator on offline videos
        if (item.IsOfflineReady && item.IsVideo)
        {
            var playCircle = new Border
            {
                Width = 44,
                Height = 44,
                CornerRadius = new CornerRadius(14),
                Background = BrushFromHex("#E6D4FA56"),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            playCircle.Child = new TextBlock
            {
                Text = "▶",
                Foreground = BrushFromHex("#161715"),
                FontSize = 18,
                FontWeight = FontWeights.ExtraBold,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            thumbGrid.Children.Add(playCircle);
        }

        // Type badge (clean rounded rectangle!)
        var typeBadge = new Border
        {
            Background = BrushFromHex("#CC161715"),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(9, 3, 9, 3),
            HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top,
            Margin = new Thickness(10)
        };
        typeBadge.Child = new TextBlock
        {
            Text = item.Slides.Count > 1 ? $"{item.Slides.Count} اسلاید" : item.PostType,
            Foreground = item.Slides.Count > 1 ? BrushFromHex("#D4FA56") : Brushes.White,
            FontSize = 10.5,
            FontWeight = FontWeights.Bold
        };
        thumbGrid.Children.Add(typeBadge);

        // Status badge
        if (item.IsOfflineReady)
        {
            var offBadge = new Border
            {
                Background = BrushFromHex("#C9EDCF"),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(9, 3, 9, 3),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(10)
            };
            offBadge.Child = new TextBlock
            {
                Text = $"آفلاین • {FormatHelpers.FormatBytes(item.FileSizeBytes)}",
                Foreground = BrushFromHex("#163C26"),
                FontSize = 10.5,
                FontWeight = FontWeights.Bold
            };
            thumbGrid.Children.Add(offBadge);
        }
        else if (item.DownloadStatus == "DOWNLOADING")
        {
            var progBadge = new Border
            {
                Background = BrushFromHex("#D4FA56"),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(9, 3, 9, 3),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(10)
            };
            progBadge.Child = new TextBlock
            {
                Text = item.IsYouTube
                    ? $"دانلود {_store.Db.Settings.YouTubeDownloadingLabelFa} • {item.DownloadProgress}%"
                    : $"در حال دانلود {item.DownloadProgress}%",
                Foreground = BrushFromHex("#161715"),
                FontSize = 10.5,
                FontWeight = FontWeights.Bold
            };
            thumbGrid.Children.Add(progBadge);
        }

        root.Children.Add(thumbGrid);

        // Card Body
        var body = new StackPanel { Margin = new Thickness(14) };

        var colLabel = item.CollectionSyncId != null && colNames.TryGetValue(item.CollectionSyncId, out var cn) ? cn : "عمومی";
        body.Children.Add(new TextBlock
        {
            Text = colLabel,
            FontSize = 11,
            FontWeight = FontWeights.SemiBold,
            Foreground = (Brush)FindResource("KhsMuted"),
            Margin = new Thickness(0, 0, 0, 3)
        });

        body.Children.Add(new TextBlock
        {
            Text = item.DisplayTitle,
            FontSize = 14.5,
            FontWeight = FontWeights.Bold,
            TextTrimming = TextTrimming.CharacterEllipsis,
            MaxHeight = 44,
            TextWrapping = TextWrapping.Wrap
        });

        if (!string.IsNullOrWhiteSpace(item.AuthorUsername))
        {
            body.Children.Add(new TextBlock
            {
                Text = item.IsYouTube ? $"کانال: {item.AuthorUsername}" : $"@{item.AuthorUsername}",
                FontSize = 12,
                Foreground = (Brush)FindResource("KhsMuted"),
                Margin = new Thickness(0, 3, 0, 0)
            });
        }

        if (item.DownloadStatus == "FAILED" && !string.IsNullOrWhiteSpace(item.DownloadError))
        {
            body.Children.Add(new TextBlock
            {
                Text = item.DownloadError,
                FontSize = 11,
                Foreground = (Brush)FindResource("KhsError"),
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 0)
            });
        }

        // Crisp Rounded-Rectangle Action Buttons
        var actions = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };

        if (item.IsOfflineReady)
        {
            var playBtn = new Button { Content = "▶ پخش", Style = (Style)FindResource("KhsSmallPrimaryBtn"), Margin = new Thickness(0, 0, 6, 6) };
            playBtn.Click += (_, _) => OpenOfflinePlayer(item);
            actions.Children.Add(playBtn);
        }
        else if (item.DownloadStatus != "DOWNLOADING")
        {
            var dlBtn = new Button
            {
                Content = item.DownloadStatus == "FAILED" ? "تلاش مجدد" : "دانلود آفلاین",
                Style = (Style)FindResource("KhsSmallPrimaryBtn"),
                Margin = new Thickness(0, 0, 6, 6)
            };
            dlBtn.Click += async (_, _) => await StartDownloadAsync(item);
            actions.Children.Add(dlBtn);
        }

        var detailBtn = new Button { Content = "جزئیات / انتقال", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 6, 6) };
        detailBtn.Click += (_, _) => OpenItemDetail(item);
        actions.Children.Add(detailBtn);

        var pinCardBtn = new Button
        {
            Content = item.IsPinned ? "📌 پین‌شده" : "پین",
            Style = (Style)FindResource(item.IsPinned ? "KhsSmallPrimaryBtn" : "KhsSmallOutlineBtn"),
            Margin = new Thickness(0, 0, 6, 6)
        };
        pinCardBtn.Click += async (_, _) => await HandleTogglePinAsync(item);
        actions.Children.Add(pinCardBtn);

        var openBtn = new Button { Content = "لینک", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 6, 6) };
        openBtn.Click += (_, _) => { try { Process.Start(new ProcessStartInfo(item.CanonicalUrl) { UseShellExecute = true }); } catch { } };
        actions.Children.Add(openBtn);

        var copyBtn = new Button { Content = "کپی", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 0, 6) };
        copyBtn.Click += (_, _) => { Clipboard.SetText(item.CanonicalUrl); ShowToast("لینک کپی شد"); };
        actions.Children.Add(copyBtn);

        body.Children.Add(actions);
        root.Children.Add(body);
        card.Child = root;
        return card;
    }

    private void RenderOfflineList(List<CollectionModel> cols, List<SavedItemModel> offlineItems)
    {
        var totalBytes = _store.CalculateOfflineStorageBytes();
        OfflineHeaderCount.Text = $"{offlineItems.Count} فایل آماده پخش";
        OfflineHeaderSize.Text = $"فضای مصرفی پوشه پورتابل: {FormatHelpers.FormatBytes(totalBytes)}";

        OfflineListPanel.Children.Clear();
        if (offlineItems.Count == 0)
        {
            OfflineListPanel.Children.Add(new TextBlock
            {
                Text = "هنوز ویدیویی به‌صورت آفلاین دانلود نشده است.",
                Foreground = (Brush)FindResource("KhsMuted"),
                FontSize = 15,
                Margin = new Thickness(8, 20, 8, 0)
            });
            return;
        }

        var colBySync = cols.ToDictionary(c => c.SyncId, c => c.Name);
        foreach (var item in offlineItems)
        {
            var row = new Border
            {
                Background = (Brush)FindResource("KhsSurface"),
                BorderBrush = (Brush)FindResource("KhsBorder"),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(20),
                Padding = new Thickness(16),
                Margin = new Thickness(0, 0, 0, 10)
            };

            var dock = new DockPanel();
            var btns = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            DockPanel.SetDock(btns, Dock.Right);

            var play = new Button { Content = "▶ پخش", Style = (Style)FindResource("KhsSmallPrimaryBtn"), Margin = new Thickness(0, 0, 8, 0) };
            play.Click += (_, _) => OpenOfflinePlayer(item);

            var saveCopy = new Button { Content = "ذخیره کپی...", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 8, 0) };
            saveCopy.Click += (_, _) => ExportOfflineVideo(item);

            var folder = new Button { Content = "نمایش فایل", Style = (Style)FindResource("KhsSmallOutlineBtn"), Margin = new Thickness(0, 0, 8, 0) };
            folder.Click += (_, _) =>
            {
                var full = _store.ResolvePath(item.LocalMediaRelPath);
                if (full != null && File.Exists(full)) Process.Start("explorer.exe", $"/select,\"{full}\"");
            };

            var delOff = new Button { Content = "حذف آفلاین", Style = (Style)FindResource("KhsSmallOutlineBtn"), Foreground = (Brush)FindResource("KhsError") };
            delOff.Click += (_, _) =>
            {
                _store.DeleteOfflineFileOnly(item);
                RefreshAll();
                ShowToast("فایل آفلاین پاک شد (لینک حفظ شد)");
            };

            btns.Children.Add(play);
            btns.Children.Add(saveCopy);
            btns.Children.Add(folder);
            btns.Children.Add(delOff);

            var info = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            var colName = item.CollectionSyncId != null && colBySync.TryGetValue(item.CollectionSyncId, out var cn) ? cn : "عمومی";
            info.Children.Add(new TextBlock { Text = item.DisplayTitle, FontSize = 15, FontWeight = FontWeights.Bold, TextTrimming = TextTrimming.CharacterEllipsis });
            info.Children.Add(new TextBlock
            {
                Text = $"{colName} • {item.PostTypeLabelFa} • {FormatHelpers.FormatBytes(item.FileSizeBytes)}",
                FontSize = 12.5,
                Foreground = (Brush)FindResource("KhsMuted"),
                Margin = new Thickness(0, 3, 0, 0)
            });

            dock.Children.Add(btns);
            dock.Children.Add(info);
            row.Child = dock;
            OfflineListPanel.Children.Add(row);
        }
    }

    private void RenderSettingsView()
    {
        var s = _store.Db.Settings;
        SyncLoggedOutPanel.Visibility = s.IsLoggedIn ? Visibility.Collapsed : Visibility.Visible;
        SyncLoggedInPanel.Visibility = s.IsLoggedIn ? Visibility.Visible : Visibility.Collapsed;
        SyncBadgeLabel.Text = s.IsLoggedIn ? "متصل" : "اختیاری";

        if (s.IsLoggedIn)
        {
            LoggedInUserInfo.Text = $"حساب فعال: @{s.AuthUsername} ({s.SyncServerUrl})";
            LoggedInSyncStatus.Text = string.IsNullOrWhiteSpace(s.LastSyncStatus) ? "آماده همگام‌سازی" : s.LastSyncStatus;
        }
        else
        {
            LoginServerBox.Text = s.SyncServerUrl;
        }

        PortablePathText.Text = $"مسیر داده‌ها ({(_store.IsPortableMode ? "Portable" : "LocalAppData")}): {_store.DataDirectory}";
        ResolverUrlBox.Text = s.CustomResolverUrl;
        IgCookieBox.Text = s.InstagramCookie;

        var q = s.NormalizedYouTubeQuality;
        YtQual360Btn.Style = (Style)FindResource(q == 360 ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        YtQual720Btn.Style = (Style)FindResource(q == 720 ? "KhsPrimaryBtn" : "KhsOutlineBtn");
        YtQual1080Btn.Style = (Style)FindResource(q == 1080 ? "KhsPrimaryBtn" : "KhsOutlineBtn");
    }

    private void RenderColorSwatches()
    {
        ColSwatchesPanel.Children.Clear();
        foreach (var preset in ColorPresets)
        {
            var isSel = preset.Key == _chosenColColor;
            var btn = new Button
            {
                Width = 42,
                Height = 42,
                Margin = new Thickness(0, 0, 10, 0),
                Cursor = Cursors.Hand,
                ToolTip = preset.Label,
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Content = new Border
                {
                    Width = 38,
                    Height = 38,
                    CornerRadius = new CornerRadius(12),
                    Background = BrushFromHex(preset.Swatch),
                    BorderBrush = isSel ? BrushFromHex("#161715") : (Brush)FindResource("KhsBorder"),
                    BorderThickness = new Thickness(isSel ? 3 : 1),
                    Child = isSel ? new TextBlock
                    {
                        Text = "✓",
                        Foreground = preset.Key == "dark" ? BrushFromHex("#D4FA56") : BrushFromHex("#161715"),
                        FontWeight = FontWeights.ExtraBold,
                        FontSize = 15,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    } : null
                }
            };
            var key = preset.Key;
            btn.Click += (_, _) =>
            {
                _chosenColColor = key;
                RenderColorSwatches();
            };
            ColSwatchesPanel.Children.Add(btn);
        }
    }

    private void OpenCollectionModal(CollectionModel? editTarget)
    {
        _editingCollection = editTarget;
        ColModalTitle.Text = editTarget == null ? "ساخت کالکشن جدید" : "ویرایش کالکشن";
        ColModalConfirmBtn.Content = editTarget == null ? "ساخت کالکشن" : "ذخیره تغییرات";
        ColNameBox.Text = editTarget?.Name ?? "";
        _chosenColColor = editTarget?.ColorKey ?? "mint";
        RenderColorSwatches();
        ModalCollection.Visibility = Visibility.Visible;
        ColNameBox.Focus();
    }

    private void OpenItemDetail(SavedItemModel item)
    {
        _detailItem = item;
        _detailSlideIndex = 0;
        DetailTitleBox.Text = item.Title;
        DetailAuthorText.Text = string.IsNullOrWhiteSpace(item.AuthorUsername)
            ? item.PostTypeLabelFa
            : (item.IsYouTube ? $"کانال: {item.AuthorUsername}" : $"پیج: @{item.AuthorUsername}");
        DetailCaptionText.Text = string.IsNullOrWhiteSpace(item.Caption) ? "بدون توضیح اضافی" : item.Caption;
        DetailUrlText.Text = item.CanonicalUrl;

        DetailColCombo.Items.Clear();
        var cols = _store.ActiveCollections();
        int selIdx = 0;
        for (int i = 0; i < cols.Count; i++)
        {
            DetailColCombo.Items.Add(new ComboBoxItem { Content = cols[i].Name, Tag = cols[i].SyncId });
            if (cols[i].SyncId == item.CollectionSyncId) selIdx = i;
        }
        if (DetailColCombo.Items.Count > 0) DetailColCombo.SelectedIndex = selIdx;

        DetailPinBtn.Content = item.IsPinned ? "برداشتن از پین 📌" : "پین بالای کالکشن‌ها";
        DetailPlayBtn.Visibility = item.IsOfflineReady && item.IsVideo ? Visibility.Visible : Visibility.Collapsed;
        DetailExportBtn.Visibility = item.IsOfflineReady ? Visibility.Visible : Visibility.Collapsed;
        DetailDelOfflineBtn.Visibility = item.IsOfflineReady ? Visibility.Visible : Visibility.Collapsed;
        DetailDownloadBtn.Content = item.Slides.Count > 1
            ? $"دانلود همه {item.Slides.Count} اسلاید"
            : item.IsYouTube
                ? $"دانلود آفلاین ({_store.Db.Settings.YouTubeDownloadingLabelFa})"
                : "دانلود آفلاین";
        DetailDownloadBtn.Visibility = (item.IsOfflineReady && item.Slides.Count <= 1) ? Visibility.Collapsed : Visibility.Visible;

        RenderDetailCarousel();
        ModalItemDetail.Visibility = Visibility.Visible;

        // Auto-load slides/cover if this post doesn't have slides extracted yet
        if (item.Slides.Count == 0 && item.DownloadStatus != "DOWNLOADING")
        {
            _ = FetchAndRefreshDetailSlidesAsync(item);
        }
    }

    private async Task FetchAndRefreshDetailSlidesAsync(SavedItemModel item)
    {
        await _downloader.FetchMetadataOnlyAsync(item, _store);
        Dispatcher.Invoke(() =>
        {
            RefreshAll();
            if (_detailItem?.SyncId == item.SyncId && ModalItemDetail.Visibility == Visibility.Visible)
                RenderDetailCarousel();
        });
    }

    private async void RenderDetailCarousel()
    {
        var item = _detailItem;
        if (item == null) { DetailCarouselBox.Visibility = Visibility.Collapsed; return; }

        bool showBox = item.Slides.Count > 0 || !string.IsNullOrWhiteSpace(item.LocalThumbnailRelPath) || !string.IsNullOrWhiteSpace(item.RemoteThumbnailUrl);
        if (!showBox) { DetailCarouselBox.Visibility = Visibility.Collapsed; return; }

        DetailCarouselBox.Visibility = Visibility.Visible;
        int total = Math.Max(1, item.Slides.Count);
        _detailSlideIndex = Math.Clamp(_detailSlideIndex, 0, total - 1);
        var slide = item.Slides.Count > 0 ? item.Slides[_detailSlideIndex] : null;

        DetailSlideCounterText.Text = $"{_detailSlideIndex + 1} / {total}";
        DetailPrevSlideBtn.Visibility = total > 1 && _detailSlideIndex > 0 ? Visibility.Visible : Visibility.Collapsed;
        DetailNextSlideBtn.Visibility = total > 1 && _detailSlideIndex < total - 1 ? Visibility.Visible : Visibility.Collapsed;

        bool isDown = slide != null ? slide.IsDownloaded : item.IsOfflineReady;
        DetailSlideStatusText.Text = isDown ? "آفلاین ✓" : "آنلاین";
        DetailSlideStatusPill.Background = isDown ? BrushFromHex("#C9EDCF") : BrushFromHex("#2B2E28");
        DetailSlideStatusText.Foreground = isDown ? BrushFromHex("#163C26") : BrushFromHex("#CED3C9");

        if (total > 1)
        {
            int dlCount = item.DownloadedSlidesCount;
            DetailSlidesHintText.Text = $"پست اسلایدی ({total} اسلاید • {dlCount} آفلاین) — می‌توانید همه را یک‌جا یا هر اسلاید را جداگانه دانلود کنید.";
            DetailDownloadAllSlidesBtn.Visibility = dlCount < total ? Visibility.Visible : Visibility.Collapsed;
            DetailDownloadAllSlidesBtn.Content = dlCount > 0 ? $"دانلود بقیه ({total - dlCount} اسلاید)" : $"دانلود همه {total} اسلاید";
            DetailDownloadOneSlideBtn.Visibility = !isDown ? Visibility.Visible : Visibility.Collapsed;
            DetailDownloadOneSlideBtn.Content = $"دانلود اسلاید {_detailSlideIndex + 1}";
            DetailExportOneSlideBtn.Visibility = isDown ? Visibility.Visible : Visibility.Collapsed;
            DetailExportOneSlideBtn.Content = $"ذخیره کپی اسلاید {_detailSlideIndex + 1}...";
        }
        else
        {
            DetailSlidesHintText.Text = isDown ? "فایل آماده مشاهده آفلاین است." : "برای ذخیره آفلاین روی دکمه دانلود بزنید.";
            DetailDownloadAllSlidesBtn.Visibility = Visibility.Collapsed;
            DetailDownloadOneSlideBtn.Visibility = !isDown ? Visibility.Visible : Visibility.Collapsed;
            DetailDownloadOneSlideBtn.Content = "دانلود این فایل";
            DetailExportOneSlideBtn.Visibility = isDown ? Visibility.Visible : Visibility.Collapsed;
            DetailExportOneSlideBtn.Content = "ذخیره کپی فایل...";
        }

        // Load preview image (prefer local downloaded file, then local thumbnail, then remote with proper CDN Referer!)
        DetailSlideImage.Source = null;
        string? localImg = null;
        if (slide != null && slide.IsDownloaded && !slide.IsVideo)
            localImg = _store.ResolvePath(slide.LocalRelPath);
        else if (slide == null && !item.IsVideo && item.IsOfflineReady)
            localImg = _store.ResolvePath(item.LocalMediaRelPath);
        if (localImg == null && _detailSlideIndex == 0)
            localImg = _store.ResolvePath(item.LocalThumbnailRelPath);

        if (localImg != null && File.Exists(localImg))
        {
            try
            {
                var bmp = new BitmapImage();
                bmp.BeginInit(); bmp.CacheOption = BitmapCacheOption.OnLoad; bmp.UriSource = new Uri(localImg); bmp.EndInit();
                DetailSlideImage.Source = bmp;
                return;
            }
            catch { }
        }

        string? remotePreview = slide != null
            ? (slide.IsVideo ? slide.ThumbnailUrl : slide.RemoteUrl)
            : item.RemoteThumbnailUrl;
        if (!string.IsNullOrWhiteSpace(remotePreview))
        {
            var captureItem = item.SyncId;
            var captureIdx = _detailSlideIndex;
            var bytes = await _downloader.FetchImageBytesAsync(remotePreview);
            if (bytes != null && _detailItem?.SyncId == captureItem && _detailSlideIndex == captureIdx)
            {
                try
                {
                    using var ms = new MemoryStream(bytes);
                    var bmp = new BitmapImage();
                    bmp.BeginInit(); bmp.CacheOption = BitmapCacheOption.OnLoad; bmp.StreamSource = ms; bmp.EndInit(); bmp.Freeze();
                    DetailSlideImage.Source = bmp;
                }
                catch { }
            }
        }
    }

    private void DetailPrevSlide_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null || _detailSlideIndex <= 0) return;
        _detailSlideIndex--;
        RenderDetailCarousel();
    }

    private void DetailNextSlide_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null || _detailSlideIndex >= _detailItem.Slides.Count - 1) return;
        _detailSlideIndex++;
        RenderDetailCarousel();
    }

    private async void DetailDownloadAllSlides_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        var target = _detailItem;
        ShowToast($"دانلود همه {target.Slides.Count} اسلاید شروع شد...");
        var (_, msg) = await _downloader.DownloadItemAsync(target, _store, _ => Dispatcher.Invoke(RefreshAll), slideIndex: -1);
        RefreshAll();
        if (_detailItem?.SyncId == target.SyncId) RenderDetailCarousel();
        ShowToast(msg);
    }

    private async void DetailDownloadOneSlide_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        var target = _detailItem;
        int idx = target.Slides.Count > 0 ? _detailSlideIndex : -1;
        ShowToast(idx >= 0 ? $"در حال دانلود اسلاید {idx + 1}..." : "در حال دانلود...");
        var (_, msg) = await _downloader.DownloadItemAsync(target, _store, _ => Dispatcher.Invoke(RefreshAll), slideIndex: idx);
        RefreshAll();
        if (_detailItem?.SyncId == target.SyncId) RenderDetailCarousel();
        ShowToast(msg);
    }

    private void DetailExportOneSlide_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        var slide = _detailItem.Slides.Count > _detailSlideIndex ? _detailItem.Slides[_detailSlideIndex] : null;
        var full = slide != null ? _store.ResolvePath(slide.LocalRelPath) : _store.ResolvePath(_detailItem.LocalMediaRelPath);
        if (full == null || !File.Exists(full)) { ShowToast("ابتدا این اسلاید را دانلود کنید"); return; }
        var ext = Path.GetExtension(full);
        var dlg = new SaveFileDialog
        {
            FileName = $"KhsSave_{_detailItem.Shortcode ?? _detailItem.SyncId[..8]}_s{_detailSlideIndex + 1}{ext}",
            Filter = $"Media (*{ext})|*{ext}|All files (*.*)|*.*"
        };
        if (dlg.ShowDialog() == true)
        {
            File.Copy(full, dlg.FileName, overwrite: true);
            ShowToast("کپی اسلاید ذخیره شد");
        }
    }

    private void OpenOfflinePlayer(SavedItemModel item)
    {
        var full = _store.ResolvePath(item.LocalMediaRelPath);
        if (full == null || !File.Exists(full))
        {
            ShowToast("فایل آفلاین روی دیسک یافت نشد");
            return;
        }

        if (item.IsVideo)
        {
            var win = new VideoPlayerWindow(full, item.DisplayTitle) { Owner = this };
            win.Show();
        }
        else
        {
            try { Process.Start(new ProcessStartInfo(full) { UseShellExecute = true }); } catch { }
        }
    }

    private void ExportOfflineVideo(SavedItemModel item)
    {
        var full = _store.ResolvePath(item.LocalMediaRelPath);
        if (full == null || !File.Exists(full))
        {
            ShowToast("فایل آفلاین پیدا نشد");
            return;
        }
        var ext = Path.GetExtension(full);
        var dlg = new SaveFileDialog
        {
            FileName = $"KhsSave_{item.Shortcode ?? item.SyncId[..8]}{ext}",
            Filter = $"Media (*{ext})|*{ext}|All files (*.*)|*.*"
        };
        if (dlg.ShowDialog() == true)
        {
            File.Copy(full, dlg.FileName, overwrite: true);
            ShowToast("کپی فایل ذخیره شد");
        }
    }

    private async Task StartDownloadAsync(SavedItemModel item)
    {
        if (item.IsYouTube)
        {
            ShowToast($"در حال دانلود ویدیو یوتیوب با کیفیت {_store.Db.Settings.YouTubeDownloadingLabelFa}...");
        }
        RefreshAll();
        var (ok, msg) = await _downloader.DownloadItemAsync(item, _store, _ => Dispatcher.Invoke(RefreshAll));
        RefreshAll();
        ShowToast(msg);
        if (ok && _store.Db.Settings.IsLoggedIn)
        {
            await RunSyncAsync(silent: true);
        }
    }

    private async Task RunSyncAsync(bool silent = false)
    {
        var (ok, msg) = await _sync.SyncNowAsync(_store);
        RefreshAll();
        if (!silent || !ok) ShowToast(msg);
    }

    // ==================== EVENT HANDLERS ====================

    private void NavCollections_Click(object sender, RoutedEventArgs e) { _activeNav = "collections"; RefreshAll(); }
    private void NavOffline_Click(object sender, RoutedEventArgs e) { _activeNav = "offline"; RefreshAll(); }
    private void NavSettings_Click(object sender, RoutedEventArgs e) { _activeNav = "settings"; RefreshAll(); }
    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e) => RefreshAll();
    private void FilterAll_Click(object sender, RoutedEventArgs e) { _itemFilter = "all"; RefreshAll(); }
    private void FilterOffline_Click(object sender, RoutedEventArgs e) { _itemFilter = "offline"; RefreshAll(); }
    private void FilterYoutube_Click(object sender, RoutedEventArgs e) { _itemFilter = "youtube"; RefreshAll(); }
    private void ToggleSort_Click(object sender, RoutedEventArgs e) { _newestFirst = !_newestFirst; RefreshAll(); }
    private void ToggleViewMode_Click(object sender, RoutedEventArgs e) { _isTimelineMode = !_isTimelineMode; RefreshAll(); }

    private async Task HandleTogglePinAsync(SavedItemModel item)
    {
        var (ok, msg) = _store.TogglePin(item);
        RefreshAll();
        ShowToast(msg);
        if (ok && _store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
    }

    private async void DetailTogglePin_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        await HandleTogglePinAsync(_detailItem);
        if (_detailItem != null) OpenItemDetail(_detailItem);
    }

    private void OpenAddLink_Click(object sender, RoutedEventArgs e)
    {
        AddLinkUrlBox.Text = "";
        AddLinkTitleBox.Text = "";
        try
        {
            if (Clipboard.ContainsText())
            {
                var clip = Clipboard.GetText().Trim();
                if (UrlParser.Parse(clip) is { } p && (p.IsInstagram || p.IsYouTube || p.IsTwitter))
                    AddLinkUrlBox.Text = clip;
            }
        }
        catch { }

        AddLinkColCombo.Items.Clear();
        var cols = _store.ActiveCollections();
        int selIdx = 0;
        for (int i = 0; i < cols.Count; i++)
        {
            AddLinkColCombo.Items.Add(new ComboBoxItem { Content = cols[i].Name, Tag = cols[i].SyncId });
            if (cols[i].SyncId == _selectedColSyncId) selIdx = i;
        }
        if (AddLinkColCombo.Items.Count > 0) AddLinkColCombo.SelectedIndex = selIdx;
        ModalAddLink.Visibility = Visibility.Visible;
        AddLinkUrlBox.Focus();
    }

    private async void ConfirmAddLink_Click(object sender, RoutedEventArgs e)
    {
        var parsed = UrlParser.Parse(AddLinkUrlBox.Text);
        if (parsed == null)
        {
            ShowToast("لطفاً یک لینک معتبر اینستاگرام، یوتیوب یا X (توییتر) وارد کنید");
            return;
        }
        var colSyncId = (AddLinkColCombo.SelectedItem as ComboBoxItem)?.Tag as string
                        ?? _store.EnsureDefaultCollection().SyncId;
        var item = _store.AddLink(parsed, colSyncId, AddLinkTitleBox.Text);
        var downloadNow = AddLinkOfflineCheck.IsChecked == true;
        ModalAddLink.Visibility = Visibility.Collapsed;
        RefreshAll();
        ShowToast(downloadNow ? "ذخیره شد؛ دانلود آفلاین شروع شد..." : "لینک ذخیره شد؛ دریافت کاور و مشخصات...");

        if (downloadNow)
        {
            await StartDownloadAsync(item);
        }
        else
        {
            await _downloader.FetchMetadataOnlyAsync(item, _store);
            RefreshAll();
            if (_store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
        }
    }

    private void OpenNewCollection_Click(object sender, RoutedEventArgs e) => OpenCollectionModal(null);

    private void EditActiveFolder_Click(object sender, RoutedEventArgs e)
    {
        var col = _store.ActiveCollections().FirstOrDefault(c => c.SyncId == _selectedColSyncId);
        if (col != null) OpenCollectionModal(col);
    }

    private async void ConfirmCollection_Click(object sender, RoutedEventArgs e)
    {
        var name = ColNameBox.Text.Trim();
        if (string.IsNullOrWhiteSpace(name)) return;

        if (_editingCollection == null)
        {
            var col = _store.CreateCollection(name, _chosenColColor);
            _selectedColSyncId = col.SyncId;
            _activeNav = "collections";
            ShowToast($"کالکشن «{col.Name}» ساخته شد");
        }
        else
        {
            _store.UpdateCollection(_editingCollection, name, _chosenColColor);
            ShowToast("کالکشن ویرایش شد");
        }

        ModalCollection.Visibility = Visibility.Collapsed;
        RefreshAll();
        if (_store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
    }

    private async void DeleteActiveFolder_Click(object sender, RoutedEventArgs e)
    {
        var col = _store.ActiveCollections().FirstOrDefault(c => c.SyncId == _selectedColSyncId);
        if (col == null || col.IsDefault) return;
        if (MessageBox.Show($"کالکشن «{col.Name}» حذف شود؟ (سیوهای داخل آن به ذخیره‌های عمومی منتقل می‌شوند)", "حذف کالکشن", MessageBoxButton.YesNo) == MessageBoxResult.Yes)
        {
            _store.DeleteCollection(col);
            _selectedColSyncId = "ALL";
            RefreshAll();
            if (_store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
        }
    }

    // Detail Modal handlers
    private async void DetailSave_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        var targetCol = (DetailColCombo.SelectedItem as ComboBoxItem)?.Tag as string
                        ?? _store.EnsureDefaultCollection().SyncId;
        _store.UpdateItem(_detailItem, DetailTitleBox.Text, targetCol);
        ModalItemDetail.Visibility = Visibility.Collapsed;
        RefreshAll();
        ShowToast("تغییرات ذخیره شد");
        if (_store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
    }

    private void DetailPlay_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem != null) OpenOfflinePlayer(_detailItem);
    }

    private async void DetailDownload_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        var target = _detailItem;
        ModalItemDetail.Visibility = Visibility.Collapsed;
        await StartDownloadAsync(target);
    }

    private void DetailExport_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem != null) ExportOfflineVideo(_detailItem);
    }

    private void DetailAttachLocal_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        var dlg = new OpenFileDialog { Filter = "Video/Image|*.mp4;*.mov;*.mkv;*.webm;*.jpg;*.png|All files|*.*" };
        if (dlg.ShowDialog() == true)
        {
            if (_store.AttachLocalMedia(_detailItem, dlg.FileName))
            {
                OpenItemDetail(_detailItem);
                RefreshAll();
                ShowToast("فایل آفلاین پیوست شد");
            }
        }
    }

    private void DetailOpenBrowser_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem != null)
            try { Process.Start(new ProcessStartInfo(_detailItem.CanonicalUrl) { UseShellExecute = true }); } catch { }
    }

    private void DetailDeleteOffline_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        _store.DeleteOfflineFileOnly(_detailItem);
        OpenItemDetail(_detailItem);
        RefreshAll();
        ShowToast("فایل آفلاین حذف شد");
    }

    private async void DetailDeleteCompletely_Click(object sender, RoutedEventArgs e)
    {
        if (_detailItem == null) return;
        if (MessageBox.Show("این ذخیره و فایل آفلاین آن به‌طور کامل حذف شود؟", "تایید حذف", MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes)
        {
            _store.DeleteItem(_detailItem);
            _detailItem = null;
            ModalItemDetail.Visibility = Visibility.Collapsed;
            RefreshAll();
            ShowToast("حذف شد");
            if (_store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
        }
    }

    private void CloseModals_Click(object sender, RoutedEventArgs e)
    {
        ModalAddLink.Visibility = Visibility.Collapsed;
        ModalCollection.Visibility = Visibility.Collapsed;
        ModalItemDetail.Visibility = Visibility.Collapsed;
    }

    private async void Login_Click(object sender, RoutedEventArgs e) => await HandleAuthAsync(register: false);
    private async void Register_Click(object sender, RoutedEventArgs e) => await HandleAuthAsync(register: true);

    private async Task HandleAuthAsync(bool register)
    {
        AuthErrorText.Visibility = Visibility.Collapsed;
        var user = LoginUserBox.Text.Trim();
        var pass = LoginPassBox.Password;
        var server = LoginServerBox.Text.Trim();
        if (string.IsNullOrWhiteSpace(user) || pass.Length < 6)
        {
            AuthErrorText.Text = "نام کاربری و رمز عبور (حداقل ۶ کاراکتر) را وارد کنید.";
            AuthErrorText.Visibility = Visibility.Visible;
            return;
        }

        LoginBtn.IsEnabled = false;
        RegisterBtn.IsEnabled = false;
        var res = register
            ? await _sync.RegisterAsync(server, user, pass, LoginInviteBox.Text)
            : await _sync.LoginAsync(server, user, pass);
        LoginBtn.IsEnabled = true;
        RegisterBtn.IsEnabled = true;

        if (!res.Ok)
        {
            AuthErrorText.Text = res.Error ?? "خطا در ورود";
            AuthErrorText.Visibility = Visibility.Visible;
            return;
        }

        _store.Db.Settings.SyncServerUrl = string.IsNullOrWhiteSpace(server) ? "https://save.aminkhs.com" : server.TrimEnd('/');
        _store.Db.Settings.AuthUsername = res.Username;
        _store.Db.Settings.AuthToken = res.Token;
        _store.Db.Settings.LastSyncAt = 0;
        _store.Save();
        LoginPassBox.Clear();
        await RunSyncAsync();
    }

    private async void SyncNow_Click(object sender, RoutedEventArgs e) => await RunSyncAsync();

    private async void Logout_Click(object sender, RoutedEventArgs e)
    {
        await _sync.LogoutAsync(_store);
        RefreshAll();
        ShowToast("از حساب کاربری خارج شدید");
    }

    private void ToggleTheme_Click(object sender, RoutedEventArgs e)
    {
        _store.Db.Settings.DarkTheme = !_store.Db.Settings.DarkTheme;
        _store.Save();
        App.ApplyKhsTheme(_store.Db.Settings.DarkTheme);
        RefreshAll();
    }

    private void OpenDataFolder_Click(object sender, RoutedEventArgs e)
    {
        try { Process.Start("explorer.exe", _store.DataDirectory); } catch { }
    }

    private void OpenOfflineFolder_Click(object sender, RoutedEventArgs e)
    {
        try { Process.Start("explorer.exe", _store.OfflineMediaDirectory); } catch { }
    }

    private void ClearAllOffline_Click(object sender, RoutedEventArgs e)
    {
        if (MessageBox.Show("همه فایل‌های ویدیویی آفلاین پاک شوند؟ (لینک‌ها و کالکشن‌ها حفظ می‌شوند)", "پاکسازی", MessageBoxButton.YesNo) == MessageBoxResult.Yes)
        {
            _store.ClearAllOfflineFiles();
            RefreshAll();
            ShowToast("همه فایل‌های آفلاین پاکسازی شدند");
        }
    }

    private void SaveAdvanced_Click(object sender, RoutedEventArgs e)
    {
        _store.Db.Settings.CustomResolverUrl = ResolverUrlBox.Text.Trim();
        _store.Db.Settings.InstagramCookie = IgCookieBox.Text.Trim();
        _store.Save();
        ShowToast("تنظیمات دانلودر ذخیره شد");
    }

    private void SetYouTubeQuality(int height)
    {
        _store.Db.Settings.YouTubeQualityHeight = height;
        _store.Save();
        RenderSettingsView();
        ShowToast($"کیفیت دانلود یوتیوب روی {_store.Db.Settings.YouTubeDownloadingLabelFa} تنظیم شد");
    }

    private void YtQual360_Click(object sender, RoutedEventArgs e) => SetYouTubeQuality(360);
    private void YtQual720_Click(object sender, RoutedEventArgs e) => SetYouTubeQuality(720);
    private void YtQual1080_Click(object sender, RoutedEventArgs e) => SetYouTubeQuality(1080);

    private void ExportBackup_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new SaveFileDialog { FileName = "khs-save-backup.json", Filter = "JSON (*.json)|*.json" };
        if (dlg.ShowDialog() == true)
        {
            File.WriteAllText(dlg.FileName, _store.ExportBackupJson());
            ShowToast("بکاپ JSON ذخیره شد");
        }
    }

    private async void ImportBackup_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new OpenFileDialog
        {
            Title = "انتخاب فایل خروجی HTML اینستاگرام یا بکاپ JSON",
            Filter = "Instagram HTML / JSON (*.html;*.htm;*.json)|*.html;*.htm;*.json|All Files (*.*)|*.*"
        };
        if (dlg.ShowDialog() == true)
        {
            try
            {
                var (colsCount, itemsCount) = _store.ImportCollectionsFromFile(File.ReadAllText(dlg.FileName));
                RefreshAll();
                var msg = colsCount > 0
                    ? $"{colsCount} کالکشن و {itemsCount} سیو با موفقیت ایمپورت شد"
                    : $"{itemsCount} مورد با موفقیت ایمپورت شد";
                ShowToast(msg);
                if (_store.Db.Settings.IsLoggedIn) await RunSyncAsync(silent: true);
            }
            catch (Exception ex)
            {
                ShowToast(ex.Message);
            }
        }
    }
}
