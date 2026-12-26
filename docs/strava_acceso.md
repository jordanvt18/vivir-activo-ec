# Strava Metro: cómo se consigue el acceso y cómo se integra

*Actualizado: diciembre de 2026.*

Este proyecto nace de la pregunta que responden los estudios de movilidad activa con
**Strava Metro**: ¿por dónde se mueve la gente a pie y en bicicleta? Esta guía resume qué
datos de Strava se pueden usar, cuáles no, cómo se solicita el acceso y qué hacer con los
archivos si se consigue.

Hoy el proyecto **no usa datos de Strava**: el estado publicado es
`no_disponible_sin_licencia` (`data/processed/strava_estado.json`). El conector está
implementado y probado (`R/lib_strava.R`, `R/05_strava_adapter.R`,
`tests/test_strava_adapter.R`).

## 1. Qué sirve y qué no

| Fuente | ¿Sirve para el proyecto? | Por qué |
|---|---|---|
| **Strava Metro** (plataforma Metroview) | **Sí, con acuerdo de uso** | Datos agregados y anonimizados de desplazamientos a pie y en bicicleta, con conteos por calle o sendero. |
| **Programa académico de Strava Metro** | **Sí, por convocatoria** | Un año de acceso gratuito a la plataforma para estudiantes universitarios e investigadores académicos. |
| API de Strava (OAuth) | No para este uso | Solo da acceso a las actividades del usuario que autoriza; no permite construir un conjunto de datos público. |
| Heatmap global de Strava | No | Sus términos de uso prohíben reconstruir datos a partir de él. |
| Datos de demostración (Denver) | No | La propia plataforma pide no citarlos ni usarlos para planificación. |

## 2. Vía A — Metro Partnership (organizaciones)

- **Quién puede pedirlo:** agencias públicas de transporte, organizaciones de planificación,
  ciudades, organizaciones de senderos y, en general, organizaciones que **planifican, poseen
  o mantienen infraestructura** o que buscan influir en los procesos de planificación.
  La FAQ de Strava excluye explícitamente a inversores inmobiliarios, empresas financieras y
  minoristas. No es una vía para individuos a título personal.
- **Coste:** la web de Metro indica que el acceso es **gratuito**.
- **Cómo:** botón **«Apply for a Metro Partnership» / «Get Started»** en
  <https://metro.strava.com/>. Cada persona presenta su **propia solicitud**; no se pueden
  crear cuentas en nombre de otros.
- **En el formulario:** se elige el área de interés (país, estado/provincia, condado — el
  condado es el nivel más granular de la solicitud y no se puede cambiar después).
- **Consultoras:** solo si están bajo contrato con una agencia gubernamental que ya usa
  Strava Metro.
- **Vía realista para este proyecto:** si tienes vínculo con una universidad, un GAD
  municipal, una prefectura o una ONG de movilidad, que la solicitud la firme la institución.

## 3. Vía B — Programa académico

- **Quién:** estudiantes universitarios e investigadores académicos.
- **Qué da:** un año de acceso gratuito a Strava Metro, capacitación y reuniones de
  seguimiento con el equipo de Strava.
- **Convocatorias:** la tercera edición se abrió el 9 de septiembre de 2026 y cerró el
  23 de octubre de 2026 (notificación en noviembre). Entre convocatorias la página
  <https://metro.strava.com/academics> aparece como «not currently accepting applications»;
  hay que vigilarla para la próxima ventana (previsiblemente en 2027).
- **Cómo:** formulario de la página del programa, con la descripción del proyecto. Conviene
  tener ya el marco listo (ver el borrador de la sección 7).

## 4. Si te aprueban: qué descargar en Metroview

1. Entrar a **Edge Counts** (la unidad es el *edge*: un tramo de calle o sendero entre
   intersecciones). Alternativa: **Hexagon Counts** (hexágonos H3 resolución 8, ~0,74 km²).
2. Elegir el **área de interés** (Ecuador / cantón) y el **periodo**: idealmente 12 meses
   completos, en pasos mensuales o anuales. Tipos: **bicicleta** (incluye e-bike) y
   **peatón** (running, caminata y senderismo van dentro de peatón).
3. Exportar: cada descarga es un **ZIP con un CSV de conteos + un shapefile** de los tramos.
   La llave para unir ambos es **`edgeUID`** (`osmId` es solo referencia). Los conteos vienen
   por intervalo (diario, mensual o anual) y por sentido.
4. **Límites de descarga:** selección máxima de 25 mi² (65 km²); más de 9 mi² (23 km²) se
   considera descarga grande y cuenta contra el límite simultáneo de la organización. Para
   todo el área se puede usar «Download entire area».
5. Guardar los ZIP descomprimidos en **`data/external/strava_metro/export/`** (un CSV + su
   geometría `.shp`/`.geojson`/`.gpkg`) y avisar. También sirve mandar los archivos por
   correo o abrir un issue en el repositorio.

## 5. Cómo entra en el proyecto

1. `R/05_strava_adapter.R` detecta los archivos de `data/external/strava_metro/export/`,
   los convierte a agregados por cantón con `convertir_export_metro()` (punto representativo
   de cada edge → cantón; sin datos personales) y escribe
   `data/external/strava_metro/strava_metro_cantones.csv` con el esquema:
   `dpa_canton, actividad_total, ciclistas, peatones, periodo, marca`.
2. El adaptador agrega por cantón y calcula `strava_actividad_total`,
   `strava_actividad_por_1000` y `strava_percentil`.
3. Esas columnas se publican **aparte**: no cambian los pesos ni las notas del IHA v1.0.
   El estado pasa a `integrado` en `data/processed/strava_estado.json`.
4. Reglas de privacidad: solo agregados por cantón. Si un archivo trae cualquier campo que
   pueda identificar a una persona (atleta, correo, coordenadas puntuales, dispositivo), se
   rechaza completo.

## 6. Cómo puedes ayudar a conseguirlo

- [ ] Si tienes afiliación académica: aplicar al programa académico cuando abra la próxima
      convocatoria (o pedir a tu facultad que lo solicite).
- [ ] Si tienes contacto con un GAD, prefectura, universidad u ONG de movilidad: pedir que
      presenten la solicitud de Metro Partnership.
- [ ] Aprobar el borrador de la sección 7 y adaptarlo a tu caso.
- [ ] Si te aprueban: descargar el export de Edge Counts (CSV + shapefile) y traerlo.
- [ ] Con los archivos en `data/external/strava_metro/export/`, ejecutar
      `Rscript R/05_strava_adapter.R` (o `run_all.R`) y revisar el resultado.

## 7. Borrador de solicitud (en inglés)

> **Project:** Vivir Activo EC — an open-data project measuring active-living opportunity
> across the 221 cantons of Ecuador (index built from OpenStreetMap infrastructure and
> HeiGIT accessibility).
>
> **What we would use Strava Metro for:** to add observed walking and cycling activity at
> canton level, as an independent, descriptive complement to our built-environment index.
> The data would be used for research and public-interest planning analysis, published only
> as aggregated counts (no individual records), attributed to Strava Metro, and kept
> separate from the published index weights so comparisons with the existing methodology
> remain valid.
>
> **Area of interest:** Ecuador (all cantons), most recent 12 months available.
> **Outputs:** aggregated activity per canton (total trips, cycling, walking) and a
> short methods note documenting coverage and known volunteer bias.

## 8. Referencias

- Strava Metro: <https://metro.strava.com/>
- Preguntas frecuentes (elegibilidad, áreas, demo): <https://metro.strava.com/faq>
- Programa académico: <https://metro.strava.com/academics>
- Convocatoria 2026 del programa académico:
  <https://press.strava.com/articles/strava-opens-applications-for-third-year-of-strava-metro-for-academic-researchers-program>
- Diccionario de datos (edge, edgeUID, tipos de actividad, conteos):
  <https://stravametro.zendesk.com/hc/en-us/articles/1500001573281-Glossary-Data-Dictionary>
- Exportación y descarga de Edge Counts (CSV + shapefile, límites):
  <https://stravametro.zendesk.com/hc/en-us/articles/360051202734-Edge-Counts-Data-Export-and-Download>
- Solicitud de acceso de usuarios adicionales:
  <https://stravametro.zendesk.com/hc/en-us/articles/360051202394-Requesting-Metroview-access-for-additional-users>
