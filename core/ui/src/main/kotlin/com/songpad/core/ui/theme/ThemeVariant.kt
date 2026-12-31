package com.songpad.core.ui.theme

/** Four themes from two personalities (Phase 0 §17, spec §14). One theme architecture, not four designs. */
enum class ThemeVariant(val personality: Personality, val isDark: Boolean, val displayName: String) {
    SONGPAD_LIGHT(Personality.SONGPAD, false, "SongPad Light"),
    SONGPAD_DARK(Personality.SONGPAD, true, "SongPad Dark"),
    MELODY_LIGHT(Personality.MELODY_STUDIO, false, "MelodyStudio Light"),
    MELODY_DARK(Personality.MELODY_STUDIO, true, "MelodyStudio Dark"),
    ;

    enum class Personality(val displayName: String) { SONGPAD("SongPad"), MELODY_STUDIO("MelodyStudio") }

    companion object {
        fun of(personality: Personality, dark: Boolean): ThemeVariant = entries.first { it.personality == personality && it.isDark == dark }
        fun fromName(name: String?): ThemeVariant? = entries.firstOrNull { it.name == name }
    }
}

enum class ThemeMode(val displayName: String) {
    SYSTEM("System"),
    LIGHT("Light"),
    DARK("Dark"),
}

/**
 * Independent persisted pair of [ThemeVariant.Personality] (Style) and [ThemeMode] (Theme).
 * Encoded backward-compatibly in the existing `theme_variant` string preference so changing
 * Theme never resets Style and changing Style never resets Theme.
 */
data class ThemePreference(
    val personality: ThemeVariant.Personality = ThemeVariant.Personality.SONGPAD,
    val mode: ThemeMode = ThemeMode.SYSTEM,
) {
    fun resolve(systemDark: Boolean): ThemeVariant = when (mode) {
        ThemeMode.SYSTEM -> ThemeVariant.of(personality, systemDark)
        ThemeMode.LIGHT -> ThemeVariant.of(personality, false)
        ThemeMode.DARK -> ThemeVariant.of(personality, true)
    }

    fun toStorageValue(): String = when (mode) {
        ThemeMode.SYSTEM -> if (personality == ThemeVariant.Personality.MELODY_STUDIO) {
            "MELODY_SYSTEM"
        } else {
            "SONGPAD_SYSTEM"
        }
        ThemeMode.LIGHT -> ThemeVariant.of(personality, false).name
        ThemeMode.DARK -> ThemeVariant.of(personality, true).name
    }

    companion object {
        fun fromStorageValue(value: String?): ThemePreference = when (value) {
            "SONGPAD_LIGHT" -> ThemePreference(ThemeVariant.Personality.SONGPAD, ThemeMode.LIGHT)
            "SONGPAD_DARK" -> ThemePreference(ThemeVariant.Personality.SONGPAD, ThemeMode.DARK)
            "SONGPAD_SYSTEM" -> ThemePreference(ThemeVariant.Personality.SONGPAD, ThemeMode.SYSTEM)
            "MELODY_LIGHT" -> ThemePreference(ThemeVariant.Personality.MELODY_STUDIO, ThemeMode.LIGHT)
            "MELODY_DARK" -> ThemePreference(ThemeVariant.Personality.MELODY_STUDIO, ThemeMode.DARK)
            "MELODY_SYSTEM" -> ThemePreference(ThemeVariant.Personality.MELODY_STUDIO, ThemeMode.SYSTEM)
            else -> ThemePreference(ThemeVariant.Personality.SONGPAD, ThemeMode.SYSTEM)
        }
    }
}
