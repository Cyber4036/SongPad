package com.songpad.core.ui.theme

import com.google.common.truth.Truth.assertThat
import org.junit.Test

class ThemePreferenceTest {
    @Test
    fun `changing theme mode keeps style unchanged`() {
        val melodySystem = ThemePreference(ThemeVariant.Personality.MELODY_STUDIO, ThemeMode.SYSTEM)

        val melodyDark = ThemePreference.fromStorageValue(melodySystem.copy(mode = ThemeMode.DARK).toStorageValue())
        assertThat(melodyDark.personality).isEqualTo(ThemeVariant.Personality.MELODY_STUDIO)
        assertThat(melodyDark.mode).isEqualTo(ThemeMode.DARK)

        val melodyLight = ThemePreference.fromStorageValue(melodyDark.copy(mode = ThemeMode.LIGHT).toStorageValue())
        assertThat(melodyLight.personality).isEqualTo(ThemeVariant.Personality.MELODY_STUDIO)
        assertThat(melodyLight.mode).isEqualTo(ThemeMode.LIGHT)

        val backToSystem = ThemePreference.fromStorageValue(melodyLight.copy(mode = ThemeMode.SYSTEM).toStorageValue())
        assertThat(backToSystem.personality).isEqualTo(ThemeVariant.Personality.MELODY_STUDIO)
        assertThat(backToSystem.mode).isEqualTo(ThemeMode.SYSTEM)
    }

    @Test
    fun `changing style keeps theme mode unchanged`() {
        val songPadSystem = ThemePreference(ThemeVariant.Personality.SONGPAD, ThemeMode.SYSTEM)
        val melodySystem = ThemePreference.fromStorageValue(
            songPadSystem.copy(personality = ThemeVariant.Personality.MELODY_STUDIO).toStorageValue(),
        )
        assertThat(melodySystem.personality).isEqualTo(ThemeVariant.Personality.MELODY_STUDIO)
        assertThat(melodySystem.mode).isEqualTo(ThemeMode.SYSTEM)

        val songPadDark = ThemePreference(ThemeVariant.Personality.SONGPAD, ThemeMode.DARK)
        val melodyDark = ThemePreference.fromStorageValue(
            songPadDark.copy(personality = ThemeVariant.Personality.MELODY_STUDIO).toStorageValue(),
        )
        assertThat(melodyDark.personality).isEqualTo(ThemeVariant.Personality.MELODY_STUDIO)
        assertThat(melodyDark.mode).isEqualTo(ThemeMode.DARK)
    }

    @Test
    fun `legacy null value resolves to SongPad System`() {
        val pref = ThemePreference.fromStorageValue(null)
        assertThat(pref.personality).isEqualTo(ThemeVariant.Personality.SONGPAD)
        assertThat(pref.mode).isEqualTo(ThemeMode.SYSTEM)
        assertThat(pref.resolve(systemDark = true)).isEqualTo(ThemeVariant.SONGPAD_DARK)
        assertThat(pref.resolve(systemDark = false)).isEqualTo(ThemeVariant.SONGPAD_LIGHT)
    }

    @Test
    fun `melody system resolves according to system dark theme`() {
        val pref = ThemePreference.fromStorageValue("MELODY_SYSTEM")
        assertThat(pref.resolve(systemDark = true)).isEqualTo(ThemeVariant.MELODY_DARK)
        assertThat(pref.resolve(systemDark = false)).isEqualTo(ThemeVariant.MELODY_LIGHT)
    }
}
