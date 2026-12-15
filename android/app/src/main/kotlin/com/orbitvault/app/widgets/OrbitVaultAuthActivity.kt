package com.orbitvault.app.widgets

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.widget.Toast

/**
 * Device-credential gate for vault quick copy.
 *
 * The password is never stored in the widget. This activity only confirms the
 * device owner, then hands the entry id to the focused Flutter quick-copy route
 * which resolves and copies the credential.
 */
class OrbitVaultAuthActivity : Activity() {
    private var entryId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        entryId = intent?.getStringExtra(OrbitWidgetIntents.EXTRA_ID)
        if (entryId.isNullOrBlank()) {
            finish()
            return
        }
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP && keyguard.isDeviceSecure) {
            val confirm = keyguard.createConfirmDeviceCredentialIntent(
                "Unlock to copy from your vault",
                "Orbit needs to confirm it is you before copying a password.",
            )
            if (confirm != null) {
                runCatching { startActivityForResult(confirm, REQUEST_AUTH) }
                    .onFailure {
                        Toast.makeText(this, "Device confirmation is unavailable.", Toast.LENGTH_LONG).show()
                        finish()
                    }
                return
            }
        }
        // A device without a secure lock is already unlocked by its owner. The
        // Flutter route still requires a signed-in Orbit session.
        openQuickCopy()
    }

    @Deprecated("Keyguard confirm intent returns through the deprecated path by design.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_AUTH) return
        if (resultCode == RESULT_OK) {
            openQuickCopy()
        } else {
            Toast.makeText(this, "Authentication cancelled. Nothing was copied.", Toast.LENGTH_SHORT).show()
            finish()
        }
    }

    private fun openQuickCopy() {
        val id = entryId ?: return finish()
        startActivity(
            OrbitWidgetIntents.mainActivityIntent(
                this,
                OrbitWidgetIntents.ROUTE_VAULT_COPY,
                id,
            ),
        )
        finish()
    }

    companion object {
        private const val REQUEST_AUTH = 4107
    }
}
