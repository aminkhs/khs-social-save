using System.Windows;
using System.Windows.Media;

namespace KhsSaveWindows;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // Ensure embedded static Estedad font family is explicitly bound for single-file execution
        try
        {
            var estedad = new FontFamily(new Uri("pack://application:,,,/Assets/Fonts/"), "./#Estedad");
            Current.Resources["EstedadFont"] = estedad;
        }
        catch { }
    }

    public static void ApplyKhsTheme(bool dark)
    {
        var res = Current.Resources;
        if (dark)
        {
            res["KhsCanvas"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#10110F"));
            res["KhsSurface"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#1C1E1A"));
            res["KhsSurfaceAlt"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#2A2D27"));
            res["KhsBorder"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#3F453A"));
            res["KhsInk"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#F7F8F5"));
            res["KhsMuted"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#BAC0B5"));
            res["KhsDarkBtnBg"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#2E322B"));
            res["KhsDarkBtnHover"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#3D4239"));
            res["KhsMint"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#1E3A28"));
            res["KhsMintInk"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#C9EDCF"));
            res["KhsError"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#FFB4A9"));
            res["KhsSuccess"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#C9EDCF"));
        }
        else
        {
            res["KhsCanvas"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#F5F5F2"));
            res["KhsSurface"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#FFFFFF"));
            res["KhsSurfaceAlt"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#E8E9E4"));
            res["KhsBorder"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#D9DCD5"));
            res["KhsInk"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#161715"));
            res["KhsMuted"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#555A51"));
            res["KhsDarkBtnBg"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#161715"));
            res["KhsDarkBtnHover"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#2D3029"));
            res["KhsMint"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#C9EDCF"));
            res["KhsMintInk"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#163C26"));
            res["KhsError"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#B42318"));
            res["KhsSuccess"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#216B43"));
        }
    }
}
