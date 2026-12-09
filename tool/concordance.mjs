// Concordance croisée France (data.gouv) vs OpenStreetMap sur une vraie zone.
// Si les deux sources sont vraies, elles doivent coïncider sur beaucoup de
// points. Ce script le mesure.
//
// À LANCER TOI-MÊME (fait un appel réseau vers Overpass) :
//   node tool/concordance.mjs "Paris" 48.8566 2.3522 12000
//   node tool/concordance.mjs "Lyon"  45.7640 4.8357 12000
//
// Args : nom, lat, lon, rayon_m (défaut 10000).
// Lit assets/radars.csv (France officiel) et interroge OSM autour du point.

import { readFileSync } from 'node:fs'

const [, , nom = 'zone', latS, lonS, rayonS] = process.argv
const lat = parseFloat(latS ?? '48.8566')
const lon = parseFloat(lonS ?? '2.3522')
const rayon = parseInt(rayonS ?? '10000', 10)

const MIRRORS = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
]

// Distance haversine en mètres.
function dist(aLat, aLon, bLat, bLon) {
  const R = 6371000
  const toRad = (d) => (d * Math.PI) / 180
  const dLat = toRad(bLat - aLat)
  const dLon = toRad(bLon - aLon)
  const s =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * Math.sin(dLon / 2) ** 2
  return 2 * R * Math.asin(Math.sqrt(s))
}

// --- France : lit le CSV, garde ceux dans le rayon ---
function radarsFrance() {
  const csv = readFileSync(new URL('../assets/radars.csv', import.meta.url), 'utf8')
  const lines = csv.split(/\r?\n/).filter((l) => l.trim() && !l.startsWith('#'))
  const head = lines[0].split(',')
  const iLat = head.indexOf('latitude')
  const iLon = head.indexOf('longitude')
  const out = []
  for (const l of lines.slice(1)) {
    const f = l.split(',')
    const la = parseFloat(f[iLat]), lo = parseFloat(f[iLon])
    if (Number.isFinite(la) && Number.isFinite(lo) && dist(lat, lon, la, lo) <= rayon) {
      out.push({ lat: la, lon: lo })
    }
  }
  return out
}

// --- OSM : Overpass autour du point ---
async function radarsOsm() {
  const q = `[out:json][timeout:25];node(around:${rayon},${lat},${lon})[highway=speed_camera];out body;`
  let last
  for (const base of MIRRORS) {
    try {
      const r = await fetch(base, {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({ data: q }),
      })
      if (!r.ok) { last = `HTTP ${r.status}`; continue }
      const j = await r.json()
      return (j.elements || []).filter((e) => e.lat && e.lon).map((e) => ({ lat: e.lat, lon: e.lon }))
    } catch (e) { last = e.message }
  }
  throw new Error(`Overpass indisponible: ${last}`)
}

const fr = radarsFrance()
console.log(`Zone ${nom} (${lat}, ${lon}), rayon ${rayon / 1000} km`)
console.log(`France (data.gouv) : ${fr.length} radars`)

const osm = await radarsOsm()
console.log(`OSM               : ${osm.length} radars`)

// Concordance : un radar France a-t-il un OSM à moins de 40 m ?
let concordants = 0
for (const f of fr) {
  if (osm.some((o) => dist(f.lat, f.lon, o.lat, o.lon) < 40)) concordants++
}
const taux = fr.length ? Math.round((concordants / fr.length) * 100) : 0
console.log(`\nCONCORDANCE : ${concordants}/${fr.length} radars France (${taux} %) ont un OSM au même endroit (<40 m).`)
console.log(concordants > 0
  ? '=> Les deux sources independantes se confirment sur ces points : donnees reelles.'
  : '=> Aucun recoupement : verifie la zone ou le rayon.')
