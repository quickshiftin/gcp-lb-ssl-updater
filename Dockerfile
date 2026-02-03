FROM debian:bookworm-slim

WORKDIR /app

RUN apt-get update && apt-get upgrade -y && \
    apt-get install -y \
        ca-certificates \
        curl \
        gnupg \
        python3-certbot \
        python3-certbot-dns-google && \
    # Install Google Cloud SDK
    echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" | tee -a /etc/apt/sources.list.d/google-cloud-sdk.list && \
    curl https://packages.cloud.google.com/apt/doc/apt-key.gpg | apt-key --keyring /usr/share/keyrings/cloud.google.gpg add - && \
    apt-get update && \
    apt-get install -y google-cloud-cli && \
    # Cleanup
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

COPY update-lib.sh update-ssl.sh ./
RUN chmod +x update-ssl.sh update-lib.sh

# Default certificate storage path
ENV CERT_BASE_PATH=/var/ssl-certs

ENTRYPOINT ["./update-ssl.sh"]
