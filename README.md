# Daddy Frames

Cámara para iPhone (SwiftUI, iOS 17+). Compilada sin firmar en GitHub Actions. Ver [INSTALAR.md](INSTALAR.md) y [docs/PLAN.md](docs/PLAN.md).

## Modos

- **Fácil** (por defecto): lo avanzado va en automático u oculto.
- **Pro**: todos los controles. Se cambia en Ajustes (menú ⋯ arriba a la derecha).
- Cada control tiene un botón **?** con su explicación. Los avisos de primer uso se pueden apagar en Ajustes.

## Funciones disponibles

**Cámara (Fase 1)**
- Visor en vivo, toque para enfocar/exponer, compensación de exposición (EV).
- Flash (apagado, automático, encendido), cámara frontal/trasera, zoom con los lentes del teléfono.
- Proporciones 3:4, 4:5, 1:1 y 9:16 y cuadrícula de tercios.
- Pro: captura RAW/ProRAW (si tu modelo lo permite) y obturación e ISO manuales.

**Revelado (Fase 2)**
- 12 looks de película como punto de partida, siempre ajustables.
- Luz: exposición, Tone Fusion (recupera sombras y altas luces a la vez), contraste, altas luces, sombras, blancos, negros, fade, temperatura y tinte.
- Color: saturación; en Pro, mezclador HSL por color, color grading (sombras/medios/altas) y calibración. Curvas RGB en Pro.
- Efectos: grano, halación, glow, light leak, rayones, polvo, motion blur y viñeta.
- Edición no destructiva: se guardan los parámetros, no los píxeles. Mantén pulsado ANTES para comparar.
- Importar fotos desde Fotos y RAW de otras cámaras desde Archivos (DNG, CR2, CR3, NEF, RAF, ARW, FFF).

**Presets de Lightroom**
- Importa `.xmp`, `.dng` (presets móviles), `.zip` con varios presets y `.lrtemplate` desde Archivos, AirDrop o "Abrir con". Solo los que tú ya tienes; la app no trae nada de Adobe.
- Se convierten a nuestros controles: luz, curvas (incluida la paramétrica), HSL, color grading, grano, viñeta, nitidez, ruido y calibración. Si el preset usa un perfil de Adobe o máscaras, verás un aviso y el resultado es aproximado.
- 15 presets incluidos (Teal & Orange, Moody Dark, Bright & Airy, Vintage Fade, Cinematic Matte, Golden Hour, Film Noir B/N, B/N Mate, Cross Process, Pastel Dream, Urban Grit, Warm Portrait, Blue Hour, Vivid Travel, Sunset Glow), hechos desde cero.
- Colecciones (los .zip se separan por carpetas), favoritos, miniaturas sobre tu foto e intensidad de 0 a 100 %.
- Nuevos controles: Vibrance, Dehaze, Textura, Claridad, Nitidez y Reducción de ruido.
- Exporta tus looks como `.xmp` para Lightroom (o con efectos propios para otro Daddy Frames).
- Los presets en vivo en el visor llegan con los looks en vivo de la Cámara Pro.

**Acabado (marcos y fecha)**
- Pestaña MARCO en el revelado: Plain, White, Paper, Black, Negative (tira de película) y Specs, que imprime lente, apertura, velocidad e ISO desde el EXIF de la foto.
- Grosor ajustable; en Pro, fondo oscuro para Specs.
- Sello de fecha estilo cámara de rollo con la fecha de la toma: 3 formatos, 4 colores; en Pro, esquina y tamaño.
- Marco y sello son parámetros: se pueden quitar o cambiar cuando quieras, y la exportación sale a resolución completa con el marco.

**Librería**
- Menú ⋯ → Librería: todas tus fotos con sus ajustes guardados (no píxeles), para volver a editarlas cuando quieras. Las anteriores se migran solas.
- Importa varias fotos desde Fotos a la vez, marca favoritas y filtra por ellas.
- Seleccionar: compartir (AirDrop, Mensajes, Instagram…), guardar en el carrete, Instagram Stories, favorita o borrar varias a la vez.
- Botón RAW en el revelado (fotos con RAW): vuelve a revelar desde el RAW original conservando tus ajustes; tócalo otra vez para volver al JPEG de la cámara.
- Todo lo que sale de la librería se renderiza desde el original con tus parámetros, con marco y sello incluidos.

**Edición Inteligente** (todo en el teléfono, sin internet)
- AUTO: analiza la foto y propone 4 ajustes (auto completo, equilibrar luz, recuperar luces y sombras, color natural).
- MÁSCARAS: sujeto, persona y fondo con Vision; cielo aproximado (por color y posición); y manuales: pincel, lineal y radial, que se mueven con los dedos. Cada máscara tiene sus propios ajustes de luz y color, invertir, suavidad y densidad.
- Presets adaptativos (interruptor en PRESETS: ajusta exposición y balance a cada foto). Los presets de Lightroom con degradados, radiales y máscaras de sujeto, cielo o fondo ahora se aplican como máscaras (aproximado; los pinceles, rangos y profundidad de Lightroom no).
- Bokeh (EFECTOS): usa la profundidad de las fotos retrato o el sujeto detectado.
- BORRAR: borrador de objetos clásico, sin IA ni modelos descargados. Sanar rellena con el entorno; Clonar copia otra zona.
- RECORTE: proporciones 1:1, 4:5, 9:16, 3:4, 2:3, 16:9 y 1.91:1 (Instagram/TikTok), enderezar, girar 90°, espejo, zoom y posición; en Pro, perspectiva. Tamaño al exportar (1080, 1350, 1920, 2048, 3000, 4096).
- HIST: deshacer y rehacer (también en la barra superior), versiones con nombre, copiar y pegar ajustes eligiendo grupos.
- Librería → Seleccionar: Copiar ajustes (una foto) y Pegar ajustes (varias, con selector de qué pegar).
- Compartir presets como archivo `.dfpreset` (mantiene las máscaras); se abre con AirDrop o Archivos.
- Limitaciones: no hay Generative Expand; el cielo es una aproximación; el borrador funciona mejor con objetos pequeños.

**Cámara Pro** (barra de herramientas sobre el visor)
- Look en vivo: aplica un look de película o un preset sobre el visor; al disparar, la foto queda con ese look como edición (se puede quitar).
- Foto Natural (Process Zero): menos procesado de Apple. Si tu iPhone da RAW, revela el RAW directo; si no, pide la captura más directa posible.
- Guías: tercios, áurea, rabatment, centro y horizonte (con el nivel del teléfono).
- Pro: histograma, zebras (altas luces quemadas), focus peaking y lupa al tocar para enfocar.
- Pro: balance de blancos con presets (tungsteno, fluorescente, sol, nublado, sombra) y enfoque manual si tu iPhone lo permite; macro automático cuando el modelo lo soporta.
- Pro: panel de datos (ISO, velocidad, balance, exposición, enfoque) y lectura técnica del teléfono (lente, apertura, equivalente en mm, batería, temperatura).

**Video** (interruptor FOTO | VIDEO sobre el obturador)
- 1080p o 4K; 24, 25, 30 y 60 fps; H.264, HEVC o ProRes (si tu iPhone lo graba); audio AAC o PCM y selector de micrófono. Lo que tu iPhone no admite aparece apagado.
- Visor 16:9 con el teléfono en vertical (Pro: también 9:16). El video se guarda en el carrete y en Clips.
- Pro: obturador por ángulo (45° a 360°) en exposición manual.
- HUD: timecode, vúmetro, batería y espacio libre; se oculta deslizando de lado.
- LUT `.cube` en vivo (Look en vivo → LUT) y en clips, con intensidad.
- Menú ⋯ → Clips (Media): editor con luz, color, efectos, presets, looks, LUT y recorte de inicio y final; exporta al carrete. Es no destructivo: el archivo original no se toca.
- No incluye Blackmagic Cloud ni DaVinci. En video no se puede girar a la cámara frontal.

**Find the Shot** (botón ENCUADRE)
- Auto Frame: Vision busca caras o lo más llamativo, lo sigue en vivo y muestra el marco ideal en un punto de tercios; avisa si el horizonte está torcido.
- Tu encuadre: tú colocas el marco (se recuerda) y la app guía hasta que el sujeto encaje.
- Flechas y texto: mover o inclinar el teléfono, acercar o alejar. Los dos marcos se mueven y se cambian de tamaño con la esquina; moviendo el recuadro punteado eliges otro sujeto.
- El aro del obturador se ilumina en verde y vibra cuando todo está alineado. Funciona en foto y en video.

**Poses** (botón POSES)
- 32 siluetas transparentes por categoría (de pie, sentado, caminando, pareja, grupo y movimiento) para saber dónde colocar a la persona. Se mueven, se escalan con la esquina, se voltean y se les ajusta la transparencia. No salen en la foto.
- Las poses viven en `DaddyFrames/Resources/poses.json` (ángulos de cada figura): para llegar a 200 o más solo hay que añadir entradas y sus nombres en `Localizable.strings`.

**Próximamente (en este orden):** cámara Pro, video (con edición de clips), Auto Frame y poses. Ver [docs/PLAN.md](docs/PLAN.md).

**Idea futura:** Generative Expand (necesita IA en la nube, no se implementa por ahora).

Los textos de la app están en `DaddyFrames/Resources/es.lproj/Localizable.strings`.
