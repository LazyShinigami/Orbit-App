package com.orbitvault.app

import android.app.Activity
import android.app.AlertDialog
import android.app.TimePickerDialog
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Native editor for Day Planner widget tasks.
 *
 * It deliberately works against the same persistent records the widget renders,
 * so editing from the launcher never needs to open Flutter. Flutter consumes
 * the resulting mutation queue the next time it is active.
 */
class DayPlannerTaskActivity : Activity() {
    private lateinit var date: String
    private var taskId: String? = null
    private var existing: JSONObject? = null
    private var deleteOnly = false

    private lateinit var titleInput: EditText
    private lateinit var noteInput: EditText
    private lateinit var timeButton: Button
    private lateinit var durationButton: Button
    private lateinit var doneSwitch: Switch
    private lateinit var energyButtons: List<Button>
    private lateinit var priorityButtons: List<Button>
    private lateinit var deleteButton: Button

    private var startMinutes: Int? = null
    private var durationMinutes = 30
    private var energy = "medium"
    private var priorityRank: Int? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        date = intent.getStringExtra(EXTRA_DATE) ?: todayKey()
        taskId = intent.getStringExtra(EXTRA_TASK_ID)
        deleteOnly = intent.getBooleanExtra(EXTRA_DELETE_ONLY, false)
        existing = taskId?.let { DayPlannerWidgetProvider.taskById(this, date, it) }

        if (deleteOnly) {
            confirmDelete()
            return
        }

        val source = existing
        startMinutes = source?.takeIf { !it.isNull("startMinutes") }?.optInt("startMinutes")
        durationMinutes = source?.optInt("durationMinutes", 30) ?: 30
        if (durationMinutes <= 0) durationMinutes = 30
        energy = source?.optString("energy", "medium") ?: "medium"
        priorityRank = source?.optInt("priorityRank", 0)?.takeIf { it in 1..3 }
        titleInput = input(source?.optString("title", "") ?: "", "What do you want to do?")
        noteInput = input(source?.optString("note", "") ?: "", "A note to future you (optional)")
        noteInput.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        noteInput.minLines = 2
        noteInput.gravity = Gravity.TOP
        timeButton = pill("Add a time", violet)
        durationButton = pill("30 min", mint)
        doneSwitch = Switch(this).apply {
            text = "Completed"
            setTextColor(muted)
            isChecked = source?.optBoolean("done") == true
        }
        energyButtons = listOf("low", "medium", "high").map { value ->
            pill(value.replaceFirstChar { it.uppercase() }, energyColor(value)) {
                energy = value
                refreshEnergy()
            }
        }
        priorityButtons = listOf<Int?>(null, 1, 2, 3).map { rank ->
            pill(rank?.let { "Top $it" } ?: "No rank", gold) {
                priorityRank = rank
                refreshPriority()
            }
        }
        deleteButton = pill("Delete this plan", coral) {
            existing?.let {
                DayPlannerWidgetProvider.deleteTask(this, date, it.optString("id"))
                finish()
            }
        }

        timeButton.setOnClickListener { pickTime() }
        durationButton.setOnClickListener { pickDuration() }
        setContentView(buildUi())
        refreshEnergy()
        refreshPriority()
        refreshTime()
        refreshDuration()
        if (existing == null) deleteButton.visibility = View.GONE
    }

    private fun buildUi(): ScrollView {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(22), dp(22), dp(22), dp(30))
            setBackgroundColor(bg)
        }
        root.addView(TextView(this).apply {
            text = if (existing == null) "ADD A PLAN" else "SHAPE THIS PLAN"
            setTextColor(violet)
            textSize = 11f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            letterSpacing = .12f
        })
        root.addView(TextView(this).apply {
            text = date
            setTextColor(muted)
            textSize = 12f
            setPadding(0, dp(4), 0, dp(18))
        })
        root.addView(section("WHAT"))
        root.addView(titleInput)
        root.addView(section("WHEN"))
        root.addView(row(timeButton, durationButton))
        root.addView(section("ENERGY"))
        root.addView(buttonRow(energyButtons))
        root.addView(section("TOP THREE"))
        root.addView(buttonRow(priorityButtons))
        root.addView(section("NOTE"))
        root.addView(noteInput)
        root.addView(doneSwitch, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply { topMargin = dp(14) })
        root.addView(row(
            pill("Save plan", violet) { save() },
            deleteButton,
        ), LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply { topMargin = dp(22) })
        root.addView(pill("Cancel", muted) { finish() }, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply { topMargin = dp(10) })
        return ScrollView(this).apply { addView(root) }
    }

    private fun section(text: String) = TextView(this).apply {
        this.text = text
        setTextColor(muted)
        textSize = 10f
        typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        letterSpacing = .12f
        setPadding(0, dp(18), 0, dp(7))
    }

    private fun row(vararg views: Button) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        views.forEach { view ->
            addView(view, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(8)
            })
        }
    }

    private fun buttonRow(views: List<Button>) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        views.forEach { view ->
            addView(view, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(8)
            })
        }
    }

    private fun input(value: String, hint: String) = EditText(this).apply {
        setText(value)
        this.hint = hint
        setTextColor(ink)
        setHintTextColor(muted)
        textSize = 15f
        setBackgroundColor(surface)
        setPadding(dp(13), dp(11), dp(13), dp(11))
        maxLines = 1
    }

    private fun pill(text: String, tint: Int, onClick: (() -> Unit)? = null) = Button(this).apply {
        this.text = text
        setTextColor(tint)
        textSize = 12f
        isAllCaps = false
        setBackgroundColor(surface)
        setOnClickListener { onClick?.invoke() }
        minHeight = 0
        minimumHeight = 0
        setPadding(dp(8), dp(9), dp(8), dp(9))
    }

    private fun pickTime() {
        val initial = startMinutes ?: (9 * 60)
        TimePickerDialog(
            this,
            { _, hour, minute ->
                startMinutes = hour * 60 + minute
                refreshTime()
            },
            initial / 60,
            initial % 60,
            false,
        ).apply {
            setButton(AlertDialog.BUTTON_NEUTRAL, "Clear") { _, _ ->
                startMinutes = null
                refreshTime()
            }
        }.show()
    }

    private fun pickDuration() {
        val options = listOf(15, 30, 45, 60, 90, 120)
        AlertDialog.Builder(this)
            .setTitle("Duration")
            .setItems(options.map { "$it minutes" }.toTypedArray()) { _, which ->
                durationMinutes = options[which]
                refreshDuration()
            }
            .show()
    }

    private fun refreshTime() {
        timeButton.text = startMinutes?.let { minutes ->
            val calendar = java.util.Calendar.getInstance().apply {
                set(java.util.Calendar.HOUR_OF_DAY, minutes / 60)
                set(java.util.Calendar.MINUTE, minutes % 60)
            }
            SimpleDateFormat("h:mm a", Locale.getDefault()).format(calendar.time)
        } ?: "Add a time"
    }

    private fun refreshDuration() {
        durationButton.text = "$durationMinutes min"
    }

    private fun refreshEnergy() {
        energyButtons.forEachIndexed { index, button ->
            val selected = button.text.toString().lowercase(Locale.US) == energy
            button.alpha = if (selected) 1f else .55f
            button.setTextColor(if (selected) energyColor(energy) else muted)
        }
    }

    private fun refreshPriority() {
        priorityButtons.forEachIndexed { index, button ->
            val rank = listOf<Int?>(null, 1, 2, 3)[index]
            val selected = priorityRank == rank
            button.alpha = if (selected) 1f else .55f
            button.setTextColor(if (selected) gold else muted)
        }
    }

    private fun save() {
        val title = titleInput.text.toString().trim()
        if (title.isEmpty()) {
            Toast.makeText(this, "Give the plan a name first.", Toast.LENGTH_SHORT).show()
            return
        }
        val task = existing?.let { JSONObject(it.toString()) } ?: JSONObject().apply {
            put("id", "w" + System.currentTimeMillis())
            put("category", "personal")
            put("createdAt", SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US)
                .format(Date()))
            put("important", false)
            put("priority", 10)
            put("done", false)
            put("note", "")
        }
        task.put("title", title)
        task.put("note", noteInput.text.toString().trim())
        task.put("done", doneSwitch.isChecked)
        task.put("startMinutes", startMinutes ?: JSONObject.NULL)
        task.put(
            "endMinutes",
            startMinutes?.let { it + durationMinutes } ?: JSONObject.NULL,
        )
        task.put("durationMinutes", durationMinutes)
        task.put("energy", energy)
        task.put(
            "priorityRank",
            priorityRank?.takeIf { it in 1..3 } ?: JSONObject.NULL,
        )
        DayPlannerWidgetProvider.saveTask(this, date, task)
        finish()
    }

    private fun confirmDelete() {
        val target = existing ?: run {
            finish()
            return
        }
        AlertDialog.Builder(this)
            .setTitle("Delete this plan?")
            .setMessage(target.optString("title", "This plan"))
            .setNegativeButton("Keep it") { _, _ -> finish() }
            .setPositiveButton("Delete") { _, _ ->
                DayPlannerWidgetProvider.deleteTask(this, date, target.optString("id"))
                finish()
            }
            .setOnCancelListener { finish() }
            .show()
    }

    private fun energyColor(value: String) = when (value) {
        "low" -> Color.rgb(145, 183, 255)
        "high" -> coral
        else -> mint
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun todayKey(): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    companion object {
        const val EXTRA_DATE = "com.orbitvault.app.extra.PLANNER_DATE"
        const val EXTRA_TASK_ID = "com.orbitvault.app.extra.PLANNER_TASK_ID"
        const val EXTRA_DELETE_ONLY = "com.orbitvault.app.extra.PLANNER_DELETE_ONLY"

        private val bg = Color.rgb(23, 20, 37)
        private val surface = Color.rgb(37, 34, 54)
        private val ink = Color.rgb(244, 240, 255)
        private val muted = Color.rgb(163, 160, 186)
        private val violet = Color.rgb(170, 150, 255)
        private val mint = Color.rgb(142, 230, 209)
        private val coral = Color.rgb(255, 169, 145)
        private val gold = Color.rgb(255, 217, 120)
    }
}
