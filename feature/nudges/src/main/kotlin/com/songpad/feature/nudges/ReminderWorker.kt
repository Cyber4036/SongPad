package com.songpad.feature.nudges

import android.content.Context
import androidx.hilt.work.HiltWorker
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.songpad.core.model.data.NudgeRepository
import com.songpad.core.model.logging.Logger
import com.songpad.core.model.nudge.NudgeKind
import com.songpad.core.model.nudge.ReminderCodec
import com.songpad.core.model.nudge.ReminderItem
import com.songpad.core.model.nudge.ReminderScheduler
import com.songpad.core.model.sync.SyncMeta
import com.songpad.core.model.time.Clock
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.assisted.Assisted
import dagger.assisted.AssistedInject
import kotlinx.coroutines.flow.first
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Offline WorkManager-only worker for user-controlled reminders.
 * AlarmManager is strictly forbidden (ADR-0017 / ADR-0028).
 *
 * When a scheduled reminder comes due, posts a notification wired to `DeepLinks.kt`
 * (`songpad://song/{id}` or `songpad://take/{id}`).
 */
@HiltWorker
class ReminderWorker @AssistedInject constructor(
    @Assisted context: Context,
    @Assisted params: WorkerParameters,
    private val nudges: NudgeRepository,
    private val clock: Clock,
    private val notifier: NudgeNotifier,
    private val logger: Logger,
) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val reminderId = inputData.getString(KEY_REMINDER_ID) ?: return Result.success()
        val now = clock.nowMillis()
        val history = runCatching { nudges.observeHistory().first() }
            .getOrElse { t ->
                logger.w(TAG, "reminder lookup failed", t)
                return if (runAttemptCount < 3) Result.retry() else Result.failure()
            }
        val row = history.firstOrNull { it.id == reminderId && !it.meta.deleted } ?: return Result.success()
        if (row.isRead) return Result.success()

        val isStandalone = row.targetSongId == null && row.targetTakeId == null
        val targetExists = isStandalone || nudges.targetExists(row.targetSongId, row.targetTakeId)
        if (!targetExists) {
            nudges.markRead(row.id)
            return Result.success()
        }

        val item = ReminderCodec.toReminderItem(row, now)
        val notified = notifier.notify(
            row.copy(
                kind = NudgeKind.USER_REMINDER,
                title = item.title,
                body = item.body,
                meta = SyncMeta(
                    createdAt = row.meta.createdAt,
                    updatedAt = row.meta.updatedAt,
                    deleted = row.meta.deleted,
                    deletedAt = row.meta.deletedAt,
                    syncState = row.meta.syncState,
                ),
            ),
        )
        logger.i(TAG, "delivered reminder=$reminderId notified=$notified")
        return Result.success()
    }

    companion object {
        const val KEY_REMINDER_ID = "reminder_id"
        const val WORK_PREFIX = "songpad.reminder."
        const val TAG_PREFIX = "songpad.reminder.target."
        private const val TAG = "ReminderWorker"

        fun uniqueWorkName(reminderId: String): String = "$WORK_PREFIX$reminderId"

        fun targetTag(songId: String?, takeId: String?): String = when {
            takeId != null -> "${TAG_PREFIX}take.$takeId"
            songId != null -> "${TAG_PREFIX}song.$songId"
            else -> "${TAG_PREFIX}library"
        }
    }
}

/**
 * Offline WorkManager implementation of [ReminderScheduler].
 * Strictly uses `WorkManager` one-time work requests — never `AlarmManager` (ADR-0017 / ADR-0028).
 */
@Singleton
class WorkManagerReminderScheduler @Inject constructor(
    @ApplicationContext private val context: Context,
    private val clock: Clock,
) : ReminderScheduler {

    override fun schedule(reminder: ReminderItem) {
        val delayMs = (reminder.dueAtMillis - clock.nowMillis()).coerceAtLeast(0L)
        val data = Data.Builder()
            .putString(ReminderWorker.KEY_REMINDER_ID, reminder.id)
            .build()
        val request = OneTimeWorkRequestBuilder<ReminderWorker>()
            .setInitialDelay(delayMs, TimeUnit.MILLISECONDS)
            .setInputData(data)
            .addTag(ReminderWorker.targetTag(reminder.targetSongId, reminder.targetTakeId))
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            ReminderWorker.uniqueWorkName(reminder.id),
            ExistingWorkPolicy.REPLACE,
            request,
        )
    }

    override fun cancel(reminderId: String) {
        WorkManager.getInstance(context).cancelUniqueWork(ReminderWorker.uniqueWorkName(reminderId))
    }

    override fun cancelForTarget(songId: String?, takeId: String?) {
        WorkManager.getInstance(context).cancelAllWorkByTag(ReminderWorker.targetTag(songId, takeId))
    }
}
