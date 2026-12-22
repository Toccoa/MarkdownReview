from pathlib import Path
import subprocess

# dmgbuild supplies 'defines'. Keep icon positions in Finder points from the top left.
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon = app + "/Contents/Resources/AppIcon.icns"
background = defines["background"]
window_rect = ((180, 120), (700, 480))
icon_size = 112
text_size = 14
icon_locations = {"墨页.app": (185, 176), "Applications": (515, 176)}
format = "UDZO"


def create_hook(mount_point, options):
    # FinderInfo attributes (e.g. forced extension hiding) invalidate strict verification.
    volume = Path(mount_point)
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", volume / "墨页.app"], check=True)
    binary = volume / "墨页.app/Contents/MacOS/MarkdownReview"
    actual = subprocess.check_output(["/usr/bin/lipo", "-archs", binary], text=True).strip()
    if actual != defines["arch"]:
        raise ValueError(f"安装包架构不匹配: {actual}")
    if (volume / "Applications").readlink() != Path("/Applications"):
        raise ValueError("应用程序快捷方式无效")
