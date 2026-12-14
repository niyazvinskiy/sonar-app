"""Build the portable bundle from Flutter's portable-mode Windows output."""
from pathlib import Path
import sys
import zipfile


def verify(path):
    with zipfile.ZipFile(path) as archive:
        for item in ("Sonar.exe", "HiddifyCli.exe", "flutter_windows.dll",
                     "hiddify-core.dll", "data/app.so",
                     "data/flutter_assets/assets/images/sonar-earth.png"):
            if archive.getinfo("Sonar/" + item).file_size <= 0:
                raise ValueError(f"Empty portable component: {item}")
        if archive.testzip() is not None:
            raise ValueError("Invalid portable ZIP")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--verify"]:
        verify(sys.argv[2])
    else:
        bundle = Path("build/windows/x64/runner/Release")
        if not (bundle / "Sonar.exe").is_file():
            raise FileNotFoundError(bundle)
        destination = Path("dist/portable/Sonar.zip")
        destination.parent.mkdir(exist_ok=True, parents=True)
        with zipfile.ZipFile(destination, "w", zipfile.ZIP_DEFLATED) as archive:
            for item in sorted(bundle.rglob("*")):
                if item.is_file() and item.suffix.lower() != ".pdb":
                    archive.write(item, Path("Sonar") / item.relative_to(bundle))
        verify(destination)
