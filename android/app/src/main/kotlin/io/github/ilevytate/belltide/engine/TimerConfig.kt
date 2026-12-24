package io.github.ilevytate.belltide.engine

/**
 * One step of a timer, for example "Hold" for 10 seconds with the bell sound.
 *
 * [sound] plays when the step starts. When [repeatMs] is set, [repeatSound] also
 * plays every [repeatMs] while the step runs, so a "Break" can ring every 30 seconds
 * while a "Focus" step stays quiet. A repeat that would land on or after the end of
 * the step is left out, because the next step's own sound plays there.
 */
data class StepConfig(
    val label: String,
    val durationMs: Long,
    val sound: String,
    /** Gap between chimes inside the step; 0 for none. */
    val repeatMs: Long = 0,
    val repeatSound: String = TimerConfig.SOUND_NONE,
) {
    val repeats: Boolean get() = repeatMs > 0

    /** How many chimes play inside the step, after its start and before its end. */
    val repeatCount: Long get() = if (repeatMs > 0) (durationMs - 1) / repeatMs else 0
}

/** A ClickUp task a timer logs its running time to. */
data class TaskLink(
    val taskId: String,
    /** The ClickUp workspace (API "team") the task belongs to. */
    val teamId: String,
    val name: String,
)

/**
 * Everything the engine needs to run a timer. The Flutter side builds this from a
 * saved preset and sends it over the platform channel as JSON.
 *
 * A timer runs an optional lead-in, then its steps in order, repeated [rounds] times
 * ([rounds] == 0 repeats until stopped). Each step start is a "boundary" where that
 * step's sound plays; the last boundary of a finite timer plays [finishSound].
 */
data class TimerConfig(
    val id: String,
    val name: String,
    val kind: String,
    val steps: List<StepConfig>,
    val rounds: Int,
    val leadInMs: Long,
    val startChime: Boolean,
    val finishSound: String,
    /** When set, each stretch of running time is logged to this task. */
    val task: TaskLink? = null,
    val manualAdvance: Boolean = false,
    val following: List<TimerConfig> = emptyList(),
) {
    init {
        require(steps.isNotEmpty()) { "A timer needs at least one step" }
        require(steps.all { it.durationMs > 0 }) { "Step durations must be positive" }
        require(steps.all { it.repeatMs >= 0 }) { "Step repeat gaps must be >= 0" }
        require(rounds >= 0) { "rounds must be >= 0" }
        require(leadInMs >= 0) { "leadInMs must be >= 0" }
    }

    val isInterval: Boolean get() = kind == KIND_INTERVAL

    companion object {
        const val KIND_INTERVAL = "interval"
        const val KIND_SEQUENCE = "sequence"
        const val SOUND_NONE = "none"
    }
}
