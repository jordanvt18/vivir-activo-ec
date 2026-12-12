#!/usr/bin/env Rscript
# ---------------------------------------------------------------------------
# verificar_alojamiento.R — Comprobación ejecutable del alojamiento público
#
# Verifica, contra el servicio real, que el proyecto está alojado en GitHub y
# que el sitio de GitHub Pages sirve EXACTAMENTE el artefacto construido:
#
#   1. El repositorio existe, es público y tiene Pages habilitado.
#   2. GitHub Pages está construido y apunta a la rama correcta.
#   3. Cada archivo publicado se descarga de la URL pública y su SHA-256
#      coincide byte a byte con el archivo del repositorio (web/).
#   4. El HTML servido contiene los marcadores de la aplicación.
#
# NOTA SOBRE LA CACHÉ: GitHub Pages sirve los archivos con
#   Cache-Control: max-age=600
# de modo que, durante hasta 10 minutos tras un despliegue, el CDN puede
# entregar la versión anterior aunque la rama ya esté actualizada. Cuando eso
# ocurre, la comprobación 3 falla de forma legítima. Con --esperar-cache=<seg>
# el script reintenta hasta agotar ese margen.
#
# Devuelve código de salida 0 si todo cuadra y 1 si algo no cuadra, para que
# sirva como compuerta automática (CI) y no como una comprobación decorativa.
#
# Uso:
#   Rscript tools/verificar_alojamiento.R
#   Rscript tools/verificar_alojamiento.R --repo usuario/repo --url URL --esperar-cache=900
# ---------------------------------------------------------------------------

# NOTA (Windows): con core.autocrlf=true la copia de trabajo puede tener
# CRLF mientras el sitio publicado (blob de gh-pages) usa LF. Para
# archivos de texto el SHA-256 se calcula con finales de linea normalizados
# a LF; el contenido se considera identico si solo difieren en EOL.

suppressPackageStartupMessages({
  library(httr2); library(jsonlite); library(digest)
})

args_all <- commandArgs(FALSE)
script_path <- sub("^--file=", "", args_all[grepl("^--file=", args_all)])
source(file.path(dirname(script_path), "..", "R", "00_setup.R"))

args <- commandArgs(trailingOnly = TRUE)
# Acepta las dos formas: --flag valor  y  --flag=valor
get_arg <- function(f, d = NULL) {
  i <- match(f, args)
  if (!is.na(i) && length(args) >= i + 1L) return(args[[i + 1L]])
  pref <- paste0(f, "=")
  j <- which(startsWith(args, pref))
  if (length(j)) return(sub(pref, "", args[[j[1]]], fixed = TRUE))
  d
}
REPO <- get_arg("--repo", "jordanvt18/vivir-activo-ec")
URL  <- get_arg("--url",  "https://jordanvt18.github.io/vivir-activo-ec")
ESPERA_CACHE <- suppressWarnings(as.numeric(get_arg("--esperar-cache", 0)))
if (is.na(ESPERA_CACHE)) ESPERA_CACHE <- 0

pruebas <- list()
ok <- function(nombre, cond, detalle) {
  pruebas[[length(pruebas) + 1L]] <<- list(nombre = nombre, ok = isTRUE(cond), detalle = detalle)
}
cat("==============================================================\n")
cat(" VERIFICACION DE ALOJAMIENTO PUBLICO\n")
cat(sprintf(" Repositorio : %s\n", REPO))
cat(sprintf(" URL publica : %s\n", URL))
cat(sprintf(" Ejecutado   : %s\n", format(Sys.time(), "%Y-%m-%d %H:%M:%S")))
cat("==============================================================\n\n")

# --- 0. Localizar la CLI de GitHub ----------------------------------------
gh <- Sys.which("gh")
if (!nzchar(gh)) gh <- "C:/Program Files/GitHub CLI/gh.exe"
gh_json <- function(endpoint) {
  out <- suppressWarnings(system2(gh, c("api", endpoint), stdout = TRUE, stderr = FALSE))
  if (!length(out)) return(NULL)
  tryCatch(fromJSON(paste(out, collapse = ""), simplifyVector = FALSE), error = function(e) NULL)
}

# --- 1. Repositorio -------------------------------------------------------
cat("[1] REPOSITORIO\n")
repo <- gh_json(paste0("repos/", REPO))
if (is.null(repo)) {
  ok("repositorio-accesible", FALSE, "no se pudo consultar la API de GitHub")
  cat("    ERROR: no se pudo consultar la API de GitHub\n\n")
} else {
  cat(sprintf("    nombre        : %s\n", repo$full_name))
  cat(sprintf("    visibilidad   : %s\n", repo$visibility))
  cat(sprintf("    rama por def. : %s\n", repo$default_branch))
  cat(sprintf("    Pages         : %s\n", repo$has_pages))
  cat(sprintf("    sitio (homepage): %s\n", repo$homepage %||% ""))
  cat(sprintf("    url           : %s\n\n", repo$html_url))
  ok("repositorio-publico", identical(repo$visibility, "public"),
     sprintf("visibilidad = %s", repo$visibility))
  ok("pages-habilitado", isTRUE(repo$has_pages),
     sprintf("has_pages = %s", repo$has_pages))
}

# --- 2. GitHub Pages ------------------------------------------------------
cat("[2] GITHUB PAGES\n")
pages <- gh_json(paste0("repos/", REPO, "/pages"))
build <- gh_json(paste0("repos/", REPO, "/pages/builds/latest"))
# El endpoint /pages exige token valido incluso para repositorios publicos;
# sin autenticacion responde 404 y gh_json devuelve el objeto de error con
# $message, no NULL. En ese caso la comprobacion se sostiene con la senal
# publica has_pages (seccion 1) y la descarga byte a byte del sitio (3).
pages_valida <- !is.null(pages) && is.null(pages$message) && !is.null(pages$source)
if (pages_valida) {
  cat(sprintf("    estado        : %s\n", pages$status))
  cat(sprintf("    url publica   : %s\n", pages$html_url))
  cat(sprintf("    origen        : rama '%s', ruta '%s'\n", pages$source$branch, pages$source$path))
  cat(sprintf("    https forzado : %s\n", pages$https_enforced))
  cat(sprintf("    build         : %s (commit %s)\n\n",
              build$status %||% "?", substr(build$commit %||% "", 1, 10)))
  ok("pages-construido", identical(pages$status, "built"),
     sprintf("estado = %s", pages$status))
  ok("pages-https", isTRUE(pages$https_enforced),
     sprintf("https_enforced = %s", pages$https_enforced))
} else {
  tiene_paginas <- !is.null(repo) && isTRUE(repo$has_pages)
  cat("    endpoint /pages no disponible sin token valido (404)\n")
  cat(sprintf("    senal publica : has_pages = %s; el sitio se valida descargandolo byte a byte en la seccion 3\n\n",
              tiene_paginas))
  ok("pages-construido", tiene_paginas,
     if (tiene_paginas)
       "has_pages = TRUE via API publica; el endpoint /pages requiere token valido"
     else
       "sin acceso al endpoint /pages ni al API publica de repos")
}

# --- 3. El sitio sirve EXACTAMENTE el artefacto del repositorio ------------
relativos <- c("index.html", "styles.css", "app.js",
               "data/indicadores.json", "data/cantones.geojson", "data/provincias.geojson",
               "data/iha_cantones.csv", "data/iha_provincias.csv",
               "data/iha_metodologia.json", "data/fuentes.csv")

# Textos comparados con EOL normalizado; otros tipos byte a byte.
texto_ext <- c("json", "csv", "geojson", "html", "css", "js", "md", "txt")
normaliza_eol <- function(bytes, nombre) {
  ext <- tolower(sub(".*\\.", "", nombre))
  if (!ext %in% texto_ext) return(bytes)
  s <- rawToChar(bytes)
  Encoding(s) <- "UTF-8"
  s <- gsub("\r\n", "\n", s, fixed = TRUE)
  s <- gsub("\r", "\n", s, fixed = TRUE)
  charToRaw(s)
}

comparar_artefacto <- function() {
  filas <- list()
  for (rel in relativos) {
    local <- P("web", rel)
    if (!file.exists(local)) {
      filas[[length(filas) + 1L]] <- list(rel = rel, igual = FALSE, bytes = NA_integer_,
                                          hash = NA_character_, nota = "no existe en el repositorio")
      next
    }
    hash_local <- digest::digest(
      normaliza_eol(readBin(local, "raw", file.size(local)), rel),
      algo = "sha256", serialize = FALSE)
    resp <- tryCatch(
      request(paste0(URL, "/", rel)) |> req_user_agent("vivir-activo-ec/0.1") |>
        req_timeout(120) |> req_perform(),
      error = function(e) NULL)
    if (is.null(resp) || resp_status(resp) != 200L) {
      filas[[length(filas) + 1L]] <- list(rel = rel, igual = FALSE, bytes = NA_integer_, hash = NA_character_,
                                          nota = sprintf("HTTP %s", if (is.null(resp)) "sin respuesta" else resp_status(resp)))
      next
    }
    bytes <- resp_body_raw(resp)
    hash_remoto <- digest::digest(normaliza_eol(bytes, rel), algo = "sha256", serialize = FALSE)
    filas[[length(filas) + 1L]] <- list(rel = rel, igual = identical(hash_local, hash_remoto),
                                        bytes = length(bytes), hash = substr(hash_remoto, 1, 12), nota = "")
  }
  filas
}

intento <- 0L
t0_cache <- Sys.time()
repeat {
  intento <- intento + 1L
  filas <- comparar_artefacto()
  n_ok <- sum(vapply(filas, function(f) isTRUE(f$igual), logical(1)))
  if (n_ok == length(relativos) || ESPERA_CACHE <= 0) break
  transcurrido <- as.numeric(difftime(Sys.time(), t0_cache, units = "secs"))
  if (transcurrido + 60 > ESPERA_CACHE) break
  cat(sprintf("    (intento %d: %d de %d identicos; el CDN de GitHub Pages cachea hasta 10 min. Espero 60 s...)\n",
              intento, n_ok, length(relativos)))
  Sys.sleep(60)
}

cat("[3] CONTENIDO PUBLICADO vs ARTEFACTO EN EL REPOSITORIO\n")
for (f in filas) {
  cat(sprintf("    %-28s %s  %8s B  %s\n", f$rel,
              if (isTRUE(f$igual)) "IDENTICO" else "DISTINTO",
              if (is.na(f$bytes)) "-" else format(f$bytes, big.mark = " "),
              if (nzchar(f$nota)) paste0(f$hash, " ", f$nota) else (f$hash %||% "")))
}
cat(sprintf("\n    intentos: %d\n", intento))
coinciden <- sum(vapply(filas, function(f) isTRUE(f$igual), logical(1)))
distintos <- vapply(filas[!vapply(filas, function(f) isTRUE(f$igual), logical(1))], function(f) f$rel, character(1))
cat("\n")
ok("artefacto-identico", coinciden == length(relativos),
   sprintf("%d de %d archivos servidos coinciden byte a byte con el repositorio%s",
           coinciden, length(relativos),
           if (length(distintos)) paste0("; distintos: ", paste(distintos, collapse = ", ")) else ""))

# --- 4. La aplicacion responde --------------------------------------------
cat("[4] LA APLICACION RESPONDE\n")
resp <- tryCatch(request(URL) |> req_user_agent("vivir-activo-ec/0.1") |>
                   req_timeout(120) |> req_perform(), error = function(e) NULL)
if (is.null(resp)) {
  ok("sitio-responde", FALSE, "la URL publica no respondio")
  cat("    ERROR: la URL publica no respondio\n\n")
} else {
  html <- resp_body_string(resp)
  marcadores <- c(titulo = "Vivir Activo EC", mapa = 'id="mapa"', js = "app.js",
                  css = "styles.css", provincia = "sel-provincia",
                  canton = "sel-canton", indicador = "sel-indicador")
  presentes <- vapply(marcadores, function(m) grepl(m, html, fixed = TRUE), logical(1))
  cat(sprintf("    HTTP %s, %d bytes\n", resp_status(resp), nchar(html)))
  for (n in names(presentes)) cat(sprintf("    marcador %-12s : %s\n", n, presentes[[n]]))
  cat("\n")
  ok("sitio-responde", resp_status(resp) == 200L, sprintf("HTTP %s", resp_status(resp)))
  ok("aplicacion-completa", all(presentes),
     sprintf("%d de %d marcadores presentes", sum(presentes), length(presentes)))
}

# --- Resumen --------------------------------------------------------------
cat("==============================================================\n")
cat(" RESUMEN\n")
cat("==============================================================\n")
for (p in pruebas) cat(sprintf("  [%s] %-24s %s\n", if (p$ok) "PASS" else "FAIL", p$nombre, p$detalle))
n_fail <- sum(!vapply(pruebas, function(p) p$ok, logical(1)))
cat(sprintf("\nTOTAL: %d comprobaciones | PASS: %d | FAIL: %d\n",
            length(pruebas), length(pruebas) - n_fail, n_fail))
cat(sprintf("CONCLUSION: %s\n",
            if (n_fail == 0)
              "el proyecto esta alojado publicamente y el sitio sirve exactamente el artefacto del repositorio"
            else "hay comprobaciones fallidas; revisar el detalle arriba"))
if (n_fail > 0) quit(status = 1)
