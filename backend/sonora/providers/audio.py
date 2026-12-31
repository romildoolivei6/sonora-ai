import asyncio
import shutil

from .base import AudioProcessingProvider, Check, ProviderError

FORMATS = {
    "mp3": ("audio/mpeg", ["-c:a", "libmp3lame", "-b:a", "320k", "-id3v2_version", "3"]),
    "wav": ("audio/wav", ["-c:a", "pcm_s16le"]),
    "aac": ("audio/mp4", ["-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart"]),
}
EXT = {"mp3": "mp3", "wav": "wav", "aac": "m4a"}


async def _run(*args: str, timeout: float) -> bytes:
    p = await asyncio.create_subprocess_exec(*args, stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
    try:
        out, _ = await asyncio.wait_for(p.communicate(), timeout)
    except TimeoutError:
        p.kill()
        await p.wait()
        raise ProviderError("O processamento do áudio demorou demais.") from None
    if p.returncode:
        raise ProviderError("O arquivo de áudio não pôde ser processado.")
    return out


class FFmpeg(AudioProcessingProvider):
    id, name = "ffmpeg", "FFmpeg"

    @property
    def configured(self):
        return bool(shutil.which("ffmpeg") and shutil.which("ffprobe"))

    async def check(self):
        return Check(self.configured, "Instalado" if self.configured else "FFmpeg não encontrado no servidor")

    def capabilities(self):
        return {"formats": list(FORMATS), "metadata": True, "cover": ["mp3", "aac"]}

    async def duration_ms(self, src):
        out = await _run("ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "format=duration", "-of", "csv=p=0", str(src), timeout=60)
        try:
            return round(float(out.strip()) * 1000)
        except ValueError:
            raise ProviderError("O motor entregou um arquivo que não é um áudio válido.") from None

    async def convert(self, src, dst, fmt, tags, cover):
        args = ["ffmpeg", "-y", "-v", "error", "-i", str(src)]
        if cover and fmt != "wav":
            args += ["-i", str(cover), "-map", "0:a:0", "-map", "1:v:0", "-c:v", "copy", "-disposition:v", "attached_pic"]
        else:
            args += ["-map", "0:a:0"]
        args += ["-map_metadata", "-1"]
        for k, v in tags.items():
            if v:
                args += ["-metadata", f"{k}={v}"]
        codec = FORMATS[fmt][1]
        if fmt == "mp3" and src.suffix == ".mp3":  # sem perda extra: só troca as etiquetas
            codec = ["-c:a", "copy", "-id3v2_version", "3"]
        await _run(*args, *codec, str(dst), timeout=300)
