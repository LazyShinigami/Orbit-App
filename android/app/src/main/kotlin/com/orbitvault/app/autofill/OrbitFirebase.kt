package com.orbitvault.app.autofill

import android.content.Context
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions

/** Makes the FlutterFire default app available when Android starts AutofillService directly. */
internal object OrbitFirebase {
    fun app(context: Context): FirebaseApp {
        FirebaseApp.getApps(context).firstOrNull { it.name == FirebaseApp.DEFAULT_APP_NAME }
            ?.let { return it }

        val options = FirebaseOptions.Builder()
            .setApplicationId("1:985362265666:android:d2aa866e4c233c4b885fdb")
            .setApiKey("AIzaSyAa2IgibE0LPgwQZ1Zs4kSEp9d3AO42RdM")
            .setProjectId("vaultapp-ba716")
            .setGcmSenderId("985362265666")
            .setStorageBucket("vaultapp-ba716.firebasestorage.app")
            .build()
        return FirebaseApp.initializeApp(context, options)
            ?: error("Could not initialize Orbit Vault Firebase")
    }
}
