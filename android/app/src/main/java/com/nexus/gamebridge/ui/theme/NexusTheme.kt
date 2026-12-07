package com.nexus.gamebridge.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import com.nexus.gamebridge.model.ControllerSkin

data class SkinPalette(
    val background: Color,
    val surface: Color,
    val card: Color,
    val border: Color,
    val primaryAccent: Color,
    val secondaryAccent: Color,
    val success: Color,
    val danger: Color,
    val textPrimary: Color,
    val textMuted: Color
)

fun paletteForSkin(skin: ControllerSkin): SkinPalette = when (skin) {
    ControllerSkin.CYBER_OBSIDIAN -> SkinPalette(
        background = Color(0xFF0B0E14),
        surface = Color(0xFF131823),
        card = Color(0xFF1A2130),
        border = Color(0xFF2B3850),
        primaryAccent = Color(0xFF00E5FF),
        secondaryAccent = Color(0xFFFF9F1C),
        success = Color(0xFF00E676),
        danger = Color(0xFFFF3B5C),
        textPrimary = Color(0xFFECF2FA),
        textMuted = Color(0xFF8E9EB8)
    )
    ControllerSkin.STEALTH_CARBON -> SkinPalette(
        background = Color(0xFF0E1012),
        surface = Color(0xFF171A1E),
        card = Color(0xFF20242A),
        border = Color(0xFF363D47),
        primaryAccent = Color(0xFFFF9F1C),
        secondaryAccent = Color(0xFF4CC9F0),
        success = Color(0xFF2ECC71),
        danger = Color(0xFFE74C3C),
        textPrimary = Color(0xFFF2F4F7),
        textMuted = Color(0xFF98A2B3)
    )
    ControllerSkin.RACING_CRIMSON -> SkinPalette(
        background = Color(0xFF120B0E),
        surface = Color(0xFF1E1217),
        card = Color(0xFF2A1820),
        border = Color(0xFF4B2635),
        primaryAccent = Color(0xFFFF3358),
        secondaryAccent = Color(0xFFFFB703),
        success = Color(0xFF06D6A0),
        danger = Color(0xFFFF595E),
        textPrimary = Color(0xFFFAF0F4),
        textMuted = Color(0xFFB894A2)
    )
    ControllerSkin.RETRO_NEON -> SkinPalette(
        background = Color(0xFF090916),
        surface = Color(0xFF13132B),
        card = Color(0xFF1C1C3E),
        border = Color(0xFF3A3A75),
        primaryAccent = Color(0xFFB5179E),
        secondaryAccent = Color(0xFF00F5D4),
        success = Color(0xFF00F5D4),
        danger = Color(0xFFFF006E),
        textPrimary = Color(0xFFF4F1FF),
        textMuted = Color(0xFF9E9BC7)
    )
}

@Composable
fun NexusTheme(skin: ControllerSkin = ControllerSkin.CYBER_OBSIDIAN, content: @Composable () -> Unit) {
    val p = paletteForSkin(skin)
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = p.primaryAccent,
            secondary = p.secondaryAccent,
            background = p.background,
            surface = p.surface,
            surfaceVariant = p.card,
            error = p.danger,
            onPrimary = p.background,
            onBackground = p.textPrimary,
            onSurface = p.textPrimary
        ),
        content = content
    )
}
