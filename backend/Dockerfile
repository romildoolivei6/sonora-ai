FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/* \
 && useradd --uid 10001 --create-home sonora && mkdir /data && chown sonora /data
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY sonora sonora
USER sonora
ENV SONORA_DATA_DIR=/data PYTHONUNBUFFERED=1
VOLUME /data
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s CMD ["python", "-c", "import urllib.request as u; u.urlopen('http://127.0.0.1:8080/health', timeout=4)"]
# Um único processo: a fila de geração e os limites de uso ficam na memória dele.
CMD ["uvicorn", "sonora.main:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "1", "--no-server-header"]
