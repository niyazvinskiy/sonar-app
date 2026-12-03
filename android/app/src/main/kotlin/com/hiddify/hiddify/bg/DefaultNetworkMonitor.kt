package com.hiddify.hiddify.bg

import android.net.Network
import com.hiddify.core.libbox.InterfaceUpdateListener
import com.hiddify.hiddify.sonar.reportSonarInterface
import java.net.NetworkInterface

object DefaultNetworkMonitor {

    @Volatile
    var defaultNetwork: Network? = null
        private set
    private var defaultInterfaceName: String? = null
    private var listener: InterfaceUpdateListener? = null

    suspend fun start() {
        defaultNetwork = null
        defaultInterfaceName = null
        DefaultNetworkListener.start(this) { network, name ->
            defaultNetwork = network
            defaultInterfaceName = name
            checkDefaultInterfaceUpdate(network, name)
        }
        // The listener requests the underlying (non-VPN) network. activeNetwork
        // can still refer to a VPN being replaced during a restart.
    }

    suspend fun stop() {
        DefaultNetworkListener.stop(this)
        defaultNetwork = null
        defaultInterfaceName = null
    }

    suspend fun require(): Network {
        val network = defaultNetwork
        if (network != null) {
            return network
        }
        return DefaultNetworkListener.get()
    }

    fun setListener(listener: InterfaceUpdateListener?) {
        this.listener = listener
        checkDefaultInterfaceUpdate(defaultNetwork, defaultInterfaceName)
    }

    private fun checkDefaultInterfaceUpdate(newNetwork: Network?, interfaceName: String?) {
        val listener = listener ?: return
        if (newNetwork != null) {
            reportSonarInterface(
                interfaceName ?: return,
                index = { runCatching { NetworkInterface.getByName(interfaceName)?.index }.getOrNull() },
                update = { name, index -> listener.updateDefaultInterface(name, index, false, false) },
                retryPause = { Thread.sleep(100) },
            )
        } else {
            listener.updateDefaultInterface("", -1, false, false)
        }
    }
}
