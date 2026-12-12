package ir.khs.save.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ir.khs.save.R

/**
 * Exact Kotlin/Compose token mapping of KHS Design System v1.1
 * (KHS-Design-System/tokens.json & tokens.css).
 */
object Khs {
    // Core brand & neutral palette
    val Lime = Color(0xFFD4FA56)
    val LimeHover = Color(0xFFBDE73F)
    val Ink = Color(0xFF161715)
    val Canvas = Color(0xFFF5F5F2)
    val White = Color(0xFFFFFFFF)
    val Stone = Color(0xFFE8E9E4)
    val Border = Color(0xFFD9DCD5)
    val Muted = Color(0xFF555A51)

    // Pastel category surfaces & accessible inks
    val Mint = Color(0xFFC9EDCF)
    val MintInk = Color(0xFF163C26)
    val Butter = Color(0xFFF8E58D)
    val ButterInk = Color(0xFF514116)
    val Sky = Color(0xFFB9DDF5)
    val SkyInk = Color(0xFF173C57)
    val Lilac = Color(0xFFDED3F7)
    val LilacInk = Color(0xFF443567)

    // Semantic tokens (independent from brand lime)
    val Success = Color(0xFF216B43)
    val Warning = Color(0xFF885300)
    val Error = Color(0xFFB42318)
    val Focus = Color(0xFF2A5AC8)

    // Dark canvas tokens from tokens.css [data-theme="dark"]
    val DarkCanvas = Color(0xFF10110F)
    val DarkInk = Color(0xFFF7F8F5)
    val DarkSurface = Color(0xFF1C1E1A)
    val DarkSurfaceAlt = Color(0xFF2A2D27)
    val DarkBorder = Color(0xFF3F453A)
    val DarkMuted = Color(0xFFBAC0B5)

    // Geometry tokens
    val RadiusSm = RoundedCornerShape(12.dp)
    val RadiusField = RoundedCornerShape(20.dp)
    val RadiusCard = RoundedCornerShape(28.dp)
    val RadiusFeature = RoundedCornerShape(40.dp)
    val RadiusPill = RoundedCornerShape(999.dp)
}

/** Collection folder color presets mapped to KHS tokens. */
enum class CollectionColor(
    val key: String,
    val labelFa: String,
    val lightBg: Color,
    val lightFg: Color,
    val darkBg: Color,
    val darkFg: Color,
    val swatch: Color
) {
    MINT("mint", "نعنایی", Khs.Mint, Khs.MintInk, Color(0xFF1E3A28), Khs.Mint, Khs.Mint),
    BUTTER("butter", "کره‌ای", Khs.Butter, Khs.ButterInk, Color(0xFF3D3315), Khs.Butter, Khs.Butter),
    SKY("sky", "آسمانی", Khs.Sky, Khs.SkyInk, Color(0xFF1B3345), Khs.Sky, Khs.Sky),
    LILAC("lilac", "یاسی", Khs.Lilac, Khs.LilacInk, Color(0xFF31264A), Khs.Lilac, Khs.Lilac),
    NEUTRAL("neutral", "سفید", Khs.White, Khs.Ink, Khs.DarkSurface, Khs.DarkInk, Khs.Stone),
    DARK("dark", "تیره", Khs.Ink, Khs.White, Color(0xFF272A23), Khs.Lime, Khs.Ink);

    fun containerColor(isDark: Boolean): Color = if (isDark) darkBg else lightBg
    fun contentColor(isDark: Boolean): Color = if (isDark) darkFg else lightFg

    companion object {
        fun fromKey(key: String?): CollectionColor =
            entries.firstOrNull { it.key == key } ?: MINT
    }
}

@Immutable
data class KhsSemantics(
    val success: Color,
    val warning: Color,
    val error: Color,
    val focus: Color,
    val isDark: Boolean
)

val LocalKhsSemantics = staticCompositionLocalOf {
    KhsSemantics(Khs.Success, Khs.Warning, Khs.Error, Khs.Focus, false)
}

private val LightColors = lightColorScheme(
    primary = Khs.Lime,
    onPrimary = Khs.Ink,
    primaryContainer = Khs.Lime,
    onPrimaryContainer = Khs.Ink,
    secondary = Khs.Success,
    onSecondary = Khs.White,
    secondaryContainer = Khs.Mint,
    onSecondaryContainer = Khs.MintInk,
    tertiary = Khs.Focus,
    onTertiary = Khs.White,
    tertiaryContainer = Khs.Sky,
    onTertiaryContainer = Khs.SkyInk,
    background = Khs.Canvas,
    onBackground = Khs.Ink,
    surface = Khs.White,
    onSurface = Khs.Ink,
    surfaceVariant = Khs.Stone,
    onSurfaceVariant = Khs.Muted,
    outline = Khs.Muted,
    outlineVariant = Khs.Border,
    surfaceContainerLowest = Khs.White,
    surfaceContainerLow = Khs.Canvas,
    surfaceContainer = Khs.Canvas,
    surfaceContainerHigh = Khs.Stone,
    surfaceContainerHighest = Khs.Stone,
    error = Khs.Error,
    onError = Khs.White,
    errorContainer = Color(0xFFFCE3DF),
    onErrorContainer = Color(0xFF60130D),
    inverseSurface = Khs.Ink,
    inverseOnSurface = Khs.White,
    inversePrimary = Khs.Lime,
    surfaceTint = Color.Transparent
)

private val DarkColors = darkColorScheme(
    primary = Khs.Lime,
    onPrimary = Khs.Ink,
    primaryContainer = Khs.Lime,
    onPrimaryContainer = Khs.Ink,
    secondary = Khs.Mint,
    onSecondary = Khs.MintInk,
    secondaryContainer = Color(0xFF233A2B),
    onSecondaryContainer = Khs.Mint,
    tertiary = Khs.Sky,
    onTertiary = Khs.SkyInk,
    tertiaryContainer = Color(0xFF1F3545),
    onTertiaryContainer = Khs.Sky,
    background = Khs.DarkCanvas,
    onBackground = Khs.DarkInk,
    surface = Khs.DarkSurface,
    onSurface = Khs.DarkInk,
    surfaceVariant = Khs.DarkSurfaceAlt,
    onSurfaceVariant = Khs.DarkMuted,
    outline = Khs.DarkMuted,
    outlineVariant = Khs.DarkBorder,
    surfaceContainerLowest = Khs.DarkCanvas,
    surfaceContainerLow = Khs.DarkSurface,
    surfaceContainer = Khs.DarkSurface,
    surfaceContainerHigh = Khs.DarkSurfaceAlt,
    surfaceContainerHighest = Color(0xFF33372F),
    error = Color(0xFFFFB4A9),
    onError = Color(0xFF60130D),
    errorContainer = Color(0xFF61231C),
    onErrorContainer = Color(0xFFFFDAD4),
    inverseSurface = Khs.Canvas,
    inverseOnSurface = Khs.Ink,
    inversePrimary = Khs.Success,
    surfaceTint = Color.Transparent
)

@OptIn(ExperimentalTextApi::class)
private fun variableFamily(resource: Int): FontFamily = FontFamily(
    (100..900 step 100).map { weight ->
        Font(
            resId = resource,
            weight = FontWeight(weight),
            variationSettings = FontVariation.Settings(FontVariation.weight(weight))
        )
    }
)

val EstedadFont: FontFamily = variableFamily(R.font.estedad)
val InterFont: FontFamily = variableFamily(R.font.inter)

private fun persianText(size: Int, line: Int, weight: Int = 400) = TextStyle(
    fontFamily = EstedadFont,
    fontSize = size.sp,
    lineHeight = line.sp,
    fontWeight = FontWeight(weight),
    letterSpacing = 0.sp,
    fontFeatureSettings = "tnum"
)

private val KhsTypography = Typography(
    displayLarge = persianText(48, 60, 800),
    displayMedium = persianText(42, 54, 800),
    displaySmall = persianText(36, 46, 750),
    headlineLarge = persianText(30, 42, 750),
    headlineMedium = persianText(26, 36, 700),
    headlineSmall = persianText(22, 32, 700),
    titleLarge = persianText(20, 30, 700),
    titleMedium = persianText(16, 26, 650),
    titleSmall = persianText(14, 22, 600),
    bodyLarge = persianText(16, 27, 400),
    bodyMedium = persianText(14, 24, 400),
    bodySmall = persianText(12, 20, 400),
    labelLarge = persianText(15, 22, 650),
    labelMedium = persianText(12, 18, 600),
    labelSmall = persianText(11, 16, 500)
)

@Composable
fun KhsSaveTheme(
    themeMode: String = "system",
    content: @Composable () -> Unit
) {
    val isDark = when (themeMode) {
        "dark" -> true
        "light" -> false
        else -> isSystemInDarkTheme()
    }
    val colors = if (isDark) DarkColors else LightColors
    val semantics = if (isDark) {
        KhsSemantics(Khs.Mint, Khs.Butter, Color(0xFFFFB4A9), Khs.Sky, true)
    } else {
        KhsSemantics(Khs.Success, Khs.Warning, Khs.Error, Khs.Focus, false)
    }

    CompositionLocalProvider(
        LocalLayoutDirection provides LayoutDirection.Rtl,
        LocalKhsSemantics provides semantics
    ) {
        MaterialTheme(
            colorScheme = colors,
            typography = KhsTypography,
            shapes = Shapes(
                extraSmall = Khs.RadiusSm,
                small = Khs.RadiusSm,
                medium = Khs.RadiusField,
                large = Khs.RadiusCard,
                extraLarge = Khs.RadiusFeature
            ),
            content = content
        )
    }
}
