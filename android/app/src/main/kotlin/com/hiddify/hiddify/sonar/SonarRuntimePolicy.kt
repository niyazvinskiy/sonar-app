package com.hiddify.hiddify.sonar

import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

internal class SonarServiceLifecycle {
    private val generation = AtomicLong()
    private val core = Mutex()
    fun current(): Long = generation.get()
    fun beginStart(): Long = generation.incrementAndGet()
    fun invalidate() { generation.incrementAndGet() }
    fun isCurrent(value: Long): Boolean = generation.get() == value
    suspend fun start(value: Long, block: suspend () -> Unit) {
        core.withLock { if (isCurrent(value)) block() }
    }
    suspend fun stop(block: suspend () -> Unit) { core.withLock { block() } }
}

internal class SonarUnderlyingNetwork<T>(private val update: (T?, String?) -> Unit) {
    var network: T? = null
        private set
    var interfaceName: String? = null
        private set
    fun available(value: T) {
        if (network == value) return
        network = value
        interfaceName = null
        update(value, null)
    }
    fun properties(value: T, name: String?) {
        if (value != network || name.isNullOrBlank() || interfaceName == name) return
        interfaceName = name
        update(value, name)
    }
    fun lost(value: T) { if (network == value) { network = null; interfaceName = null; update(null, null) } }
    fun reset() { network = null; interfaceName = null }
}

internal fun shouldStartSonarService(systemRestart: Boolean, wanted: Boolean): Boolean = !systemRestart || wanted

internal fun reportSonarInterface(
    name: String,
    index: () -> Int?,
    update: (String, Int) -> Unit,
    retryPause: () -> Unit,
) {
    repeat(10) {
        val found = index()
        if (found != null && found > 0) {
            update(name, found)
            return
        }
        if (it < 9) retryPause()
    }
}
