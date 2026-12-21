package com.songpad.core.model.nudge

import com.google.common.truth.Truth.assertThat
import com.songpad.core.model.sync.SyncMeta
import org.junit.Test

class ReminderCodecTest {
    private val now = 1_725_000_000_000L
    private val hour = 60L * 60 * 1000L

    private fun nudge(
        id: String,
        songId: String? = "s1",
        takeId: String? = null,
        title: String = "Reminder",
        body: String,
        isRead: Boolean = false,
        deleted: Boolean = false,
        kind: NudgeKind = NudgeKind.USER_REMINDER,
    ) = Nudge(
        id = id,
        targetSongId = songId,
        targetTakeId = takeId,
        kind = kind,
        title = title,
        body = body,
        isRead = isRead,
        meta = SyncMeta.create(now - hour).copy(deleted = deleted),
    )

    @Test
    fun `encode and decode round-trips preset, dueAtMillis, and message`() {
        val dueAt = now + ReminderPreset.TOMORROW.offsetMillis
        val encoded = ReminderCodec.encodeBody(dueAt, ReminderPreset.TOMORROW, "Revisit the bridge.")
        val decoded = ReminderCodec.decodeBody(encoded)
        assertThat(decoded.dueAtMillis).isEqualTo(dueAt)
        assertThat(decoded.preset).isEqualTo(ReminderPreset.TOMORROW)
        assertThat(decoded.message).isEqualTo("Revisit the bridge.")
    }

    @Test
    fun `decode plain legacy nudge body leaves dueAtMillis null`() {
        val decoded = ReminderCodec.decodeBody("A gentle prompt.")
        assertThat(decoded.dueAtMillis).isNull()
        assertThat(decoded.preset).isNull()
        assertThat(decoded.message).isEqualTo("A gentle prompt.")
    }

    @Test
    fun `summarize separates due and scheduled reminders and tracks unread count and active maps`() {
        val dueSong = nudge(
            id = "r1",
            songId = "s1",
            body = ReminderCodec.encodeBody(now - 10_000L, ReminderPreset.LATER_TODAY, "Due now"),
            isRead = false,
        )
        val futureTake = nudge(
            id = "r2",
            songId = "s2",
            takeId = "t1",
            body = ReminderCodec.encodeBody(now + 24 * hour, ReminderPreset.TOMORROW, "Tomorrow"),
            isRead = false,
        )
        val readDue = nudge(
            id = "r3",
            songId = "s3",
            body = ReminderCodec.encodeBody(now - 5_000L, ReminderPreset.IN_3_DAYS, "Already read"),
            isRead = true,
        )

        val summary = ReminderCodec.summarize(listOf(dueSong, futureTake, readDue), now)

        assertThat(summary.unreadDueCount).isEqualTo(1)
        assertThat(summary.hasUnread).isTrue()
        assertThat(summary.dueReminders.map { it.id }).containsExactly("r1", "r3")
        assertThat(summary.scheduledReminders.map { it.id }).containsExactly("r2")
        assertThat(summary.hasActiveReminderForSong("s1")).isTrue()
        assertThat(summary.hasActiveReminderForSong("s2")).isTrue()
        assertThat(summary.hasActiveReminderForSong("s3")).isFalse()
        assertThat(summary.hasActiveReminderForTake("t1")).isTrue()
        assertThat(summary.activeForTake("t1")?.preset).isEqualTo(ReminderPreset.TOMORROW)
    }

    @Test
    fun `presets cover Later today, Tomorrow, and In 3 days`() {
        assertThat(ReminderPreset.entries.map { it.label })
            .containsExactly("Later today", "Tomorrow", "In 3 days")
            .inOrder()
    }
}
