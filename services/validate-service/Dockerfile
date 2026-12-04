FROM python:3.12-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

# poppler-utils -> pdfsig | default-jdk-headless -> jarsigner (solo existe en el JDK)
# openssl -> openssl cms | gnupg, binutils -> fallback .deb | xmlsec1 -> XMLDSig
RUN apt-get update && apt-get install -y --no-install-recommends \
        poppler-utils \
        openjdk-17-jdk-headless \
        openssl \
        dpkg-sig \
        gnupg \
        binutils \
        xmlsec1 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY main.py .

RUN useradd --create-home --uid 10002 appuser && chown -R appuser:appuser /app
USER appuser

EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=5s --start-period=15s --retries=5 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3)"

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips", "*"]
