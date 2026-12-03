package com.hiddify.hiddify.sonar

import android.content.Context
import android.util.Log
import com.hiddify.core.api.v2.hcommon.Empty
import com.hiddify.core.api.v2.hcommon.ResponseCode
import com.hiddify.core.api.v2.hcore.CoreClient
import com.hiddify.core.api.v2.hcore.OutboundGroup
import com.hiddify.core.api.v2.hcore.SelectOutboundRequest
import com.hiddify.core.api.v2.hcore.UrlTestRequest
import com.hiddify.hiddify.Settings
import com.hiddify.hiddify.bg.DefaultNetworkMonitor
import com.hiddify.hiddify.utils.GrpcClientProvider
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withTimeoutOrNull

/** Owns automatic selection even when Android runs the VPN without a Flutter activity. */
internal class SonarChannelMonitor(context: Context) {
    private val preferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
    private val policy = SonarChannelPolicy()

    private fun canProbe() = Settings.startedByUser && DefaultNetworkMonitor.defaultNetwork != null &&
        preferences.getString("flutter.sonar_channel", "").isNullOrEmpty()

    suspend fun run() {
        val client = GrpcClientProvider.grpcClient.create(CoreClient::class)
        delay(6_000)
        while (true) {
            currentCoroutineContext().ensureActive()
            try {
                if (canProbe()) check(client) else policy.reset()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.d("A/SonarChannelMonitor", "Could not check channels", e)
            }
            delay(20_000)
        }
    }

    private fun OutboundGroup.snapshot() = SonarChannelSnapshot(tag, selected, items
        .filter { it.is_visible && !it.is_group }
        .map { SonarChannel(it.tag, it.tag_display.ifEmpty { it.tag }, it.url_test_delay, it.url_test_time) })

    private suspend fun check(client: CoreClient) = coroutineScope {
        val stream = client.OutboundsInfo()
        val (requests, responses) = stream.executeIn(this)
        try {
            val before = withTimeoutOrNull(8_000) {
                requests.send(Empty())
                requests.close()
                responses.receiveCatching().getOrNull()?.items?.firstOrNull()?.snapshot()
            } ?: return@coroutineScope
            if (before.channels.isEmpty() || !canProbe()) return@coroutineScope
            val initial = policy.initial(before)
            if (initial != null) {
                select(client, before.group, initial)
                return@coroutineScope
            }
            val probe = client.UrlTest()
            probe.timeout.timeout(8, TimeUnit.SECONDS)
            if (probe.execute(UrlTestRequest(tag = before.group)).code != ResponseCode.OK) return@coroutineScope

            var latest = before
            withTimeoutOrNull(70_000) {
                for (response in responses) {
                    latest = response.items.firstOrNull()?.snapshot() ?: break
                    if (!canProbe() || latest.group != before.group || latest.selected != before.selected ||
                        before.channels.all { old -> latest.channels.any { it.tag == old.tag && before.fresh(it) } }) break
                }
            }
            if (!canProbe()) {
                policy.reset()
                return@coroutineScope
            }
            policy.backup(before, latest)?.let { select(client, before.group, it) }
        } finally {
            stream.cancel()
            requests.close()
            responses.cancel()
        }
    }

    private suspend fun select(client: CoreClient, group: String, tag: String) {
        currentCoroutineContext().ensureActive()
        if (!canProbe()) return
        val call = client.SelectOutbound()
        call.timeout.timeout(8, TimeUnit.SECONDS)
        call.execute(SelectOutboundRequest(group_tag = group, outbound_tag = tag))
    }
}
