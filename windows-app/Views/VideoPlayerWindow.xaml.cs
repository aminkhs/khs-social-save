using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;

namespace KhsSaveWindows.Views;

public partial class VideoPlayerWindow : Window
{
    private readonly string _filePath;
    private readonly DispatcherTimer _timer;
    private bool _isPlaying = true;
    private bool _isDragging;

    public VideoPlayerWindow(string filePath, string title)
    {
        InitializeComponent();
        _filePath = filePath;
        TitleText.Text = title;
        Player.Source = new Uri(filePath);
        Player.Volume = 0.85;
        Player.Play();

        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
        _timer.Tick += (_, _) => UpdateProgress();
        _timer.Start();

        Closed += (_, _) =>
        {
            _timer.Stop();
            Player.Stop();
            Player.Close();
        };
    }

    private void Player_MediaOpened(object sender, RoutedEventArgs e)
    {
        if (Player.NaturalDuration.HasTimeSpan)
        {
            SeekSlider.Maximum = Player.NaturalDuration.TimeSpan.TotalSeconds;
            UpdateProgress();
        }
    }

    private void Player_MediaEnded(object sender, RoutedEventArgs e)
    {
        Player.Position = TimeSpan.Zero;
        Player.Play();
    }

    private void UpdateProgress()
    {
        if (_isDragging || !Player.NaturalDuration.HasTimeSpan) return;
        var pos = Player.Position;
        var dur = Player.NaturalDuration.TimeSpan;
        SeekSlider.Value = pos.TotalSeconds;
        TimeText.Text = $"{pos:mm\\:ss} / {dur:mm\\:ss}";
    }

    private void PlayPause_Click(object sender, RoutedEventArgs e)
    {
        if (_isPlaying)
        {
            Player.Pause();
            _isPlaying = false;
            PlayPauseBtn.Content = "پخش";
        }
        else
        {
            Player.Play();
            _isPlaying = true;
            PlayPauseBtn.Content = "توقف";
        }
    }

    private void SeekSlider_DragStart(object sender, MouseButtonEventArgs e) => _isDragging = true;

    private void SeekSlider_DragEnd(object sender, MouseButtonEventArgs e)
    {
        _isDragging = false;
        Player.Position = TimeSpan.FromSeconds(SeekSlider.Value);
    }

    private void SeekSlider_ValueChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_isDragging)
        {
            Player.Position = TimeSpan.FromSeconds(e.NewValue);
        }
    }

    private void VolumeSlider_ValueChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (Player != null) Player.Volume = e.NewValue;
    }

    private void OpenExternal_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            Process.Start(new ProcessStartInfo(_filePath) { UseShellExecute = true });
        }
        catch { }
    }

    private void OpenFolder_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            if (File.Exists(_filePath))
                Process.Start("explorer.exe", $"/select,\"{_filePath}\"");
        }
        catch { }
    }
}
