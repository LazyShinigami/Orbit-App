package com.orbitvault.app

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView

class HealthPermissionsRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val padding = (24 * resources.displayMetrics.density).toInt()
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(padding, padding, padding, padding)
            setBackgroundColor(0xFF171819.toInt())
        }
        content.addView(
            TextView(this).apply {
                text = getString(R.string.health_permissions_rationale_title)
                textSize = 22f
                setTextColor(0xFFFFFFFF.toInt())
            },
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        content.addView(
            TextView(this).apply {
                text = getString(R.string.health_permissions_rationale_body)
                textSize = 16f
                setTextColor(0xFFD0D0D0.toInt())
                setPadding(0, padding / 2, 0, 0)
            },
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        setContentView(content)
    }
}
