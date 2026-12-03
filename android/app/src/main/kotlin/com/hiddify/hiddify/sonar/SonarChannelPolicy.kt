package com.hiddify.hiddify.sonar

internal data class SonarChannel(val tag: String, val name: String, val delay: Int, val testedAt: Any?) {
    val reachable get() = delay in 1 until 65000
    val priority get() = when {
        name.contains("Основной") -> 0
        name.contains("UDP") || name.contains("Игры") -> 2
        name.contains("Запасной") -> 1
        else -> 3
    }
}

internal data class SonarChannelSnapshot(val group: String, val selected: String, val channels: List<SonarChannel>) {
    fun fresh(channel: SonarChannel): Boolean = channel.testedAt != null &&
        channels.any { it.tag == channel.tag && it.testedAt != channel.testedAt }
}

internal class SonarChannelPolicy {
    private var selected: Pair<String, String>? = null
    private var failures = 0

    fun reset() {
        selected = null
        failures = 0
    }

    fun initial(snapshot: SonarChannelSnapshot): String? {
        if (snapshot.channels.any { it.tag == snapshot.selected }) return null
        reset()
        val channels = snapshot.channels.sortedBy { it.priority }
        return (channels.firstOrNull { it.reachable } ?: channels.firstOrNull { it.delay == 0 }
            ?: channels.firstOrNull())?.tag
    }

    fun backup(before: SonarChannelSnapshot, after: SonarChannelSnapshot): String? {
        val current = before.group to before.selected
        if (current != (after.group to after.selected)) {
            reset()
            return null
        }
        if (selected != current) {
            selected = current
            failures = 0
        }
        val live = after.channels.filter { it.reachable && before.fresh(it) }
        if (live.any { it.tag == before.selected }) {
            failures = 0
            return null
        }
        if (++failures < 2) return null
        return live.filter { it.tag != before.selected }.minByOrNull { it.priority }?.tag
    }
}
