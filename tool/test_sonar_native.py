"""Run Sonar's actual native Kotlin policies with real GitHub JSON fixtures.

Requires Java 17+; downloads a pinned Kotlin compiler and JSON JVM implementation
to the temporary tools cache. No Android SDK, emulator or production network
configuration is used by the tests.
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import urllib.request
import zipfile


ROOT = Path(__file__).resolve().parents[1]
CACHE = Path(tempfile.gettempdir()) / "sonar-native-test-tools"


def dependency(name: str, url: str, sha256: str) -> Path:
    CACHE.mkdir(parents=True, exist_ok=True)
    target = CACHE / name
    if not target.is_file() or hashlib.sha256(target.read_bytes()).hexdigest() != sha256:
        temporary = target.with_suffix(target.suffix + ".download")
        with urllib.request.urlopen(url, timeout=120) as source, temporary.open("wb") as output:
            shutil.copyfileobj(source, output)
        if hashlib.sha256(temporary.read_bytes()).hexdigest() != sha256:
            temporary.unlink()
            raise RuntimeError(f"Checksum mismatch: {name}")
        temporary.replace(target)
    return target


def main() -> None:
    java_home = os.environ.get("JAVA_HOME")
    java = str(Path(java_home) / "bin" / ("java.exe" if os.name == "nt" else "java")) if java_home else shutil.which("java")
    if not java:
        raise RuntimeError("Java 17+ is required; set JAVA_HOME or install a JDK")
    archive = dependency(
        "kotlin-compiler-2.1.0.zip",
        "https://github.com/JetBrains/kotlin/releases/download/v2.1.0/kotlin-compiler-2.1.0.zip",
        "b6698d5728ad8f9edcdd01617d638073191d8a03139cc538a391b4e3759ad297",
    )
    compiler = CACHE / "kotlin-2.1.0" / "kotlinc"
    if not (compiler / "lib" / "kotlin-compiler.jar").is_file():
        with zipfile.ZipFile(archive) as source:
            source.extractall(compiler.parent)
    json = dependency(
        "json-20240303.jar",
        "https://repo.maven.apache.org/maven2/org/json/json/20240303/json-20240303.jar",
        "3cf6cd6892e32e2b4c1c39e0f52f5248a2f5b37646fdfbb79a66b46b618414ed",
    )
    output = ROOT / "build" / "native-tests"
    output.mkdir(parents=True, exist_ok=True)
    jar = output / "sonar-native-tests.jar"
    sources = ROOT / "android/app/src/main/kotlin/com/hiddify/hiddify/sonar"
    coroutines = compiler / "lib" / "kotlinx-coroutines-core-jvm.jar"
    subprocess.run([
        java, f"-Dkotlin.home={compiler}", "-cp", str(compiler / "lib" / "*"),
        "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler", "-jvm-target", "17",
        str(sources / "SonarReleaseSelection.kt"), str(sources / "SonarRuntimePolicy.kt"),
        str(sources / "SonarChannelPolicy.kt"),
        str(ROOT / "test/native/SonarNativeTest.kt"),
        "-cp", os.pathsep.join([str(json), str(coroutines)]), "-include-runtime", "-d", str(jar),
    ], check=True, cwd=ROOT)
    subprocess.run([
        java, "-cp", os.pathsep.join([str(jar), str(json), str(coroutines)]),
        "com.hiddify.hiddify.sonar.SonarNativeTestKt",
    ], check=True, cwd=ROOT)


if __name__ == "__main__":
    main()
