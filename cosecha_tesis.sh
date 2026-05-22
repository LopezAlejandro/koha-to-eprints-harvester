#!/bin/bash

# ==============================================================================
# Script de Recolección OAI-PMH Incremental Diaria: Koha -> EPrints
# ==============================================================================

# Variables de entorno y fechas
FECHA_LOG=$(date +"%Y-%m-%d_%H-%M-%S")
AYER=$(date -d "yesterday" +"%Y-%m-%d")

LOG_DIR="/var/log/eprints_harvester"
LOG_FILE="$LOG_DIR/cosecha_tesis_$FECHA_LOG.log"
DOCKER_DIR="/Directorio/del contenedor/donde esta/alojado/eprints-3.4.4-docker"

REPO_ID="pub"
ADMIN_USER_ID="numero del usuario que aparece como dueño del registro"
ARCHIVO_TMP="/tmp/cosecha_diaria_$FECHA_LOG.xml"

# Armamos la URL dinámica concatenando la fecha de ayer
OAI_URL="https://URL.del.catalogo.KOHA/cgi-bin/koha/oai.pl?verb=ListRecords&metadataPrefix=marcxml&set=tesis&from=$AYER"
mkdir -p "$LOG_DIR"

echo "===================================================" >> "$LOG_FILE"
echo "Iniciando cosecha incremental desde: $AYER" >> "$LOG_FILE"
echo "URL origen: $OAI_URL" >> "$LOG_FILE"
echo "===================================================" >> "$LOG_FILE"

cd "$DOCKER_DIR" || exit 1

# 1. Descargamos el XML del día con curl disfrazado de navegador
docker-compose exec -T eprintshttpd bash -c "curl -A 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) EPrints-Harvester/1.0' -sL '$OAI_URL' > $ARCHIVO_TMP"

# 2. Importamos usando nuestro plugin (KohaMARCXML) hacia la bandeja de revisión (buffer)
docker-compose exec -T eprintshttpd su -s /bin/bash eprints -c \
"/usr/share/eprints/bin/import $REPO_ID --user $ADMIN_USER_ID --verbose buffer KohaMARCXML $ARCHIVO_TMP" >> "$LOG_FILE" 2>&1

ESTADO=$?

# 3. Limpieza del archivo temporal para no ensuciar el contenedor
docker-compose exec -T eprintshttpd bash -c "rm -f $ARCHIVO_TMP"

echo "===================================================" >> "$LOG_FILE"
if [ $ESTADO -eq 0 ]; then
    echo "Cosecha finalizada con ÉXITO." >> "$LOG_FILE"
else
    echo "ERROR en la cosecha. Código de salida: $ESTADO" >> "$LOG_FILE"
fi
echo "===================================================" >> "$LOG_FILE"

# Rotación de logs: eliminamos los mayores a 30 días
find "$LOG_DIR" -name "cosecha_tesis_*.log" -type f -mtime +30 -exec rm {} \;

