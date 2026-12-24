#!/usr/bin/env node
/**
 * Validación ligera del artefacto web publicado — Vivir Activo EC.
 *
 * Node puro, sin dependencias. Lo ejecuta GitHub Actions en cada push y cada
 * pull_request sobre main (ver .github/workflows/ci.yml) y puede ejecutarse en
 * local con:  node tools/ci_web.js
 *
 * Comprueba:
 *   1. que los nueve archivos publicados existen y no están vacíos;
 *   2. que los JSON están bien formados y completos (24 provincias,
 *      221 cantones, 22 indicadores; 221 features con claves DPA);
 *   3. que index.html conserva idioma, codificación, descripción,
 *      metas sociales (OpenGraph) y favicon;
 *   4. que app.js no reintroduce el clon profundo del geojson
 *      (JSON.parse(JSON.stringify ...), el arreglo de rendimiento).
 *
 * Sale con código 1 si cualquier comprobación falla.
 */

'use strict';

const fs = require('fs');
const path = require('path');

const RAIZ = path.resolve(__dirname, '..');

let fallos = 0;
let total = 0;

function comprobar(condicion, mensaje) {
  total += 1;
  if (condicion) {
    console.log('  ok    ' + mensaje);
  } else {
    fallos += 1;
    console.error('  FALLO ' + mensaje);
  }
  return Boolean(condicion);
}

function leerTexto(relativo) {
  try {
    return fs.readFileSync(path.join(RAIZ, relativo), 'utf8');
  } catch (e) {
    return null;
  }
}

function leerJSON(relativo) {
  const texto = leerTexto(relativo);
  if (texto === null) return { error: 'no se pudo leer el archivo' };
  try {
    return { datos: JSON.parse(texto) };
  } catch (e) {
    return { error: 'JSON mal formado (' + e.message + ')' };
  }
}

// Busca una etiqueta <meta> con atributo="valor" (p. ej. property="og:title")
// cuyo atributo content no esté vacío, sea cual sea el orden de los atributos.
function metaConContenido(html, atributo, valor) {
  const metas = html.match(/<meta\b[^>]*>/gi) || [];
  return metas.some((m) => {
    const patron = new RegExp(atributo + '\s*=\s*["\']' + valor + '["\']', 'i');
    const contenido = m.match(/\bcontent\s*=\s*["']([^"']+)["']/i);
    return patron.test(m) && contenido !== null;
  });
}

console.log('CI web — Vivir Activo EC');
console.log('Validando el artefacto publicado en web/ ...');
console.log('');

// ---------------------------------------------------------------------------
// 1) Archivos publicados: existen y no están vacíos.
//    Nota: og-cover.png se genera en la fase de verificación previa a publicar;
//    se exige estrictamente, como el resto del paquete.
// ---------------------------------------------------------------------------
const ARCHIVOS = [
  'web/index.html',
  'web/styles.css',
  'web/app.js',
  'web/og-cover.png',
  'web/data/indicadores.json',
  'web/data/cantones.geojson',
  'web/data/provincias.geojson',
  'web/data/iha_cantones.csv',
  'web/data/fuentes.csv',
];

for (const rel of ARCHIVOS) {
  let presente = false;
  let detalle = '';
  try {
    const st = fs.statSync(path.join(RAIZ, rel));
    presente = st.isFile() && st.size > 0;
    if (presente) detalle = ' (' + st.size + ' bytes)';
  } catch (e) {
    // El archivo no existe: presente se queda en false.
  }
  comprobar(presente, rel + ' existe y no está vacío' + detalle);
}

// ---------------------------------------------------------------------------
// 2) JSON bien formado y completo.
// ---------------------------------------------------------------------------
const indicadores = leerJSON('web/data/indicadores.json');
if (indicadores.error) {
  comprobar(false, 'indicadores.json legible y bien formado (' + indicadores.error + ')');
} else {
  const d = indicadores.datos;
  const nProvincias = Array.isArray(d.provincias) ? d.provincias.length : -1;
  const nCantones = Array.isArray(d.cantones) ? d.cantones.length : -1;
  const nIndicadores = Array.isArray(d.indicadores) ? d.indicadores.length : -1;
  comprobar(nProvincias === 24, 'indicadores.json: 24 provincias (hay ' + nProvincias + ')');
  comprobar(nCantones === 221, 'indicadores.json: 221 cantones (hay ' + nCantones + ')');
  comprobar(nIndicadores === 22, 'indicadores.json: 22 indicadores (hay ' + nIndicadores + ')');
}

const cantones = leerJSON('web/data/cantones.geojson');
if (cantones.error) {
  comprobar(false, 'cantones.geojson legible y bien formado (' + cantones.error + ')');
} else {
  const feats = cantones.datos && Array.isArray(cantones.datos.features)
    ? cantones.datos.features : [];
  comprobar(feats.length === 221, 'cantones.geojson: 221 features (hay ' + feats.length + ')');
  const PROPIEDADES = ['dpa_canton', 'canton', 'provincia', 'dpa_provincia'];
  const incompletas = feats.filter((f) => {
    const p = f && f.properties;
    return !p || PROPIEDADES.some((clave) => p[clave] === undefined || p[clave] === null || p[clave] === '');
  }).length;
  comprobar(incompletas === 0, 'cantones.geojson: toda feature define '
    + PROPIEDADES.join(', ') + ' (' + incompletas + ' incompletas)');
}

// ---------------------------------------------------------------------------
// 3) Cabecera de index.html: idioma, codificación y metas sociales.
// ---------------------------------------------------------------------------
const html = leerTexto('web/index.html');
if (html === null) {
  comprobar(false, 'index.html legible (necesario para revisar su cabecera)');
} else {
  comprobar(/charset\s*=\s*["']?utf-8/i.test(html), 'index.html: charset utf-8');
  comprobar(/<html[^>]*\blang\s*=\s*["']es["']/i.test(html), 'index.html: lang="es"');
  comprobar(metaConContenido(html, 'name', 'description'), 'index.html: meta description con contenido');
  comprobar(metaConContenido(html, 'property', 'og:title'), 'index.html: og:title con contenido');
  comprobar(metaConContenido(html, 'property', 'og:image'), 'index.html: og:image con contenido');
  comprobar(/<link\b[^>]*\brel\s*=\s*["']icon["']/i.test(html), 'index.html: link rel="icon" (favicon)');
}

// ---------------------------------------------------------------------------
// 4) Guarda de regresión de rendimiento: prohibido el clon profundo del geojson.
// ---------------------------------------------------------------------------
const appjs = leerTexto('web/app.js');
comprobar(appjs !== null && !appjs.includes('JSON.parse(JSON.stringify'),
  'app.js: sin JSON.parse(JSON.stringify (clon profundo del geojson en cada refresco)');

console.log('');
if (fallos === 0) {
  console.log('CI web: ' + total + ' comprobaciones, todas en PASS.');
} else {
  console.error('CI web: ' + fallos + ' de ' + total + ' comprobaciones fallaron.');
  process.exitCode = 1;
}
