package com.hiddify.hiddify.sonar

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest

internal fun sonarReleaseAsset(release: JSONObject, assetName: String): JSONObject? {
    val assets = release.optJSONArray("assets") ?: return null
    val names = if (assetName.startsWith("Sonar-Android-")) listOf(assetName, "Sonar-Android-universal.apk") else listOf(assetName)
    for (name in names) {
        for (i in 0 until assets.length()) {
            val asset = assets.optJSONObject(i) ?: continue
            if (asset.optString("name") == name) return asset
        }
    }
    return null
}

internal fun findSonarRelease(assetName: String, fetch: (String) -> String): JSONObject? {
    fun compatible(release: JSONObject): Boolean =
        !release.optBoolean("draft") && !release.optBoolean("prerelease") &&
            sonarReleaseVersion(release.optString("tag_name")) != null &&
            sonarReleaseAsset(release, assetName) != null
    val latest = JSONObject(fetch("/releases/latest"))
    if (compatible(latest)) return latest
    var best: JSONObject? = null
    for (page in 1..3) {
        val releases = JSONArray(fetch("/releases?per_page=30&page=$page"))
        for (i in 0 until releases.length()) {
            val candidate = releases.optJSONObject(i) ?: continue
            if (compatible(candidate) && (best == null || newerSonarRelease(candidate.optString("tag_name"), best.optString("tag_name")))) {
                best = candidate
            }
        }
        if (releases.length() < 30) break
    }
    return best
}

private fun sonarReleaseVersion(tag: String): List<Long>? {
    val match = Regex("^(?:sonar-)?v?(\\d+)\\.(\\d+)\\.(\\d+)(?:\\+\\d+)?$").matchEntire(tag) ?: return null
    return match.groupValues.drop(1).map { it.toLongOrNull() ?: return null }
}

internal fun newerSonarRelease(latest: String, current: String): Boolean {
    val a = sonarReleaseVersion(latest) ?: return false
    val b = sonarReleaseVersion(current) ?: return false
    for (i in a.indices) if (a[i] != b[i]) return a[i] > b[i]
    return false
}

internal fun verifySonarApk(file: File, size: Long, digest: String?): Boolean {
    require(size > 0) { "Размер обновления не указан" }
    if (!file.isFile || file.length() != size) return false
    if (digest == null) return true // GitHub did not expose a digest on older releases.
    val expected = Regex("^sha256:([a-fA-F0-9]{64})$").matchEntire(digest)?.groupValues?.get(1)
        ?: error("Некорректная SHA256 обновления")
    val hash = MessageDigest.getInstance("SHA-256")
    file.inputStream().use { input ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            hash.update(buffer, 0, count)
        }
    }
    val actual = hash.digest().joinToString("") { "%02x".format(it) }
    return actual.equals(expected, ignoreCase = true)
}

internal fun sonarApkAppend(code: Int, have: Long, size: Long, range: String?): Boolean {
    if (code == 200) return false
    check(code == 206 && have in 1 until size && range == "bytes $have-${size - 1}/$size") {
        "Сервер вернул неверный диапазон обновления"
    }
    return true
}
