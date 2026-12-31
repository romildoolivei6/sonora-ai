FROM python:3.11-slim
RUN apt-get update && apt-get install -y --no-install-recommends git ffmpeg build-essential && rm -rf /var/lib/apt/lists/* && pip install --no-cache-dir uv
ARG ACESTEP_REF=main
RUN git clone https://github.com/ACE-Step/ACE-Step-1.5.git /app && git -C /app checkout ${ACESTEP_REF}
WORKDIR /app
RUN uv sync
EXPOSE 8001
# O modelo (cerca de 10 GB) é baixado na primeira execução e fica no volume /models.
CMD ["uv", "run", "acestep-api"]
