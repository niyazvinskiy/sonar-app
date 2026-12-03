package com.hiddify.hiddify.sonar

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield

private var passed = 0
private var failed = 0
private fun test(name: String, run: () -> Unit) {
    try { run(); passed++; println("PASS $name") }
    catch (e: Throwable) { failed++; println("FAIL $name: ${e.message}") }
}
private fun release(tag: String, asset: String, draft: Boolean = false, prerelease: Boolean = false): String =
    """{"tag_name":"$tag","draft":$draft,"prerelease":$prerelease,"assets":[{"name":"$asset","size":3,"state":"uploaded","digest":"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad","browser_download_url":"https://github.com/example/releases/download/$tag/$asset"}]}"""

fun main() {
    val apk = "Sonar-Android-arm64.apk"
    val exe = "Sonar-Windows-Setup-x64.exe"
    test("Android sees last compatible APK behind Windows-only latest") {
        val result = findSonarRelease(apk) { path ->
            if (path == "/releases/latest") release("sonar-v1.4.1", exe)
            else "[${release("sonar-v1.4.1", exe)},${release("sonar-v1.4.0", apk)}]"
        }
        check(result?.getString("tag_name") == "sonar-v1.4.0")
    }
    test("background updater rejects same-size corrupted APK") {
        val file = File.createTempFile("sonar-native-test", ".apk")
        try {
            file.writeText("abd")
            check(!verifySonarApk(file, 3, "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"))
        } finally { file.delete() }
    }
    test("OS restart respects a manual stop saved before the process died") {
        check(!shouldStartSonarService(systemRestart = true, wanted = false))
    }
    test("resumed APK rejects a response for the wrong byte range") {
        check(runCatching { sonarApkAppend(206, 3, 6, "bytes 0-5/6") }.isFailure)
    }
    test("one successful interface lookup sends exactly one core notification") {
        var updates = 0
        reportSonarInterface("wlan0", { 5 }, { name, index ->
            check(name == "wlan0" && index == 5); updates++
        }, { error("successful lookup must not sleep") })
        check(updates == 1) { "expected one update, got $updates" }
    }
    test("stable compatible latest avoids history requests") {
        val result = findSonarRelease(exe) { path ->
            check(path == "/releases/latest")
            release("sonar-v1.4.1", exe)
        }
        check(result?.getString("tag_name") == "sonar-v1.4.1")
    }
    test("Android chooses universal APK in newest release instead of an older ABI-specific APK") {
        val result = findSonarRelease(apk) { path ->
            if (path == "/releases/latest") release("sonar-v1.5.0", "Sonar-Android-universal.apk")
            else "[${release("sonar-v1.4.0", apk)}]"
        }
        check(result?.getString("tag_name") == "sonar-v1.5.0")
    }
    test("release selection skips drafts prereleases malformed versions and other architectures") {
        val result = findSonarRelease(apk) { path ->
            if (path == "/releases/latest") release("sonar-v2.0.0", exe)
            else "[${release("sonar-v9.0.0", apk, draft = true)},${release("sonar-v8.0.0", apk, prerelease = true)}," +
                "${release("sonar-v7.0.0-beta.1", apk)},${release("draft", apk)}," +
                "${release("sonar-v6.0.0", "Sonar-Android-x86_64.apk")},${release("sonar-v1.4.0", apk)},${release("sonar-v1.3.2", apk)}]"
        }
        check(result?.getString("tag_name") == "sonar-v1.4.0")
    }
    test("no compatible release returns null") {
        check(findSonarRelease(apk) { path -> if (path == "/releases/latest") release("sonar-v1.4.1", exe) else "[]" } == null)
    }
    test("release history includes later pages and stops after 90 entries") {
        val requests = mutableListOf<String>()
        val result = findSonarRelease(apk) { path ->
            requests += path
            if (path == "/releases/latest") release("sonar-v2.0.0", exe)
            else (1..30).joinToString(",", "[", "]") {
                if (path.endsWith("page=3") && it == 30) release("sonar-v1.4.0", apk) else release("sonar-v1.3.0", exe)
            }
        }
        check(requests == listOf("/releases/latest", "/releases?per_page=30&page=1", "/releases?per_page=30&page=2", "/releases?per_page=30&page=3"))
        check(result?.getString("tag_name") == "sonar-v1.4.0")
    }
    test("failed release history propagates for route retry") {
        check(runCatching { findSonarRelease(apk) { path ->
            if (path == "/releases/latest") release("sonar-v1.4.1", exe) else error("offline")
        } }.isFailure)
    }
    test("version comparison orders minor and patch numerically") {
        check(newerSonarRelease("sonar-v1.10.0", "1.9.9"))
        check(newerSonarRelease("1.4.1", "1.4.0+99"))
        check(!newerSonarRelease("1.4.0+100", "1.4.0+1"))
        check(!newerSonarRelease("1.3.9", "1.4.0"))
        check(!newerSonarRelease("1.5.0-beta.1", "1.4.0"))
    }
    test("verified APK accepts a correct SHA256 and old releases without a digest") {
        val file = File.createTempFile("sonar-native-test", ".apk")
        try {
            file.writeText("abc")
            check(verifySonarApk(file, 3, "sha256:BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"))
            check(verifySonarApk(file, 3, null))
            check(!verifySonarApk(file, 4, null))
            check(runCatching { verifySonarApk(file, 0, null) }.isFailure)
            check(runCatching { verifySonarApk(file, 3, "sha256:bad") }.isFailure)
        } finally { file.delete() }
    }
    test("APK range handles full restart and exact append response") {
        check(!sonarApkAppend(200, 3, 6, null))
        check(sonarApkAppend(206, 3, 6, "bytes 3-5/6"))
        check(runCatching { sonarApkAppend(206, 3, 6, null) }.isFailure)
        check(runCatching { sonarApkAppend(206, 0, 6, "bytes 0-5/6") }.isFailure)
        check(runCatching { sonarApkAppend(206, 3, 6, "bytes 3-5/7") }.isFailure)
    }
    test("wanted VPN restarts and explicit user starts remain possible") {
        check(shouldStartSonarService(systemRestart = true, wanted = true))
        check(shouldStartSonarService(systemRestart = false, wanted = false))
        check(shouldStartSonarService(systemRestart = false, wanted = true))
    }
    test("temporary interface disappearance retries then reports once") {
        var lookups = 0
        var pauses = 0
        var updates = 0
        reportSonarInterface("rmnet0", { if (++lookups < 3) null else 9 }, { name, index ->
            check(name == "rmnet0" && index == 9); updates++
        }, { pauses++ })
        check(lookups == 3 && pauses == 2 && updates == 1)
    }
    test("missing interface retries a bounded number without sending invalid indices") {
        var lookups = 0
        var pauses = 0
        reportSonarInterface("wlan0", { lookups++; -1 }, { _, _ -> error("invalid interface reported") }, { pauses++ })
        check(lookups == 10 && pauses == 9)
    }
    test("a queued old startup cannot set up the core after manual stop") {
        runBlocking {
            val lifecycle = SonarServiceLifecycle()
            val old = lifecycle.beginStart()
            lifecycle.invalidate()
            var setups = 0
            lifecycle.stop { }
            lifecycle.start(old) { setups++ }
            check(setups == 0)
        }
    }
    test("manual stop waits for a native setup already in flight and prevents stale publication") {
        runBlocking {
            val lifecycle = SonarServiceLifecycle()
            val old = lifecycle.beginStart()
            val resumeSetup = CompletableDeferred<Unit>()
            val events = mutableListOf<String>()
            val starting = launch(start = CoroutineStart.UNDISPATCHED) {
                lifecycle.start(old) {
                    events += "setup"
                    resumeSetup.await()
                    if (lifecycle.isCurrent(old)) events += "started"
                }
            }
            lifecycle.invalidate()
            val stopping = launch(start = CoroutineStart.UNDISPATCHED) {
                lifecycle.stop { events += "close" }
            }
            yield()
            check(events == listOf("setup")) { "close raced native setup: $events" }
            resumeSetup.complete(Unit)
            starting.join()
            stopping.join()
            check(events == listOf("setup", "close")) { "stale startup published after stop: $events" }
        }
    }
    test("new user connection invalidates an obsolete startup generation") {
        val lifecycle = SonarServiceLifecycle()
        val old = lifecycle.beginStart()
        lifecycle.invalidate()
        val current = lifecycle.beginStart()
        check(!lifecycle.isCurrent(old))
        check(lifecycle.isCurrent(current))
    }
    test("initial network with unavailable properties reports exactly once when ordered properties arrive") {
        val names = mutableListOf<String>()
        val state = SonarUnderlyingNetwork<Int> { _, name -> if (name != null) names += name }
        state.available(1)
        state.properties(1, null)
        check(names.isEmpty())
        state.properties(1, "wlan0")
        state.properties(1, "wlan0")
        check(names == listOf("wlan0")) { "ordered interface was not reported exactly once: $names" }
    }
    test("old network loss and properties cannot overwrite a new default network") {
        val names = mutableListOf<String?>()
        val state = SonarUnderlyingNetwork<Int> { _, name -> names += name }
        state.available(1)
        state.properties(1, "wlan0")
        state.available(2)
        state.properties(2, "rmnet0")
        state.lost(1)
        state.properties(1, "wlan0")
        check(state.network == 2 && state.interfaceName == "rmnet0")
        state.lost(2)
        check(state.network == null && state.interfaceName == null)
        check(names.last() == null)
    }
    fun snapshot(time: Int, main: Int = 65535, reserve: Int = 120, selected: String = "main") =
        SonarChannelSnapshot("select", selected, listOf(
            SonarChannel("main", "Основной", main, time),
            SonarChannel("reserve", "Запасной", reserve, time),
        ))
    test("background failover needs two failures and a freshly reachable alternative") {
        val policy = SonarChannelPolicy()
        check(policy.backup(snapshot(1), snapshot(2)) == null)
        check(policy.backup(snapshot(2), snapshot(2)) == null)
        check(policy.backup(snapshot(2), snapshot(3)) == "reserve")
    }
    test("background failover keeps a slow working channel and honors a newer selection") {
        val policy = SonarChannelPolicy()
        check(policy.backup(snapshot(1), snapshot(2)) == null)
        check(policy.backup(snapshot(2), snapshot(3, main = 45000)) == null)
        check(policy.backup(snapshot(3), snapshot(4)) == null)
        check(policy.backup(snapshot(4), snapshot(5, selected = "reserve")) == null)
        check(policy.backup(snapshot(5), snapshot(6)) == null)
    }
    test("background initialization uses a responding channel ahead of an untested one") {
        val policy = SonarChannelPolicy()
        check(policy.initial(snapshot(1, main = 0, selected = "round-robin")) == "reserve")
        check(policy.initial(snapshot(1, main = 0)) == null)
    }
    println("$passed passed; $failed failed")
    check(failed == 0)
}
