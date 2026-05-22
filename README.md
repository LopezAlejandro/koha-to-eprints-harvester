# EPrints Live Sync para Koha MARCXML (Perfil SNRD)

Un middleware de recolección y sincronización incremental para integrar el catálogo bibliográfico de Koha con repositorios institucionales basados en EPrints 3.4+. 

Este proyecto resuelve el problema histórico de la duplicación de registros al cosechar desde Koha, implementando una actualización viva (*Live Sync*) de metadatos y un mapeo estructurado para cumplir con las directrices del **Sistema Nacional de Repositorios Digitales (SNRD) de Argentina**.

## 🚀 Características Principales

* **Actualización Viva (Live Sync):** A diferencia de los importadores estándar, este plugin busca el ID de Koha en todo el repositorio (`inbox`, `buffer` y `archive`). Si el registro ya fue publicado, actualiza los metadatos directamente **sin sobrescribir ni tocar los archivos PDF adjuntos**.
* **Mapeo Avanzado MARC21:** Extrae roles académicos complejos (Directores, Co-directores, Jurados) desde las etiquetas `700` y `710`.
* **Compatibilidad SNRD Automática:** Genera automáticamente la jerarquía de filiación institucional y la dimensión temporal requerida por el SNRD.
* **Cosecha Incremental Autónoma:** Incluye un script en Bash preparado para ejecutarse vía Cron (con soporte nativo para entornos Docker) que descarga únicamente las tesis modificadas en las últimas 24 horas.

## 🛠️ Componentes del Sistema

El sistema consta de dos piezas fundamentales:
1. `cosecha_tesis.sh`: Script en Bash que actúa como motor. Consulta la API OAI-PMH de Koha y se encarga del manejo de logs y la inyección en EPrints.
2. `KohaMARCXML.pm`: Plugin en Perl para la API de EPrints que parsea el XML, aplica las reglas de negocio, evita los duplicados y mapea los campos internos.

## ⚙️ Instalación

1. **Plugin de Importación:**
   Copia el archivo `KohaMARCXML.pm` dentro de la estructura de tu repositorio EPrints:
   `/usr/share/eprints/archives/[tu_repo]/cfg/plugins/EPrints/Plugin/Import/KohaMARCXML.pm`
   *Nota: Recuerda reiniciar el servidor web (Apache) y recargar la configuración (`epadmin reload`) tras copiarlo.*

2. **Script de Recolección:**
   Ubica `cosecha_tesis.sh` en el directorio de tu preferencia (ej. la carpeta de tu usuario o el entorno de Docker) y dale permisos de ejecución:
   `chmod +x cosecha_tesis.sh`

## ⚠️ Reglas de Negocio a Personalizar (¡Importante!)

Este script fue diseñado originariamente para una facultad específica, por lo que **DEBES adaptar las siguientes líneas** en `KohaMARCXML.pm` para que coincidan con la realidad de tu institución:

* **Filiación Institucional (Líneas 95-100 aprox):** Busca el bloque donde se define el arreglo `$epdata->{snrd_filiacion}` y cambia el valor por defecto:
  `"Universidad de Buenos Aires. Facultad de Arquitectura, Diseño y Urbanismo; Argentina"` por la jerarquía exacta de tu universidad.
* **Tipos de Tesis (Línea 40):** El script asume tipos de tesis cortos como `maestria`, `doctorado`, `grado`. Verifica que estos coincidan con el archivo de configuración `eprint_fields.pl` de tu servidor.
* **Roles Académicos (Etiquetas 700/710):**
  El sistema asume que en el subcampo `e` de los autores secundarios, Koha envía textos como `dir.`, `codir.` o `jurado`. Si tu biblioteca usa otras convenciones (ej. `Director de tesis`), ajusta las expresiones regulares en el código.

## ⏱️ Automatización (Crontab)

Para mantener EPrints sincronizado diariamente, agrega el script a tu programador de tareas (idealmente de madrugada).

Ejemplo para ejecutar todos los días a las 02:00 AM:
```bash
0 2 * * * /ruta/absoluta/a/tu/script/cosecha_tesis.sh

(Asegúrate de editar las variables internas de rutas, IDs y URLs del script de Bash antes de automatizarlo).
```
## 🤝 Contribuciones y Reportes

Los pull requests son bienvenidos. Si utilizas este puente de sincronización en tu biblioteca o universidad, nos encantaría saberlo. Para cambios importantes, por favor abrí un issue primero para discutir lo que te gustaría cambiar.
