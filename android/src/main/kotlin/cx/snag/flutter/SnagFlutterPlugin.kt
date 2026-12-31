package cx.snag.flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import androidx.compose.ui.graphics.Color
import cx.snag.AdRevenuePrecision
import cx.snag.Snag
import cx.snag.SnagAttributionProvider
import cx.snag.SnagCancelFlowResult
import cx.snag.SnagError
import cx.snag.SnagLogLevel
import cx.snag.SnagNotification
import cx.snag.SnagOffer
import cx.snag.SnagOfferPurchase
import cx.snag.SnagOptions
import cx.snag.SnagPaywallOutcome
import cx.snag.SnagReferralClaimResult
import cx.snag.SnagReferralInfo
import cx.snag.SnagReferralReward
import cx.snag.SnagReferralRewardSummary
import cx.snag.SnagReferralSource
import cx.snag.SnagTheme
import cx.snag.SnagTraits
import cx.snag.SnagUser
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.Closeable
import kotlin.coroutines.resume
import java.time.Instant
import java.util.Collections
import kotlin.coroutines.resumeWithException

/** Bridges the Dart `Snag` API to the native Android SDK (cx.snag). */
class SnagFlutterPlugin : FlutterPlugin, ActivityAware, SnagHostApi, PluginRegistry.NewIntentListener {
    private companion object {
        /** The plugin instance (one per Flutter engine) that configured Snag last: Snag's callbacks point at it. */
        @Volatile var owner: SnagFlutterPlugin? = null
    }

    private lateinit var context: Context
    private var flutterApi: SnagFlutterApi? = null
    private var activityBinding: ActivityPluginBinding? = null
    private val activity: Activity? get() = activityBinding?.activity
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    /** A notification tap that launched the app before Dart called configure. */
    private var pendingIntent: Intent? = null

    // --- FlutterPlugin / ActivityAware ------------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        SnagHostApi.setUp(binding.binaryMessenger, this)
        flutterApi = SnagFlutterApi(binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        SnagHostApi.setUp(binding.binaryMessenger, null)
        flutterApi = null
        // Snag's callbacks are global. Another engine going away (a push plugin's background isolate, an
        // add-to-app screen) must not clear the ones the app's own engine set.
        if (owner != null && owner !== this) return
        owner = null
        Snag.onUserChange = null
        Snag.onUnreadCountChange = null
        setFlagsListening(false)
        setHandlers(deepLink = false, paywall = false, notificationOpened = false, purchase = false, customReward = false)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addOnNewIntentListener(this)
        routeNotificationIntent(binding.activity.intent)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onDetachedFromActivity() {
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding = null
    }

    override fun onNewIntent(intent: Intent): Boolean = routeNotificationIntent(intent)

    private fun routeNotificationIntent(intent: Intent?): Boolean {
        if (intent?.getStringExtra("snag") == null) return false
        if (!Snag.isConfigured) { pendingIntent = intent; return true }
        return Snag.handleNotificationIntent(intent)
    }

    // --- setup ------------------------------------------------------------------------------------------------

    override fun configure(appKey: String, options: OptionsData) {
        val opts = SnagOptions(
            apiUrl = options.apiUrl,
            flushIntervalSeconds = options.flushIntervalSeconds.toLong().coerceAtLeast(1),
            flushAt = options.flushAt.toInt(),
            maxQueuedEvents = options.maxQueuedEvents.toInt(),
            logLevel = SnagLogLevel.entries[options.logLevel.ordinal],
            observePurchases = options.observePurchases,
            autoCapture = options.autoCapture,
            analyticsEnabled = options.analyticsEnabled,
        )
        // Passing the activity lets in-app messages show over the screen that's already open.
        Snag.configure(activity ?: context, appKey, opts)
        owner = this
        Snag.onUserChange = { user -> toDart { onUserChange(user.toData()) } }
        Snag.onUnreadCountChange = { n -> toDart { onUnreadCountChange(n.toLong()) } }
        pendingIntent?.let { pendingIntent = null; Snag.handleNotificationIntent(it) }
    }

    override fun isConfigured(): Boolean = Snag.isConfigured

    override fun nativeSdkVersion(): String = Snag.SDK_VERSION

    // --- identity ---------------------------------------------------------------------------------------------

    override suspend fun identify(userId: String, userHash: String?, traits: TraitsData?): UserData =
        await<SnagUser> { Snag.identify(userId, userHash, traits?.toNative(), it) }.toData()

    override suspend fun setTraits(traits: TraitsData): UserData = await<SnagUser> { Snag.setTraits(traits.toNative(), it) }.toData()

    override suspend fun logout() = await { Snag.logout(it) }

    override suspend fun deleteUser() = await { Snag.deleteUser(it) }

    override fun currentUser(): UserData? = Snag.currentUser?.toData()

    override fun appAccountToken(): String? = Snag.appAccountToken

    override fun setAnalyticsEnabled(enabled: Boolean) = Snag.setAnalyticsEnabled(enabled)

    override fun isAnalyticsEnabled(): Boolean = Snag.isAnalyticsEnabled

    override fun track(name: String, properties: Map<String, Any?>) = Snag.track(name, properties)

    override suspend fun flush() { await<Boolean> { Snag.flush(it) } }

    // --- product analytics ------------------------------------------------------------------------------------

    override fun screen(name: String, properties: Map<String, Any?>) = Snag.screen(name, properties)

    override fun onboardingStep(step: String, index: Long) = Snag.onboardingStep(step, index.toInt())

    override fun onboardingCompleted() = Snag.onboardingCompleted()

    override fun paywallViewed(paywall: String, placement: String?) = Snag.paywallViewed(paywall, placement)

    override fun paywallClosed(paywall: String, outcome: PaywallOutcomeData, productId: String?, placement: String?) {
        val o = when (outcome) {
            PaywallOutcomeData.PURCHASED -> SnagPaywallOutcome.PURCHASED
            PaywallOutcomeData.DISMISSED -> SnagPaywallOutcome.DISMISSED
            PaywallOutcomeData.RESTORED -> SnagPaywallOutcome.RESTORED
        }
        Snag.paywallClosed(paywall, o, productId, placement)
    }

    override fun purchaseRestored(productId: String?) = Snag.purchaseRestored(productId)

    // --- games ------------------------------------------------------------------------------------------------

    override fun levelStarted(level: Long) = Snag.levelStarted(level.toInt())
    override fun levelCompleted(level: Long, score: Long?) = Snag.levelCompleted(level.toInt(), score?.toInt())
    override fun levelFailed(level: Long, reason: String?) = Snag.levelFailed(level.toInt(), reason)
    override fun levelQuit(level: Long) = Snag.levelQuit(level.toInt())
    override fun levelPaused() = Snag.levelPaused()
    override fun levelResumed() = Snag.levelResumed()
    override fun tutorialCompleted(seconds: Double?) = Snag.tutorialCompleted(seconds)

    // --- attribution ------------------------------------------------------------------------------------------

    // Dart already made `data` channel-safe; the native SDK dedupes, persists and retries.
    override fun setAttribution(data: Map<String, Any?>, provider: String) {
        val p = SnagAttributionProvider.fromWireValue(provider)
            ?: throw FlutterError("invalid_provider", "Unknown attribution provider '$provider': use appsflyer, adjust, branch or custom")
        Snag.setAttribution(data, p)
    }

    // --- ad revenue -------------------------------------------------------------------------------------------

    override fun trackAdRevenue(value: String, currency: String, precision: String, network: String, format: String,
                                adUnitId: String?, placement: String?) {
        val amount = value.toBigDecimalOrNull() ?: throw FlutterError("invalid_value", "Couldn't read ad revenue value '$value'")
        val p = AdRevenuePrecision.entries.firstOrNull { it.wireValue == precision } ?: AdRevenuePrecision.UNKNOWN
        Snag.trackAdRevenue(amount, currency, p, network, format, adUnitId, placement)
    }

    // --- push -------------------------------------------------------------------------------------------------

    override fun setPushToken(token: String) = Snag.setPushToken(token)

    override fun isSnagNotification(data: Map<String, Any?>): Boolean = data.containsKey("snag")

    override fun handleNotification(data: Map<String, Any?>): Boolean = Snag.handleNotification(data.stringValues())

    override fun handleRemoteMessage(data: Map<String, Any?>, title: String?, body: String?, imageUrl: String?): Boolean =
        Snag.handleRemoteMessage(context, data.stringValues(), title, body, imageUrl)

    override fun setOpensMessengerForReplies(value: Boolean) { Snag.opensMessengerForReplies = value }

    // --- messenger --------------------------------------------------------------------------------------------

    override fun unreadCount(): Long = Snag.unreadCount.toLong()

    override fun setTheme(theme: AppearanceData) {
        Snag.theme = SnagTheme(
            primary = theme.primary?.let { Color(it.toInt()) },
            onPrimary = Color(theme.onPrimary.toInt()),
            cornerRadiusDp = theme.cornerRadius.toInt(),
            colorScheme = theme.colorScheme,
        )
    }

    override fun presentMessenger(conversationId: String?, startNewConversation: Boolean) =
        Snag.presentMessenger(activity, conversationId, startNewConversation)

    override fun presentHelpCenter() = Snag.presentHelpCenter(activity)

    override fun presentArticle(id: String) = Snag.presentArticle(id, activity)

    override suspend fun presentCancelFlow(): CancelFlowResultData = suspendCancellableCoroutine { cont ->
        Snag.presentCancelFlow(activity) { r ->
            cont.resume(when (r) {
                SnagCancelFlowResult.SAVED -> CancelFlowResultData.SAVED
                SnagCancelFlowResult.PAUSED -> CancelFlowResultData.PAUSED
                SnagCancelFlowResult.CHATTING -> CancelFlowResultData.CHATTING
                SnagCancelFlowResult.PROCEEDED_TO_CANCEL -> CancelFlowResultData.PROCEEDED_TO_CANCEL
                SnagCancelFlowResult.DISMISSED -> CancelFlowResultData.DISMISSED
            })
        }
    }

    // --- in-app messages --------------------------------------------------------------------------------------

    override fun setInAppMessagesPaused(paused: Boolean) { Snag.inAppMessagesPaused = paused }

    override fun checkForInAppMessages() = Snag.checkForInAppMessages()

    private var customRewardHandler = false

    /** Custom rewards Dart has granted, waiting for the native redeem to report them. */
    private val grantedRewards: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())

    override fun setHandlers(deepLink: Boolean, paywall: Boolean, notificationOpened: Boolean, purchase: Boolean, customReward: Boolean) {
        Snag.onDeepLink = if (deepLink) { url -> toDart { onDeepLink(url) }; true } else null
        Snag.onPaywallRequested = if (paywall) { placement -> toDart { onPaywallRequested(placement) } } else null
        Snag.onNotificationOpened = if (notificationOpened) { n -> toDart { onNotificationOpened(n.toData()) } } else null
        Snag.purchaseHandler = if (purchase) { p -> askDartToPurchase(p) } else null
        customRewardHandler = customReward
        // The native handler is synchronous and Dart's answer is async, so a reward Dart already granted is let through
        // (and reported as redeemed); any other (the sheet's Redeem button) goes to Dart, then is redeemed again once
        // Dart grants it.
        Snag.referrals.onCustomReward = if (customReward) { reward ->
            if (grantedRewards.remove(reward.id)) true else {
                val api = flutterApi
                if (api != null) scope.launch {
                    val ok = runCatching { api.onCustomReward(reward.toData()) }.getOrDefault(false)
                    if (!ok) return@launch
                    grantedRewards.add(reward.id)
                    try { Snag.referrals.redeem(reward, activity) } catch (e: Exception) {
                        android.util.Log.w("Snag", "Couldn't report the custom reward: ${e.message}")
                    } finally { grantedRewards.remove(reward.id) }
                }
                false
            }
        } else null
    }

    private suspend fun askDartToPurchase(p: SnagOfferPurchase): Boolean = withContext(Dispatchers.Main) {
        val api = flutterApi ?: return@withContext false
        api.purchase(OfferPurchaseData(p.offer.toData(), p.obfuscatedAccountId, null))
    }

    /** Fire-and-forget call into Dart, on the main thread. */
    private fun toDart(call: suspend SnagFlutterApi.() -> Unit) {
        val api = flutterApi ?: return
        scope.launch { runCatching { api.call() }.onFailure { android.util.Log.w("Snag", "Flutter callback failed: ${it.message}") } }
    }

    // --- retention --------------------------------------------------------------------------------------------

    override suspend fun redeemOffer(idOrKey: String): Boolean {
        val a = activity ?: throw FlutterError("no_activity", "No activity to show Google Play")
        return await { Snag.redeemOffer(a, idOrKey, completion = it) }
    }

    override suspend fun syncPurchases() = await { Snag.syncPurchases(it) }

    override suspend fun reportPurchase(productId: String, purchaseToken: String?, orderId: String?) =
        await<Unit> { Snag.reportPurchase(purchaseToken ?: "", productId, orderId, it) }

    // --- referrals --------------------------------------------------------------------------------------------

    override suspend fun referralInfo(): ReferralInfoData = native { Snag.referrals.info() }.toData()

    override suspend fun claimReferral(code: String, source: ReferralSourceData): ReferralClaimResultData {
        val s = when (source) {
            ReferralSourceData.MANUAL -> SnagReferralSource.MANUAL
            ReferralSourceData.LINK -> SnagReferralSource.LINK
            ReferralSourceData.INSTALL_REFERRER -> SnagReferralSource.INSTALL_REFERRER
        }
        return native { Snag.referrals.claim(code, s) }.toData()
    }

    override fun handleReferralLink(url: String): Boolean = Snag.referrals.handle(url)

    override fun shareReferral() {
        val a = activity ?: throw FlutterError("no_activity", "No activity to show the share sheet from")
        Snag.referrals.share(a)
    }

    override suspend fun redeemReferralReward(reward: ReferralRewardData): Boolean {
        val r = reward.toNative()
        if (!r.isRedeemable) return false
        val api = flutterApi
        if (r.kind == "custom" && customRewardHandler && api != null) {
            // Ask Dart first; the native handler then lets this id through and Snag reports it as redeemed.
            if (!api.onCustomReward(reward)) return false
            grantedRewards.add(r.id)
            try { return native { Snag.referrals.redeem(r, activity) } } finally { grantedRewards.remove(r.id) }
        }
        return native { Snag.referrals.redeem(r, activity) }
    }

    override fun markReferralRewardShown(reward: ReferralRewardData) = Snag.referrals.markShown(reward.toNative())

    override fun presentReferralSheet() = Snag.referrals.presentSheet(activity)

    // --- feature flags and remote config ----------------------------------------------------------------------

    override fun flag(key: String, defaultValue: Boolean): Boolean = Snag.flag(key, defaultValue)

    override fun configString(key: String, defaultValue: String): String = Snag.config(key, defaultValue)

    override fun configInt(key: String, defaultValue: Long): Long = Snag.config(key, defaultValue)

    override fun configDouble(key: String, defaultValue: Double): Double = Snag.config(key, defaultValue)

    override fun configJson(key: String): Any? = Snag.configJson(key).toChannelValue()

    override fun flagVariant(key: String): String? = Snag.flagVariant(key)

    override fun flags(): Map<String, Any?> = Snag.flags().toChannelMap()

    override suspend fun refreshFlags(): Map<String, Any?> = await<Map<String, Any?>> { Snag.refreshFlags(it) }.toChannelMap()

    /** One native listener, registered while Dart's `Snag.flagsChanged` has listeners. */
    private var flagsListener: Closeable? = null

    override fun setFlagsListening(listening: Boolean) {
        if (listening) {
            if (flagsListener == null) flagsListener = Snag.addFlagsListener { flags -> toDart { onFlagsChanged(flags.toChannelMap()) } }
        } else {
            flagsListener?.close()
            flagsListener = null
        }
    }
}

/** Runs a suspend native call; native errors become [FlutterError]s with a stable code. */
private suspend fun <T> native(call: suspend () -> T): T = try { call() } catch (e: kotlinx.coroutines.CancellationException) {
    throw e
} catch (e: Throwable) {
    throw e.toFlutterError()
}

/** Awaits a native completion callback; native errors become [FlutterError]s with a stable code. */
private suspend fun <T> await(call: ((Result<T>) -> Unit) -> Unit): T = suspendCancellableCoroutine { cont ->
    call { r -> r.fold({ cont.resume(it) }, { cont.resumeWithException(it.toFlutterError()) }) }
}

private fun Throwable.toFlutterError(): FlutterError = when (this) {
    is FlutterError -> this
    is SnagError.NotConfigured -> FlutterError("not_configured", message)
    is SnagError.Api -> FlutterError(code, message, status)
    is SnagError.Network -> FlutterError("network", message)
    is SnagError.InvalidEventName -> FlutterError("invalid_event_name", message)
    is SnagError.Decoding -> FlutterError("decoding", message)
    else -> FlutterError("snag_error", message ?: toString())
}

// --- conversions -------------------------------------------------------------------------------------------------

private fun TraitsData.toNative() = SnagTraits(email, name, phone, avatarUrl, attributes?.mapKeys { it.key.toString() })

private fun SnagUser.toData() = UserData(
    id = id, userId = userId, anonymous = anonymous, email = email, name = name, avatarUrl = avatarUrl,
    attributes = attributes.mapValues { it.value.toPlain() }, appAccountToken = appAccountToken,
)

private fun SnagOffer.toData() = OfferData(
    id, key, title, body, cta, price, was, productId, iosOfferId, androidOfferId, androidBasePlanId, offerType,
)

private fun SnagReferralReward.toData() = ReferralRewardData(
    id = id, role = role, kind = kind, label = label, status = status, code = code, redeemUrl = redeemUrl,
    offerId = offerId, value = value, createdAtMillis = createdAt.toEpochMilli(),
)

private fun ReferralRewardData.toNative() = SnagReferralReward(
    id = id, role = role, kind = kind, label = label, status = status, code = code, redeemUrl = redeemUrl,
    offerId = offerId, value = value, createdAt = Instant.ofEpochMilli(createdAtMillis),
)

private fun SnagReferralRewardSummary.toData() = ReferralRewardSummaryData(kind, label)

private fun SnagReferralInfo.toData() = ReferralInfoData(
    enabled = enabled, code = code, url = url, shareText = shareText, inviteeReward = inviteeReward.toData(),
    referrerReward = referrerReward.toData(), invited = invited.toLong(), qualified = qualified.toLong(),
    referredBy = referredBy, rewards = rewards.map { it.toData() },
)

private fun SnagReferralClaimResult.toData() = ReferralClaimResultData(status, rejectReason, reward?.toData())

private fun SnagNotification.toData() = NotificationData(
    kind = NotificationKindData.entries[kind.ordinal], deliveryId = deliveryId, conversationId = conversationId,
    messageId = messageId, link = link, sourceId = sourceId,
)

/** Flag values for the channel: `org.json` objects and arrays become maps and lists, `JSONObject.NULL` null. */
private fun Any?.toChannelValue(): Any? = when (this) {
    null, JSONObject.NULL -> null
    is JSONObject -> keys().asSequence().associateWith { opt(it).toChannelValue() }
    is JSONArray -> (0 until length()).map { opt(it).toChannelValue() }
    else -> this
}

private fun Map<String, Any?>.toChannelMap(): Map<String, Any?> = mapValues { it.value.toChannelValue() }

private fun JsonElement.toPlain(): Any? = when (this) {
    is JsonNull -> null
    is JsonObject -> mapValues { it.value.toPlain() }
    is JsonArray -> map { it.toPlain() }
    is JsonPrimitive -> if (isString) content else booleanOrNull ?: longOrNull ?: doubleOrNull ?: content
}

/** FCM data is all strings; a `snag` payload that arrives as a map (re-sent from Dart) goes back to JSON. */
private fun Map<String, Any?>.stringValues(): Map<String, String> = entries.mapNotNull { (k, v) ->
    when (v) {
        null -> null
        is String -> k to v
        is Map<*, *> -> k to JSONObject(v).toString()
        else -> k to v.toString()
    }
}.toMap()
