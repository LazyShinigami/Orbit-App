package com.orbitvault.app.autofill

import android.app.assist.AssistStructure
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillContext
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.util.Log
import android.util.TypedValue
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.text.InputType
import android.widget.RemoteViews
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.QuerySnapshot
import com.google.firebase.firestore.SetOptions
import java.security.MessageDigest
import java.util.Locale

/** Android's built-in credential suggestions and save prompt for other apps and websites. */
class OrbitVaultAutofillService : AutofillService() {
    companion object {
        private const val TAG = "OrbitAutofill"
    }

    override fun onFillRequest(
        request: FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback,
    ) {
        val lastStructure = request.fillContexts.lastOrNull()?.structure
        if (lastStructure == null) {
            callback.onSuccess(null)
            return
        }

        val fields = findFields(lastStructure)
        val passwordId = fields.password?.autofillId
        if (passwordId == null) {
            callback.onSuccess(null)
            return
        }

        val firebaseApp = runCatching { OrbitFirebase.app(this) }.getOrElse { error ->
            Log.w(TAG, "Could not initialize Firebase for Autofill.", error)
            callback.onSuccess(responseForSaving(fields))
            return
        }
        val userId = runCatching { FirebaseAuth.getInstance(firebaseApp).currentUser?.uid }
            .onFailure { Log.w(TAG, "Could not read the signed-in Autofill account.", it) }
            .getOrNull()
        if (userId == null) {
            // Still register SaveInfo so a browser can offer a save prompt;
            // onSaveRequest will explain that Orbit needs a signed-in account.
            callback.onSuccess(responseForSaving(fields))
            return
        }

        Log.d(TAG, "Recognized sign-in fields: username=${fields.username != null}, password=true")

        val source = request.fillContexts
            .asSequence()
            .mapNotNull { context -> requestIdentity(context) }
            .lastOrNull() ?: RequestIdentity(null, null, null)

        runCatching {
            val entries = FirebaseFirestore.getInstance(OrbitFirebase.app(this))
                .collection("vault")
            val queries = lookupQueries(entries, userId)
            if (queries.isEmpty()) {
                callback.onSuccess(responseForSaving(fields))
                return
            }
            Tasks.whenAllSuccess<QuerySnapshot>(queries)
                .addOnSuccessListener { snapshots ->
                    if (cancellationSignal.isCanceled) {
                        callback.onSuccess(null)
                        return@addOnSuccessListener
                    }
                    val matching = snapshots.flatMap { it.documents }.distinctBy { it.id }.mapNotNull { document ->
                        val data = document.data ?: return@mapNotNull null
                        val password = data["password"] as? String ?: return@mapNotNull null
                        val username = data["username"] as? String ?: ""
                        if (!matches(data, source)) return@mapNotNull null
                        Credential(
                            title = data["title"] as? String ?: "Saved account",
                            username = username,
                            password = password,
                        )
                    }
                    callback.onSuccess(buildResponse(fields, matching))
                }
                .addOnFailureListener {
                    Log.w(TAG, "Could not load vault credentials for Autofill.", it)
                    callback.onSuccess(responseForSaving(fields))
                }
        }.onFailure {
            Log.w(TAG, "Could not prepare Autofill response.", it)
            callback.onSuccess(responseForSaving(fields))
        }
    }

    override fun onSaveRequest(request: android.service.autofill.SaveRequest, callback: SaveCallback) {
        // A successful browser login often navigates away before Android asks
        // us to save. The newest FillContext can therefore be the result page;
        // locate the earlier context that still contains the submitted values.
        val captured = request.fillContexts.asReversed().asSequence().mapNotNull { context ->
            val fields = findFields(context.structure)
            val password = fields.password?.autofillValue?.textValue?.toString().orEmpty()
            if (password.isBlank()) return@mapNotNull null
            CapturedCredentials(
                username = fields.username?.autofillValue?.textValue?.toString()?.trim().orEmpty(),
                password = password,
                identity = requestIdentity(context),
            )
        }.firstOrNull()
        if (captured == null) {
            callback.onFailure("No password was found to save.")
            return
        }
        val username = captured.username
        val password = captured.password

        val firebaseApp = runCatching { OrbitFirebase.app(this) }.getOrNull()
        val user = firebaseApp?.let { FirebaseAuth.getInstance(it).currentUser }
        if (firebaseApp == null || user == null) {
            callback.onFailure("Sign in to Orbit Vault before saving passwords.")
            return
        }

        val identity = captured.identity ?: RequestIdentity(null, null, null)
        if (identity.webDomain == null &&
            (identity.packageName == null || identity.certificateHash == null)
        ) {
            callback.onFailure("Could not verify this app before saving its password.")
            return
        }
        val title = identity.webDomain?.let(::platformTitleForDomain)
            ?: identity.webDomain
            ?: identity.packageName?.let(::appLabel)
            ?: "Saved sign-in"
        val color = longArrayOf(
            0xFF63D6C8L,
            0xFFAA96FFL,
            0xFFFF9C7AL,
            0xFFF0C56BL,
            0xFF70B7F5L,
            0xFFF17DB2L,
            0xFF9CCC65L,
            0xFF40C4FFL,
        ).random()
        val data = hashMapOf<String, Any>(
            "title" to title,
            "username" to username,
            "password" to password,
            "category" to "Personal",
            "icon" to title.take(1).uppercase(Locale.ROOT),
            "color" to color,
            "ownerUid" to user.uid,
            "ownerEmail" to (user.email ?: ""),
            "updatedAt" to com.google.firebase.firestore.FieldValue.serverTimestamp(),
        )
        identity.webDomain?.let { data["webDomain"] = it }
        identity.packageName?.let { data["appPackage"] = it }
        identity.certificateHash?.let { data["appCertSha256"] = it }

        val entries = FirebaseFirestore.getInstance(firebaseApp)
            .collection("vault")
        val queries = lookupQueries(entries, user.uid)
        Tasks.whenAllSuccess<QuerySnapshot>(queries)
            .addOnSuccessListener { snapshots ->
                val existing = snapshots.flatMap { it.documents }.distinctBy { it.id }.firstOrNull { document ->
                    val old = document.data ?: return@firstOrNull false
                    old["username"] == username && matches(old, identity)
                }
                val write = if (existing == null) {
                    data["createdAt"] = com.google.firebase.firestore.FieldValue.serverTimestamp()
                    entries.add(data)
                } else {
                    existing.reference.set(data, SetOptions.merge())
                }
                write.addOnSuccessListener { callback.onSuccess() }
                    .addOnFailureListener { callback.onFailure("Could not sync this password to Orbit Vault.") }
            }
            .addOnFailureListener { callback.onFailure("Could not connect to your Orbit Vault.") }
    }

    private fun responseForSaving(fields: CredentialFields): FillResponse? {
        return runCatching {
            val info = createSaveInfo(fields) ?: return null
            FillResponse.Builder()
                .setSaveInfo(info)
                .build()
        }.getOrNull()
    }

    private fun createSaveInfo(fields: CredentialFields): SaveInfo? {
        val passwordId = fields.password?.autofillId ?: return null
        val usernameId = fields.username?.autofillId
        val requiredIds = if (usernameId == null) {
            arrayOf(passwordId)
        } else {
            arrayOf(usernameId, passwordId)
        }
        val dataType = if (usernameId == null) {
            SaveInfo.SAVE_DATA_TYPE_PASSWORD
        } else {
            SaveInfo.SAVE_DATA_TYPE_USERNAME or SaveInfo.SAVE_DATA_TYPE_PASSWORD
        }
        return SaveInfo.Builder(dataType, requiredIds)
            // Browsers often navigate without committing their Autofill session.
            // Save when the login fields disappear after a successful submit.
            .setFlags(SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE)
            .build()
    }

    private fun buildResponse(fields: CredentialFields, credentials: List<Credential>): FillResponse? {
        val saveInfo = createSaveInfo(fields) ?: return null
        val response = FillResponse.Builder()
        response.setSaveInfo(saveInfo)
        val passwordId = fields.password?.autofillId ?: return responseForSaving(fields)
        val usernameId = fields.username?.autofillId
        credentials.forEach { credential ->
            val label = if (credential.username.isBlank()) credential.title
            else "${credential.username} · ${credential.title}"
            val presentation = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply {
                setTextViewText(android.R.id.text1, label)
                setTextColor(android.R.id.text1, Color.WHITE)
                setTextViewTextSize(android.R.id.text1, TypedValue.COMPLEX_UNIT_SP, 14f)
            }
            val dataset = Dataset.Builder(presentation)
            if (usernameId != null && credential.username.isNotBlank()) {
                dataset.setValue(usernameId, AutofillValue.forText(credential.username), presentation)
            }
            dataset.setValue(passwordId, AutofillValue.forText(credential.password), presentation)
            response.addDataset(dataset.build())
        }
        return runCatching { response.build() }.getOrNull()
    }

    private fun findFields(structure: AssistStructure): CredentialFields {
        var username: AssistStructure.ViewNode? = null
        var password: AssistStructure.ViewNode? = null
        fun visit(node: AssistStructure.ViewNode) {
            val hints = node.autofillHints.orEmpty().map { it.lowercase(Locale.ROOT) }
            val inputType = node.inputType
            val inputClass = inputType and InputType.TYPE_MASK_CLASS
            val variation = inputType and InputType.TYPE_MASK_VARIATION
            val htmlAttributes = node.htmlInfo?.attributes.orEmpty()
                .associate { attribute ->
                    attribute.first.lowercase(Locale.ROOT) to
                        attribute.second.lowercase(Locale.ROOT)
                }
            val fieldTokens = listOfNotNull(
                node.idEntry,
                node.hint?.toString(),
                htmlAttributes["name"],
                htmlAttributes["id"],
                htmlAttributes["aria-label"],
                htmlAttributes["placeholder"],
            ).joinToString(" ").lowercase(Locale.ROOT)
            val autocomplete = htmlAttributes["autocomplete"].orEmpty()
            val htmlType = htmlAttributes["type"].orEmpty()
            val isPasswordInput = variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
            val isPassword = hints.any { it.contains("password") } ||
                isPasswordInput ||
                htmlType == "password" ||
                autocomplete.contains("current-password") ||
                autocomplete.contains("new-password") ||
                fieldTokens.contains("password") ||
                fieldTokens.contains("passwd")
            val isEmailInput = variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
            val isUsername = hints.any {
                it.contains("username") || it.contains("email") || it.contains("phone")
            } || autocomplete.split(' ').any {
                it == "username" || it == "email" || it == "tel"
            } || htmlType == "email" ||
                inputClass == InputType.TYPE_CLASS_PHONE ||
                isEmailInput ||
                fieldTokens.contains("username") ||
                fieldTokens.contains("user_name") ||
                fieldTokens.contains("email") ||
                fieldTokens.contains("login") ||
                fieldTokens.contains("phone")
            if (password == null && isPassword && node.autofillId != null) password = node
            if (username == null && isUsername && node.autofillId != null) username = node
            for (index in 0 until node.childCount) visit(node.getChildAt(index))
        }
        for (index in 0 until structure.windowNodeCount) visit(structure.getWindowNodeAt(index).rootViewNode)
        return CredentialFields(username, password)
    }

    private fun requestIdentity(context: FillContext): RequestIdentity? {
        val structure = context.structure
        val domain = (0 until structure.windowNodeCount)
            .asSequence()
            .mapNotNull { findWebDomain(structure.getWindowNodeAt(it).rootViewNode) }
            .firstOrNull()
            ?.let(::normalizeDomain)
        val packageName = structure.activityComponent?.packageName
        if (packageName == this.packageName) return null
        if (domain == null && packageName == null) return null
        val cert = packageName?.let(::certificateHash)
        return RequestIdentity(domain, packageName, cert)
    }

    private fun findWebDomain(root: AssistStructure.ViewNode): String? {
        root.webDomain?.takeIf { it.isNotBlank() }?.let { return it }
        for (index in 0 until root.childCount) findWebDomain(root.getChildAt(index))?.let { return it }
        return null
    }

    private fun normalizeDomain(raw: String): String? {
        val host = raw.lowercase(Locale.ROOT).removePrefix("https://").removePrefix("http://")
            .substringBefore('/').removePrefix("www.").trimEnd('.')
        return host.takeIf { it.contains('.') && !it.contains(' ') }
    }

    private fun matches(data: Map<String, Any>, identity: RequestIdentity): Boolean {
        val requestDomain = identity.webDomain
        if (requestDomain != null) {
            val savedDomain = (data["webDomain"] as? String)?.let(::normalizeDomain)
                ?: inferredDomain(data["title"] as? String)
            return savedDomain != null && canonicalDomain(requestDomain) == canonicalDomain(savedDomain)
        }
        val packageName = identity.packageName ?: return false
        val savedPackage = data["appPackage"] as? String ?: return false
        val savedCertificate = data["appCertSha256"] as? String ?: return false
        val savedHashes = savedCertificate.split(':').toSet()
        val requestHashes = identity.certificateHash?.split(':')?.toSet().orEmpty()
        return packageName == savedPackage && requestHashes.any { it in savedHashes }
    }

    private fun lookupQueries(
        entries: com.google.firebase.firestore.CollectionReference,
        userId: String,
    ): List<Task<QuerySnapshot>> {
        return listOf(entries.whereEqualTo("ownerUid", userId).get())
    }

    private fun canonicalDomain(raw: String): String {
        val domain = normalizeDomain(raw) ?: return raw.lowercase(Locale.ROOT)
        return platformDomains.entries.firstOrNull { (_, base) -> domain == base || domain.endsWith(".$base") }
            ?.value ?: domain
    }

    private fun platformTitleForDomain(raw: String): String? {
        val domain = normalizeDomain(raw) ?: return null
        return platformDomains.entries.firstOrNull { (_, base) -> domain == base || domain.endsWith(".$base") }
            ?.key
    }

    private val platformDomains = linkedMapOf(
        "Google" to "google.com",
        "YouTube" to "youtube.com",
        "Facebook" to "facebook.com",
        "Instagram" to "instagram.com",
        "Netflix" to "netflix.com",
        "X" to "x.com",
        "Amazon" to "amazon.com",
        "Microsoft" to "microsoft.com",
        "Apple" to "apple.com",
        "Reddit" to "reddit.com",
        "LinkedIn" to "linkedin.com",
    )

    private fun inferredDomain(title: String?): String? {
        val value = title?.lowercase(Locale.ROOT)?.trim() ?: return null
        val known = platformDomains.entries.associate { (title, domain) -> title.lowercase(Locale.ROOT) to domain } + ("twitter" to "x.com")
        return known[value] ?: normalizeDomain(value)
    }

    private fun certificateHash(packageName: String): String? = runCatching {
        val info = if (android.os.Build.VERSION.SDK_INT >= 28) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
        }
        val certificates = if (android.os.Build.VERSION.SDK_INT >= 28) {
            info.signingInfo?.signingCertificateHistory?.map { it.toByteArray() }.orEmpty()
        } else {
            @Suppress("DEPRECATION")
            info.signatures?.map { it.toByteArray() }.orEmpty()
        }
        certificates.map { bytes -> MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { b -> "%02x".format(b) } }
            .sorted().joinToString(":").takeIf { it.isNotBlank() }
    }.getOrNull()

    private fun appLabel(packageName: String): String = runCatching {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(packageName, 0)).toString()
    }.getOrDefault(packageName)

    private data class CredentialFields(
        val username: AssistStructure.ViewNode?,
        val password: AssistStructure.ViewNode?,
    )

    private data class Credential(val title: String, val username: String, val password: String)

    private data class CapturedCredentials(
        val username: String,
        val password: String,
        val identity: RequestIdentity?,
    )

    private data class RequestIdentity(
        val webDomain: String?,
        val packageName: String?,
        val certificateHash: String?,
    )
}
