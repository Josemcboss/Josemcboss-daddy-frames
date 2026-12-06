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

**Próximamente (en este orden):** Edición Inteligente (Auto, máscaras de sujeto/cielo/fondo, bokeh, borrador, recorte, lotes, historial), cámara Pro, video (con edición de clips), Auto Frame y poses. Ver [docs/PLAN.md](docs/PLAN.md).

**Idea futura:** Generative Expand (necesita IA en la nube, no se implementa por ahora).

Los textos de la app están en `DaddyFrames/Resources/es.lproj/Localizable.strings`.
