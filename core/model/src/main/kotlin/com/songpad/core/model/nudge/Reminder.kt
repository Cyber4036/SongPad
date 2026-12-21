package com.songpad.core.model.nudge

import com.songpad.core.model.sync.SyncMeta

/**
 * User-controlled reminder presets replacing automatic nudges.
 * Scheduled via offline WorkManager only — never AlarmManager (ADR-0017 / ADR-0028).
 */
enum class ReminderPreset(val label: String, val offsetMillis: Long) {
    LATER_TODAY("Later today", 4L * 60 * 60 * 1000L),
    TOMORROW("Tomorrow", 24L * 60 * 60 * 1000L),
    IN_3_DAYS("In 3 days", 3L * 24 * 60 * 60 * 1000L),
}

/** Public metadata for a single scheduled or due user reminder. */
data class ReminderItem(
    val id: String,
    val targetSongId: String?,
    val targetTakeId: String?,
    val title: String,
    val body: String,
    val dueAtMillis: Long,
    val preset: ReminderPreset?,
    val isDue: Boolean,
    val isRead: Boolean,
    val meta: SyncMeta,
)

/**
 * Aggregated reminder state for TopBar unread dot badge, RemindersSheet,
 * song/take badges, and the Library `Reminders` filter chip.
 */
data class ReminderSummary(
    val reminders: List<ReminderItem> = emptyList(),
    val unreadDueCount: Int = 0,
    val activeBySongId: Map<String, ReminderItem> = emptyMap(),
    val activeByTakeId: Map<String, ReminderItem> = emptyMap(),
) {
    val hasUnread: Boolean get() = unreadDueCount > 0
    val dueReminders: List<ReminderItem> get() = reminders.filter { it.isDue }
    val scheduledReminders: List<ReminderItem> get() = reminders.filter { !it.isDue }

    fun activeForSong(songId: String): ReminderItem? = activeBySongId[songId]
    fun activeForTake(takeId: String): ReminderItem? = activeByTakeId[takeId]
    fun hasActiveReminderForSong(songId: String): Boolean = songId in activeBySongId
    fun hasActiveReminderForTake(takeId: String): Boolean = takeId in activeByTakeId
}

/**
 * Offline WorkManager-backed scheduler interface (strictly no AlarmManager, ADR-0017 / ADR-0028).
 * Bound in `:feature:nudges`'s `NudgesModule`.
 */
interface ReminderScheduler {
    fun schedule(reminder: ReminderItem)
    fun cancel(reminderId: String)
    fun cancelForTarget(songId: String?, takeId: String?)
}

/**
 * Encodes/decodes reminder metadata into `Nudge.body` so user reminders persist cleanly
 * in the existing `nudge` Room table without requiring a schema migration.
 */
object ReminderCodec {
    private const val PREFIX = "songpad_reminder_v1:"
    private const val SEP = "|"

    data class DecodedBody(
        val dueAtMillis: Long?,
        val preset: ReminderPreset?,
        val message: String,
    )

    fun encodeBody(dueAtMillis: Long, preset: ReminderPreset?, message: String): String =
        "$PREFIX$dueAtMillis$SEP${preset?.name.orEmpty()}$SEP$message"

    fun decodeBody(body: String): DecodedBody {
        if (!body.startsWith(PREFIX)) return DecodedBody(null, null, body)
        val rest = body.removePrefix(PREFIX)
        val first = rest.indexOf(SEP)
        if (first < 0) return DecodedBody(null, null, body)
        val second = rest.indexOf(SEP, first + 1)
        if (second < 0) return DecodedBody(null, null, body)
        val due = rest.substring(0, first).toLongOrNull() ?: return DecodedBody(null, null, body)
        val presetName = rest.substring(first + 1, second)
        val preset = presetName.takeIf { it.isNotEmpty() }
            ?.let { runCatching { ReminderPreset.valueOf(it) }.getOrNull() }
        val message = rest.substring(second + 1)
        return DecodedBody(dueAtMillis = due, preset = preset, message = message)
    }

    fun toReminderItem(nudge: Nudge, nowMillis: Long): ReminderItem {
        val decoded = decodeBody(nudge.body)
        val dueAt = decoded.dueAtMillis ?: nudge.meta.createdAt
        return ReminderItem(
            id = nudge.id,
            targetSongId = nudge.targetSongId,
            targetTakeId = nudge.targetTakeId,
            title = nudge.title,
            body = decoded.message,
            dueAtMillis = dueAt,
            preset = decoded.preset,
            isDue = dueAt <= nowMillis,
            isRead = nudge.isRead,
            meta = nudge.meta,
        )
    }

    /**
     * Builds a [ReminderSummary] from `NudgeRepository.observeHistory()`.
     * Active (unread) reminders populate [ReminderSummary.activeBySongId] / [ReminderSummary.activeByTakeId].
     * Due & unread reminders count toward [ReminderSummary.unreadDueCount] / [ReminderSummary.hasUnread].
     */
    fun summarize(nudges: List<Nudge>, nowMillis: Long): ReminderSummary {
        val items = nudges
            .filter { !it.meta.deleted }
            .filter { it.kind == NudgeKind.USER_REMINDER || !it.isRead }
            .map { toReminderItem(it, nowMillis) }
            .sortedWith(compareBy<ReminderItem> { !it.isDue }.thenBy { it.dueAtMillis })

        val activeBySong = LinkedHashMap<String, ReminderItem>()
        val activeByTake = LinkedHashMap<String, ReminderItem>()
        for (item in items) {
            if (item.isRead) continue
            val songId = item.targetSongId
            val takeId = item.targetTakeId
            if (takeId != null) {
                activeByTake.putIfAbsent(takeId, item)
                if (songId != null) activeBySong.putIfAbsent(songId, item)
            } else if (songId != null) {
                activeBySong.putIfAbsent(songId, item)
            }
        }
        val unreadDue = items.count { it.isDue && !it.isRead }
        return ReminderSummary(
            reminders = items,
            unreadDueCount = unreadDue,
            activeBySongId = activeBySong,
            activeByTakeId = activeByTake,
        )
    }
}
