"""Start the loopback-only fixtures used by the integration tests.

  python3 -I fixtures.py <work dir>

* http://127.0.0.1:18555/audio.mp4 and /video.mp4 (focused_audio_test):
  a blue clip with a silent AAC track, and the same clip without audio.
* rtsp://127.0.0.1:18554/test (playback_test): mediamtx (MEDIAMTX_VERSION,
  checked against the release's sha256 list) fed by an ffmpeg test pattern.

Needs ffmpeg and ffprobe on PATH. The servers keep running after this script
exits; their logs go to <work dir>/*.log. Nothing listens beyond 127.0.0.1.
"""

import hashlib
import os
import platform
import socket
import subprocess
import sys
import tarfile
import time
import urllib.request
import zipfile
from pathlib import Path

HTTP_PORT = 18555
RTSP_PORT = 18554
STREAM = f"rtsp://127.0.0.1:{RTSP_PORT}/test"
CONFIG = f"""\
logLevel: warn
rtspAddress: 127.0.0.1:{RTSP_PORT}
rtspTransports: [tcp]
rtmp: no
hls: no
webrtc: no
srt: no
moq: no
paths:
  test:
    source: publisher
"""


def run(*args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True)


def start(args, log):
    """Start a process that outlives this script and the CI step."""
    out = open(log, "wb")
    if os.name == "nt":
        flags = subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP
        try:
            return subprocess.Popen(args, stdout=out, stderr=out, stdin=subprocess.DEVNULL,
                                    creationflags=flags | subprocess.CREATE_BREAKAWAY_FROM_JOB)
        except OSError:
            return subprocess.Popen(args, stdout=out, stderr=out, stdin=subprocess.DEVNULL,
                                    creationflags=flags)
    return subprocess.Popen(args, stdout=out, stderr=out, stdin=subprocess.DEVNULL,
                            start_new_session=True)


def wait_port(port, what):
    for _ in range(60):
        try:
            socket.create_connection(("127.0.0.1", port), timeout=1).close()
            return
        except OSError:
            time.sleep(0.5)
    sys.exit(f"{what} did not start on port {port}")


def mediamtx(work):
    version = os.environ["MEDIAMTX_VERSION"]
    system = {"Darwin": "darwin", "Linux": "linux", "Windows": "windows"}[platform.system()]
    arch = {"arm64": "arm64", "aarch64": "arm64", "x86_64": "amd64", "AMD64": "amd64"}[
        platform.machine()]
    ext = "zip" if system == "windows" else "tar.gz"
    name = f"mediamtx_{version}_{system}_{arch}.{ext}"
    base = f"https://github.com/bluenviron/mediamtx/releases/download/{version}"
    archive = work / name
    urllib.request.urlretrieve(f"{base}/{name}", archive)
    with urllib.request.urlopen(f"{base}/checksums.sha256") as r:
        sums = r.read().decode()
    # Lines look like "<sha256> *<file name>".
    expected = next(line.split()[0] for line in sums.splitlines()
                    if line.endswith(f" *{name}"))
    actual = hashlib.sha256(archive.read_bytes()).hexdigest()
    if actual != expected:
        sys.exit(f"{name}: sha256 {actual} != {expected}")
    exe = "mediamtx.exe" if system == "windows" else "mediamtx"
    if ext == "zip":
        with zipfile.ZipFile(archive) as z:
            z.extract(exe, work)
    else:
        with tarfile.open(archive) as t:
            t.extract(exe, work, filter="data")
    return work / exe


def main():
    work = Path(sys.argv[1]).resolve()
    media = work / "media"
    media.mkdir(parents=True, exist_ok=True)

    run("-f", "lavfi", "-i", "color=c=blue:s=160x120:r=8",
        "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono", "-t", "90",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
        "-movflags", "+faststart", str(media / "audio.mp4"))
    run("-i", str(media / "audio.mp4"), "-map", "0:v:0", "-c", "copy",
        "-movflags", "+faststart", str(media / "video.mp4"))
    start([sys.executable, "-I", "-m", "http.server", str(HTTP_PORT),
           "--bind", "127.0.0.1", "--directory", str(media)], work / "http.log")
    wait_port(HTTP_PORT, "HTTP media server")
    with urllib.request.urlopen(f"http://127.0.0.1:{HTTP_PORT}/audio.mp4") as r:
        assert r.status == 200
    print(f"serving {media} on http://127.0.0.1:{HTTP_PORT}/")

    exe = mediamtx(work)
    config = work / "loopback.yml"
    config.write_text(CONFIG)
    start([str(exe), str(config)], work / "mediamtx.log")
    wait_port(RTSP_PORT, "mediamtx")
    start(["ffmpeg", "-hide_banner", "-loglevel", "error", "-re",
           "-f", "lavfi", "-i", "testsrc2=size=320x240:rate=10", "-an",
           "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency", "-g", "10",
           "-rtsp_transport", "tcp", "-f", "rtsp", STREAM], work / "publisher.log")
    for _ in range(20):
        probe = subprocess.run(
            ["ffprobe", "-v", "error", "-rtsp_transport", "tcp", "-select_streams", "v:0",
             "-show_entries", "stream=codec_name,width,height", "-of", "csv=p=0", STREAM],
            capture_output=True, text=True, timeout=30)
        if probe.returncode == 0 and probe.stdout.strip():
            print(f"{STREAM}: {probe.stdout.strip()}")
            return
        time.sleep(1)
    for log in work.glob("*.log"):
        print(f"== {log.name}\n{log.read_text(errors='replace')}")
    sys.exit(f"{STREAM} is not playable")


if __name__ == "__main__":
    main()
