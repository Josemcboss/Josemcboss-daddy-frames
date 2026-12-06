# Daddy Frames — plan y estructura

Flujo: **Point → Shoot → Develop**. Sin cuenta Apple de pago: compilación sin firmar en GitHub Actions, instalación con Sideloadly.

## Estructura de carpetas

```
project.yml                  XcodeGen (no se versiona el .xcodeproj)
.github/workflows/build.yml  CI: xcodegen → archive sin firmar → DaddyFrames.ipa
INSTALAR.md                  Guía en español (Sideloadly, Windows)
docs/PLAN.md                 Este archivo
DaddyFrames/
  App/        punto de entrada SwiftUI
  Camera/     AVFoundation: sesión, captura, recorte, guardado (Fase 1)
  Models/     tipos compartidos (ratios, flash, capacidades)
  Views/      SwiftUI: visor, barras, overlays
  Resources/  Assets.xcassets (icono, color de acento)
  Develop/    (Fase 2) looks, ajustes, efectos, Core Image
  Finish/     (Fase 3) marcos y sello de fecha
  Library/    (Fase 4) SwiftData, importar/guardar/compartir
  Find/       (Fase 9) Vision: Auto Frame, Your Frame, tracking
  Poses/      (Fase 10) siluetas y categorías
```

## Fases (plan de 10 fases)

1. **SHOOT** (hecha) — visor, tap para enfocar/exponer, EV, flash, frontal/trasera, lentes y zoom, ratios, cuadrícula, RAW/ProRAW, obturación e ISO manuales.
2. **DEVELOP** (hecha) — looks desarmables, luz, color (HSL, grading, curvas, calibración), efectos, Tone Fusion, importar RAW externos (DNG, CR2, CR3, NEF, RAF, ARW, FFF); edición no destructiva.
3. **PRESETS DE LIGHTROOM** (nueva, en prueba) — importar .xmp, .dng con preset incrustado, .zip y .lrtemplate; parser crs: → motor; avisos si usan perfil de Adobe o máscaras; exportar .xmp; colecciones, favoritos, miniaturas, intensidad 0–100 %; Vibrance, Dehaze, Textura, Claridad, Nitidez y Reducción de ruido. Los presets en vivo en el visor (A6) se hacen en la fase 7 junto a los looks en vivo.
4. **FINISH** (hecha, en prueba) — marcos (Plain, White, Paper, Black, Negative, Specs con EXIF) y sello de fecha.
5. **KEEP** (hecha, en prueba) — librería SwiftData con cada edición sobre el original/RAW; importar de Fotos (varias), guardar en el carrete, compartir (hoja del sistema e Instagram Stories), favoritas y multi-selección (base para edición por lotes). Botón RAW en Develop: revela de nuevo desde el RAW conservando los ajustes.
6. **EDICIÓN INTELIGENTE** (hecha, en prueba; sección B de Lightroom, todo en el dispositivo) — acciones rápidas (Auto), máscaras con Vision (sujeto, cielo, fondo) y manuales (pincel, lineal, radial), presets adaptativos, bokeh con profundidad, borrador de objetos (relleno clásico; LaMa solo si el tamaño lo permite y tras avisar), recorte/enderezar/perspectiva con proporciones de redes, edición por lotes (copiar/pegar ajustes), historial con deshacer/rehacer y antes/después, compartir presets como archivo. Sin Generative Expand.
7. **CÁMARA PRO** (hecha, en prueba) — Process Zero / Foto Natural, looks y presets en vivo en el visor, focus peaking y loupe, balance de blancos manual con presets, guías (tercios, áurea, rabatment, centro, horizonte), macro automático, histograma y zebras, lectura técnica del hardware, HUD interactivo.
8. **VIDEO** (hecha, en prueba) — H.264/HEVC/ProRes hasta 4K, frame rate, shutter angle, HUD (timecode, vúmetro, batería, espacio), audio AAC/PCM y selector de micrófono, LUTs .cube en vivo y en video, 16:9 con el teléfono vertical, ocultar HUD deslizando, pestaña Media. **Edición de video (B15)**: luz, color, presets y LUTs aplicados a clips, y recortar inicio y final. Sin Blackmagic Cloud ni DaVinci.
9. **FIND THE SHOT** (hecha, en prueba) — Auto Frame / Your Frame, guía en pantalla, tracking en vivo (Vision: caras, saliencia, horizonte), marcos movibles y redimensionables, aro del obturador que se ilumina al alinear.
10. **POSES** (hecha, en prueba) — 32 siluetas (ángulos en poses.json, ampliable a 200+) por categoría, superpuestas y ajustables.

**Idea futura (no se implementa):** Generative Expand, porque requiere IA en la nube.

### Transversal: Modo Fácil / Pro y ayuda (desde ahora, en todas las fases)

- **Fácil** (por defecto): lo avanzado va en automático u oculto. **Pro**: todos los controles. Se cambia en Ajustes (menú ⋯).
- Cada control lleva un botón **?** con una tarjeta corta: qué hace y cuándo usarlo.
- Aviso breve la primera vez que aparece una función (se desactiva en Ajustes).
- Todos los textos de ayuda y de interfaz están en `DaddyFrames/Resources/es.lproj/Localizable.strings`.
- Si una función no existe en el modelo del usuario, se muestra desactivada con una explicación (por ejemplo, flash en la frontal o RAW sin soporte), no se oculta en silencio.
- Nada requiere cuenta de pago. Algunas funciones dependen del modelo (ProRAW, ProRes, macro, lentes): se detectan en ejecución.

## Decisiones de Fase 1

- El sensor es 4:3; 3:4 es la captura completa. 4:5, 1:1 y 9:16 se recortan al centro en la foto procesada. El RAW se guarda completo (el recorte será un parámetro editable en fases siguientes).
- Con RAW activo se guarda la foto procesada + DNG como recurso alterno del mismo asset. El flash no aplica en captura RAW.
- App sólo vertical por ahora.
- Sin firma, sin entitlements, sin capacidades de pago.

## Decisiones de Fase 2

- Edición no destructiva: se guarda `edit.json` con parámetros (diccionario plano + curvas) junto al original en `Documents/Edits/<id>/`. Nunca se guardan píxeles editados.
- Todo el color/tono (luz, curvas, HSL, grading, calibración) se hornea en una LUT 3D de 33³ en CPU y se aplica con `CIColorCubeWithColorSpace`; los efectos usan filtros integrados de Core Image (sin kernels Metal propios).
- Los looks son sólo parámetros de partida (`FilmLooks.swift`): al elegir uno se pueden ajustar todos los controles.
- Entradas al revelado: miniatura de la última foto, importar desde Fotos, y lista de ediciones (la librería completa llega en la Fase 4).
- Tone Fusion usa `CIHighlightShadowAdjust` (local) antes de la LUT de color.
- RAW externos: `CIRAWFilter` los revela a un JPEG de alta calidad que sirve de base del revelado; el archivo RAW original se conserva junto a la edición. Se importan desde Archivos (menú ⋯).

## Decisiones de Presets de Lightroom

- Solo se importan presets que el usuario ya tiene; el repositorio no incluye presets, perfiles ni assets de Adobe. Los archivos de prueba (`DaddyFramesTests/Fixtures`) están hechos a mano.
- Un preset guardado conserva sus valores (incluidos ceros explícitos, que reinician ese control) y sus curvas en `Documents/Presets/<id>.json`. Se aplica sobre los ajustes actuales; la intensidad mezcla entre los ajustes de antes y los del preset. Si se toca otro control, el preset queda fijo.
- Conversión de escalas: sliders de Lightroom (−100…100) → −1…1; exposición limitada a ±2 EV; color grading con tono 0–360 → 0–1; temperatura/tinte solo relativos (`IncrementalTemperature/Tint`); la temperatura absoluta se ignora porque es la de la foto original. Calibración medida contra Lightroom con una foto y un preset real (Dreamy): exposición y temperatura ×2.5 respecto a la cifra de Lightroom (error medio de color −60 %); falta confirmar con más presets. El grano de Lightroom se escala ×0.5 (nuestro grano es más fuerte).
- Aproximaciones: curva paramétrica → se suma a la curva RGB; Claridad/Textura/Nitidez con máscara de enfoque; Dehaze con contraste, negros y saturación; mezcla y balance del color grading se ignoran (con aviso).
- Se ignora el contenido de `crs:Look` (perfil con LUT de Adobe) y de las máscaras/correcciones locales, con aviso en español.
- Exportar `.xmp`: formato "Para Lightroom" (solo atributos `crs:`; el fade se aproxima levantando los negros de la curva) o "con efectos propios", que añade atributos `df:` (halación, light leaks…) que Lightroom ignora y Daddy Frames recupera.
- Tests: target `DaddyFramesTests` (XCTest, simulador) en el job `test` de Actions.

## Decisiones de Finish (marcos y sello)

- Marco y sello son parámetros de la edición (`frame.*`, `stamp.*` en `DevelopParams`), nunca píxeles: se pueden quitar o cambiar en cualquier momento. Se dibujan al final del pipeline (`Finish/FrameRenderer.swift`) sobre la foto ya revelada.
- Todas las medidas salen del lado corto de la foto, así la vista previa y la exportación a resolución completa se ven igual. La exportación sale más grande (foto + marco).
- Specs lee del EXIF del original (`PhotoInfo`): lente (o modelo de cámara), focal equivalente, apertura, velocidad e ISO. Si falta algo se omite; si no hay nada dice "Sin datos EXIF".
- El sello usa la fecha de la toma (`DateTimeOriginal`); si la foto no la trae, la fecha de creación de la edición. Formatos: '24 12 06, 06 12 '24, 2024.12.06. Colores: naranja, rojo, amarillo, blanco.
- Elegir un look conserva el marco y el sello. Los presets guardados desde la edición no incluyen marco ni sello (no son color).
- Fácil: estilo, grosor, sello con formato y color. Pro: además fondo oscuro de Specs, esquina y tamaño del sello.

## Decisiones de Librería (KEEP)

- `LibraryItem` (SwiftData) indexa cada edición: parámetros en JSON, favorita, origen y fecha. Los archivos pesados siguen en `Documents/Edits/<id>/`; el índice se sincroniza desde `EditStore` y las ediciones anteriores se migran al arrancar.
- Exportar siempre re-renderiza desde el original y los parámetros (incluye marco y sello).
- "Revelar desde RAW": `raw.dng` se revela con `CIRAWFilter` y pasa a ser `original.jpg`; el JPEG de la cámara se guarda como `original-camera.jpg` para poder volver.
- Instagram: Stories por esquema `instagram-stories://` (una foto); si no está instalado se abre la hoja de compartir.

## Decisiones de Edición Inteligente

- Todo es parámetros: `DevelopParams` gana `masks: [LocalMask]` y `retouch: [RetouchSpot]` (más claves `crop.*`, `resize.*`, `bokeh.amount`). Lo único que se guarda como archivo son las máscaras automáticas de Vision (PNG de grises en `Documents/Edits/<id>/masks/`), que se regeneran si faltan.
- Orden del pipeline: retoque → luz/color/detalle globales → máscaras (cada una con su LUT y filtros, mezcla con `CIBlendWithMask`) → bokeh → geometría (girar, perspectiva, enderezar, recorte) → efectos (grano, viñeta, etc. sobre la foto ya recortada) → marco.
- Máscaras: sujeto = `VNGenerateForegroundInstanceMaskRequest` (iOS 17), con respaldo de persona; persona = `VNGeneratePersonSegmentationRequest`; fondo = sujeto invertido; cielo = heurística de color y posición (no hay API de cielo en Vision), se descarta si cubre menos del 3 %. Pincel, lineal y radial se calculan con Core Graphics y Core Image. Mientras se editan máscaras o retoques se muestra la foto sin recortar para que las coordenadas coincidan.
- Bokeh: profundidad auxiliar del archivo (fotos retrato) con plano de enfoque en el sujeto; si no hay, el fondo del sujeto. Usa `CIMaskedVariableBlur`.
- Borrador: sin modelos de IA (el tamaño de la app no cambia). Sanar = relleno por pirámide (push-pull) con ruido igualado al entorno, solo sobre la zona pintada; Clonar = copia desplazada con máscara suave. Si algún día se quiere LaMa (Core ML, ~200 MB), hay que avisar antes por el tamaño.
- Recorte: giro, espejo, perspectiva y enderezar con recorte automático sin bordes vacíos; proporción y zoom/posición salen de parámetros. El tamaño al exportar solo se aplica al exportar.
- Auto: histograma 128 px (mediana, percentiles 1/99, luces quemadas, sombras tapadas, dominante de color en medios tonos). Preset adaptativo = sumar a la exposición y al balance la mitad de esa corrección, escalada por la intensidad del preset.
- Presets de Lightroom: `LRMaskParser` lee `GradientBasedCorrections`, `CircularGradientBasedCorrections` y `MaskGroupBasedCorrections` (Mask/Gradient, Mask/CircularGradient, Mask/Image). El tipo de máscara de imagen se deduce del nombre (Sky, Subject, Background) y, si no, de `MaskSubType` (0 sujeto, 1 cielo, 2 fondo; es una suposición sin confirmar con archivos reales). Pincel, rango y profundidad se ignoran con aviso.
- Historial: deshacer/rehacer en memoria (los cambios seguidos en menos de 0.8 s cuentan como uno); versiones con nombre en `versions.json` junto a la edición.
- Copiar/pegar: grupos Luz, Color, Curvas, Efectos, Marco, Recorte, Máscaras y Retoque (este último desactivado por defecto).
- `.dfpreset`: JSON del `PresetRecord` (incluye máscaras); se importa con el mismo flujo que los demás presets.


## Notas técnicas, fases 7 a 10

- **Cámara Pro**: `AVCaptureVideoDataOutput` alimenta `LivePipeline` (look, zebras, peaking, lupa, histograma) fuera del hilo principal. Process Zero revela el RAW Bayer con `CIRAWFilter`. El nivel usa CoreMotion.
- **Video**: `AVCaptureMovieFileOutput` con códec elegido por `setOutputSettings`; formato por resolución y fps (`CameraService+Video`); el ángulo de obturador fija la duración = ángulo/360/fps. Los clips viven en `Documents/Clips/<id>` (clip.mov, clip.json con los parámetros, thumb.jpg). El editor usa `AVMutableVideoComposition(asset:applyingCIFiltersWithHandler:)` con el mismo `DevelopEngine` y el LUT `.cube` (`CIColorCube`); exporta con `AVAssetExportSession`.
- **Find the Shot**: `FindEngine` (Vision: caras, saliencia, horizonte y `VNTrackObjectRequest`) en la cola de fotogramas; `FindLogic` es lógica pura y probada (mapa fotograma→visor, guía, sugerencia de tercios con histéresis).
- **Poses**: cinemática por ángulos absolutos; el catálogo se carga de `poses.json`.
- Limitaciones conocidas: sin cámara frontal en video; ProRes depende del modelo; sin Blackmagic Cloud/DaVinci; el sujeto de Find the Shot es una caja (no una silueta).
