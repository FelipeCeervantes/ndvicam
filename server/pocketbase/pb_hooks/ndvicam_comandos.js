// Comandos de la terminal de la Pi que las apps pueden mandar (los de la documentacion del proyecto).
// Seguridad: nunca se ejecuta la linea tal cual. Se separa en palabras, se compara contra esta lista
// y cada argumento se valida; lo que se ejecuta es un argv armado aqui y pasado a sh como "$@".
// Fuera de la lista a proposito: sudo (reboot/shutdown), cloudflared y superuser.
const DIR = "/home/pi/Desktop/NDVIPhotos"
const SCRIPT = DIR + "/ndvicam_subir.py"
const TEST = DIR + "/test_filtro.py"
const CAMARA = DIR + "/rutina_camara.py"
const LOG = $os.getenv("NDVICAM_LOG") || "/home/pi/ndvicam_capturas.log"
const FIN = "__NDVICAM_FIN__"

const NOMBRE = /^[A-Za-z0-9_.\-]{1,40}$/
const TEXTO = /^[^\u0000-\u001f]{0,80}$/

// Separa en palabras respetando "comillas dobles" y 'simples' (como bash).
function palabras(linea) {
  const salida = []
  let actual = "", comilla = "", hay = false
  for (const c of linea) {
    if (comilla) {
      if (c === comilla) comilla = ""
      else actual += c
    } else if (c === '"' || c === "'") {
      comilla = c; hay = true
    } else if (/\s/.test(c)) {
      if (hay || actual) salida.push(actual)
      actual = ""; hay = false
    } else {
      actual += c
    }
  }
  if (comilla) return null  // comillas sin cerrar
  if (hay || actual) salida.push(actual)
  return salida
}

const base = (ruta) => String(ruta).replace(/^~\/Desktop\/NDVIPhotos\//, "").replace(/^\.\//, "")
const entero = (v, min, max) => /^\d+$/.test(v || "") && +v >= min && +v <= max

function interpretar(lineaOriginal) {
  // "cd ~/Desktop/NDVIPhotos && ..." o "cd ~/Desktop/NDVIPhotos; ..." es lo mismo que estar en esa carpeta.
  // El teclado del iPhone cambia "--" por "—", las comillas por “ ” y predice "Cámara": se deshace aqui.
  const linea = String(lineaOriginal || "")
    .replace(/[“”„«»]/g, '"').replace(/[‘’]/g, "'").replace(/—/g, "--").replace(/–/g, "-").replace(/ /g, " ")
    .trim().replace(/^cd\s+~\/Desktop\/NDVIPhotos\s*(&&|;)\s*/, "")
  const t = palabras(linea)
  if (!t || !t.length) return { error: "Escribe un comando. Usa 'ayuda' para ver la lista." }
  t[0] = t[0].toLowerCase().replace(/á/g, "a")
  const [c0, c1] = t

  if (c0 === "capturar") {
    const sesion = t[1] || "demo"
    if (t.length > 2 || !NOMBRE.test(sesion)) return { error: "Uso: capturar [sesion]  (letras, numeros, - _ .)" }
    return { modo: "fondo", camara: true, argv: ["python3", "-u", SCRIPT, "--sesion", sesion] }
  }

  // camara -t now  |  camara -t "DD/MM/YYYY HH:MM"  (con o sin comillas)
  if (c0 === "camara") {
    const cuando = t.slice(2).join(" ")
    if (c1 === "-t" && cuando.toLowerCase() === "now")
      return { modo: "fondo", camara: true, argv: ["python3", "-u", CAMARA, "-t", "now"] }
    // ponytail: la toma programada espera dormida sin tomar el candado de la camara; la app sigue el log solo 3 min
    if (c1 === "-t" && /^\d{2}\/\d{2}\/\d{4} \d{2}:\d{2}$/.test(cuando))
      return { modo: "fondo", camara: false, argv: ["python3", "-u", CAMARA, "-t", cuando] }
    return { error: "Uso: camara -t now   o   camara -t \"DD/MM/YYYY HH:MM\"" }
  }

  if (c0 === "python3" && base(c1) === "ndvicam_subir.py") {
    const argv = ["python3", "-u", SCRIPT]
    let camara = true
    for (let i = 2; i < t.length; i++) {
      const f = t[i], v = t[i + 1]
      if (["--probar", "--listar", "--pendientes"].includes(f)) { argv.push(f); camara = false; continue }
      if (["--invertir-filtro", "--sin-camara"].includes(f)) { argv.push(f); continue }
      if (f === "--sesion" && NOMBRE.test(v || "")) { argv.push(f, v); i++; continue }
      if ((f === "--parcela" || f === "--notas") && v !== undefined && TEXTO.test(v)) { argv.push(f, v); i++; continue }
      if (f === "--pares" && entero(v, 1, 50)) { argv.push(f, v); i++; continue }
      if (f === "--cada" && /^\d+(\.\d+)?$/.test(v || "") && +v <= 3600) { argv.push(f, v); i++; continue }
      return { error: `Opcion no permitida o valor invalido: ${f}` }
    }
    return { modo: "fondo", camara, argv }
  }

  if (c0 === "python3" && base(c1) === "test_filtro.py" && t.length === 2)
    return { modo: "fondo", camara: true, argv: ["python3", "-u", TEST] }

  if (c0 === "raspistill") {
    const i = t.indexOf("-o")
    const archivo = i > 0 ? base(t[i + 1] || "") : ""
    if (t.length !== 3 || i !== 1 || !/^[A-Za-z0-9_\-]{1,40}\.jpg$/.test(archivo))
      return { error: "Uso: raspistill -o foto.jpg   (se guarda en ~/Desktop/NDVIPhotos)" }
    return { modo: "fondo", camara: true, argv: ["raspistill", "-n", "-t", "800", "-o", DIR + "/" + archivo],
             fin: `guardada en ~/Desktop/NDVIPhotos/${archivo}` }
  }

  if (c0 === "tail") {
    let n = 10, archivo
    if (t.length === 2) archivo = t[1]
    else if (t.length === 3 && /^-\d+$/.test(t[1])) { n = -t[1]; archivo = t[2] }
    else if (t.length === 4 && t[1] === "-n" && /^\d+$/.test(t[2])) { n = +t[2]; archivo = t[3] }
    if (archivo !== "~/ndvicam_capturas.log" || n < 1 || n > 200) return { error: "Uso: tail -20 ~/ndvicam_capturas.log" }
    return { modo: "tail", n }
  }

  // Comandos rapidos: se ejecutan y se responde de inmediato.
  const rapidos = {
    "hostname -I": ["hostname", "-I"],
    "vcgencmd get_camera": ["vcgencmd", "get_camera"],
    "uptime": ["uptime"],
    "uptime -p": ["uptime", "-p"],
    "df -h": ["df", "-h", "/"],
    "systemctl status pocketbase": ["systemctl", "status", "pocketbase", "--no-pager"],
    "systemctl status pocketbase --no-pager": ["systemctl", "status", "pocketbase", "--no-pager"],
    "ls": ["ls", DIR],
    "ls capturas": ["ls", DIR + "/capturas"],
    "ls ~/Desktop/NDVIPhotos": ["ls", DIR],
    "ls ~/Desktop/NDVIPhotos/capturas": ["ls", DIR + "/capturas"],
  }
  const clave = t.join(" ")
  if (rapidos[clave]) return { modo: "rapido", argv: rapidos[clave] }
  if (c0 === "ping" && t.length === 4 && t[1] === "-c" && entero(t[2], 1, 5) && /^[A-Za-z0-9.\-]{1,60}$/.test(t[3]))
    return { modo: "rapido", argv: ["ping", "-c", t[2], "-W", "2", t[3]] }

  return { error: `Comando no permitido en la app: ${c0}. Escribe 'ayuda' para ver la lista.` }
}

const AYUDA = [
  "Comandos que acepta la app (los mismos de la Pi):",
  "  capturar [sesion]",
  "  camara -t now   |   camara -t \"DD/MM/YYYY HH:MM\"",
  "  python3 ndvicam_subir.py --sesion S [--parcela P] [--notas N] [--pares 1-50] [--cada SEG]",
  "  python3 ndvicam_subir.py --probar | --listar | --pendientes",
  "  python3 test_filtro.py",
  "  raspistill -o foto.jpg",
  "  tail -20 ~/ndvicam_capturas.log",
  "  hostname -I | ping -c 2 8.8.8.8 | vcgencmd get_camera | uptime | df -h",
  "  systemctl status pocketbase | ls | ls capturas",
  "  limpiar   (borra la ventana)",
]

module.exports = {
  FIN, AYUDA, interpretar,

  // Devuelve { ok, lineas } (rapido/tail) o { ok, fondo:true, desde } para seguir la salida con /api/ndvicam/log.
  ejecutar: (linea) => {
    const p = interpretar(linea)
    if (p.error) return { ok: false, error: p.error }
    const lib = require(`${__hooks}/ndvicam_lib.js`)

    if (p.modo === "tail") {
      const { total } = lib.log(0)
      return { ok: true, lineas: lib.log(Math.max(0, total - p.n)).lineas }
    }
    if (p.modo === "rapido") {
      // "; exit 0" para que un codigo distinto de cero (ping sin red) no pierda la salida.
      const salida = toString($os.cmd("sh", "-c", '"$@" 2>&1; exit 0', "sh", ...p.argv).output())
      return { ok: true, lineas: salida.replace(/\n$/, "").split("\n") }
    }

    // Comandos largos: corren en segundo plano escribiendo en el log; al final se escribe la marca FIN.
    // ponytail: flock -w 60 espera a que la camara se libere (una toma programada); cola real si hiciera falta.
    const desde = lib.log(0).total
    const argv = p.camara ? ["flock", "-w", "60", "/tmp/ndvicam.lock", ...p.argv] : p.argv
    const despues = p.fin ? `echo "${p.fin}"; ` : ""
    $os.cmd("sh", "-c",
      `cd ${DIR}; nohup sh -c '"$@"; c=$?; [ $c -eq 0 ] && { ${despues}:; }; echo "${FIN} $c"' sh "$@" >> ${LOG} 2>&1 &`,
      "sh", ...argv).run()
    return { ok: true, fondo: true, desde }
  },
}
