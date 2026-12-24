FROM gotenberg/gotenberg:8

USER root

# Install tools for downloading and extracting fonts
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    wget \
    unzip \
    cabextract \
    fontconfig \
    fonts-culmus \
    fonts-noto-core \
    fonts-noto-ui-core \
    fonts-opensymbol \
    fonts-dejavu-core \
    ttf-mscorefonts-installer \
    && rm -rf /var/lib/apt/lists/*

# Download and install Google Docs Hebrew fonts
RUN mkdir -p /usr/share/fonts/truetype/google-hebrew && \
    cd /tmp && \
    # Assistant
    wget -q -O assistant.zip "https://fonts.google.com/download?family=Assistant" && \
    unzip -q assistant.zip -d /usr/share/fonts/truetype/google-hebrew/Assistant && \
    # Heebo
    wget -q -O heebo.zip "https://fonts.google.com/download?family=Heebo" && \
    unzip -q heebo.zip -d /usr/share/fonts/truetype/google-hebrew/Heebo && \
    # Rubik
    wget -q -O rubik.zip "https://fonts.google.com/download?family=Rubik" && \
    unzip -q rubik.zip -d /usr/share/fonts/truetype/google-hebrew/Rubik && \
    # Frank Ruhl Libre
    wget -q -O frankruhl.zip "https://fonts.google.com/download?family=Frank%20Ruhl%20Libre" && \
    unzip -q frankruhl.zip -d /usr/share/fonts/truetype/google-hebrew/FrankRuhlLibre && \
    # David Libre
    wget -q -O davidlibre.zip "https://fonts.google.com/download?family=David%20Libre" && \
    unzip -q davidlibre.zip -d /usr/share/fonts/truetype/google-hebrew/DavidLibre && \
    # Alef
    wget -q -O alef.zip "https://fonts.google.com/download?family=Alef" && \
    unzip -q alef.zip -d /usr/share/fonts/truetype/google-hebrew/Alef && \
    # Varela Round
    wget -q -O varela.zip "https://fonts.google.com/download?family=Varela%20Round" && \
    unzip -q varela.zip -d /usr/share/fonts/truetype/google-hebrew/VarelaRound && \
    # Secular One
    wget -q -O secular.zip "https://fonts.google.com/download?family=Secular%20One" && \
    unzip -q secular.zip -d /usr/share/fonts/truetype/google-hebrew/SecularOne && \
    # Clean up zip files
    rm -f /tmp/*.zip

# Refresh system font cache
RUN fc-cache -f -v

USER gotenberg

EXPOSE 3000
