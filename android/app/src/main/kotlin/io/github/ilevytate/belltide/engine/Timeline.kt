package io.github.ilevytate.belltide.engine

/** Where a timer is at a given amount of active (unpaused) time. */
data class Position(
    /** True while the lead-in ("get ready") countdown runs. */
    val inLeadIn: Boolean,
    /** True once every round of a finite timer has run. */
    val finished: Boolean,
    /** Index into [TimerConfig.steps]; 0 during the lead-in. */
    val stepIndex: Int,
    /** Zero-based round number. */
    val round: Long,
    /** Active time at which the current step (or lead-in) started. */
    val startMs: Long,
    /** Active time at which the current step (or lead-in) ends. */
    val endMs: Long,
    /** Number of step boundaries already reached (boundary 0 is the first step's start). */
    val boundariesPassed: Long,
)

/**
 * Pure timing math for a single timer. All times are milliseconds of active time
 * since the timer started, so pausing is handled by the caller.
 *
 * Boundary k (k >= 0) is the start of step k % n in round k / n, where n is the
 * number of steps. For a finite timer, boundary rounds * n is the finish. A step
 * with a repeat gap also rings at each multiple of that gap inside the step; those
 * in-step chimes don't count as boundaries.
 */
class Timeline(private val config: TimerConfig) {
    private val n = config.steps.size
    private val offsets: LongArray = LongArray(n + 1).also { acc ->
        for (i in 0 until n) acc[i + 1] = acc[i] + config.steps[i].durationMs
    }
    val cycleMs: Long = offsets[n]

    /** The finishing boundary index, or null when the timer repeats until stopped. */
    val finishBoundary: Long? = if (config.rounds > 0) config.rounds.toLong() * n else null

    /** Total running time including the lead-in, or null when it repeats until stopped. */
    val totalMs: Long? = finishBoundary?.let { boundaryTime(it) }

    fun boundaryTime(k: Long): Long {
        require(k >= 0)
        return config.leadInMs + (k / n) * cycleMs + offsets[(k % n).toInt()]
    }

    /** Index of the last boundary at or before [activeMs], or -1 during the lead-in. */
    fun lastBoundaryAt(activeMs: Long): Long {
        if (activeMs < config.leadInMs) return -1
        val t = activeMs - config.leadInMs
        val round = t / cycleMs
        val inCycle = t % cycleMs
        var step = 0
        while (step + 1 < n && offsets[step + 1] <= inCycle) step++
        val k = round * n + step
        return finishBoundary?.let { minOf(k, it) } ?: k
    }

    fun positionAt(activeMs: Long): Position {
        val k = lastBoundaryAt(activeMs)
        if (k < 0) {
            return Position(
                inLeadIn = true, finished = false, stepIndex = 0, round = 0,
                startMs = 0, endMs = config.leadInMs, boundariesPassed = 0,
            )
        }
        val finish = finishBoundary
        if (finish != null && k >= finish) {
            val end = boundaryTime(finish)
            return Position(
                inLeadIn = false, finished = true, stepIndex = n - 1,
                round = config.rounds.toLong() - 1, startMs = end, endMs = end,
                boundariesPassed = finish + 1,
            )
        }
        return Position(
            inLeadIn = false, finished = false, stepIndex = (k % n).toInt(), round = k / n,
            startMs = boundaryTime(k), endMs = boundaryTime(k + 1), boundariesPassed = k + 1,
        )
    }

    /**
     * The latest chime inside the current step at or before [activeMs], or null when
     * the step has none yet (or the timer is in its lead-in or has finished).
     */
    fun lastRepeatAt(activeMs: Long): InStepChime? {
        val k = lastBoundaryAt(activeMs)
        val step = stepAtBoundary(k) ?: return null
        val start = boundaryTime(k)
        val j = minOf((activeMs - start) / step.repeatMs, step.repeatCount)
        if (j < 1) return null
        return InStepChime(start + j * step.repeatMs, step.repeatSound.takeUnless(::isSilent))
    }

    /**
     * Active time of the first chime inside the current step strictly after [activeMs],
     * or null when the step has no more. A later step's chimes are found once the
     * engine reaches that step's boundary, which always comes first.
     */
    fun nextRepeatAfter(activeMs: Long): Long? {
        val k = lastBoundaryAt(activeMs)
        val step = stepAtBoundary(k) ?: return null
        val start = boundaryTime(k)
        val j = (activeMs - start) / step.repeatMs + 1
        return if (j <= step.repeatCount) start + j * step.repeatMs else null
    }

    /** The step that starts at boundary [k] if it has chimes inside it. */
    private fun stepAtBoundary(k: Long): StepConfig? {
        if (k < 0) return null
        if (finishBoundary != null && k >= finishBoundary) return null
        return config.steps[(k % n).toInt()].takeIf { it.repeatCount > 0 }
    }

    private fun isSilent(sound: String) = sound == TimerConfig.SOUND_NONE || sound.isBlank()

    /** The sound to play when boundary [k] is reached, or null for silence. */
    fun soundForBoundary(k: Long): String? {
        val sound = when {
            finishBoundary != null && k >= finishBoundary -> config.finishSound
            k == 0L && !config.startChime -> null
            else -> config.steps[(k % n).toInt()].sound
        }
        return sound?.takeUnless(::isSilent)
    }
}

/** A chime that rings partway through a step, at [atMs] of active time. */
data class InStepChime(
    val atMs: Long,
    /** Null when the step's repeat sound is silent. */
    val sound: String?,
)
